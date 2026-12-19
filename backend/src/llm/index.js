/**
 * llm/index.js — one place every backend AI call goes through.
 *
 * LLM_PROVIDER picks the backend:
 *   claude-cli  runs `claude -p` (Claude Code), signed in with the owner's subscription
 *               through CLAUDE_CODE_OAUTH_TOKEN (from `claude setup-token`) or ANTHROPIC_API_KEY.
 *   gemini      calls Gemini's OpenAI-compatible endpoint with GEMINI_API_KEY.
 * Unset: claude-cli when a Claude credential is present, else gemini when GEMINI_API_KEY is set.
 * When claude-cli fails (usage limit, timeout) and GEMINI_API_KEY is set, the call is retried on
 * gemini unless LLM_FALLBACK=off.
 *
 * The rest of the code keeps its old shape through two shims:
 *   createOpenAICompat()  -> { chat.completions.create, embeddings.create } like the openai SDK
 *   createGeminiCompat()  -> { getGenerativeModel().generateContent } like @google/generative-ai
 */
import { spawn } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import OpenAI from 'openai';

const env = process.env;
const hasClaudeAuth = () => Boolean(env.CLAUDE_CODE_OAUTH_TOKEN || env.ANTHROPIC_API_KEY);
const hasGemini = () => Boolean(env.GEMINI_API_KEY);

export function llmProvider() {
  const p = (env.LLM_PROVIDER || '').trim().toLowerCase();
  if (p) return p;
  if (hasClaudeAuth()) return 'claude-cli';
  if (hasGemini()) return 'gemini';
  return 'none';
}

export function llmAvailable() {
  const p = llmProvider();
  if (p === 'claude-cli') return true; // a local `claude` login also works in development
  if (p === 'gemini') return hasGemini();
  return false;
}

const MODELS = {
  'claude-cli': { smart: env.LLM_MODEL_SMART || 'sonnet', fast: env.LLM_MODEL_FAST || 'haiku' },
  gemini: { smart: env.GEMINI_MODEL_SMART || 'gemini-2.5-flash', fast: env.GEMINI_MODEL_FAST || 'gemini-2.5-flash' },
};

/** Map an old provider model name (gpt-4o-mini, gemini-1.5-pro, deepseek-chat, ...) to a tier. */
export function tierFor(model = '') {
  return /mini|3\.5|flash|haiku|lite|nano/i.test(String(model)) ? 'fast' : 'smart';
}

// ── Content normalisation ─────────────────────────────────────────────
// Internal message: { role: 'user'|'assistant', parts: [{ type:'text', text } | { type:'image', mediaType, data }] }

const IMAGE_TYPES = new Set(['image/png', 'image/jpeg', 'image/gif', 'image/webp']);

async function imageFromUrl(url) {
  const m = /^data:([^;,]+);base64,(.*)$/s.exec(url);
  if (m) return { type: 'image', mediaType: m[1], data: m[2] };
  const res = await fetch(url, { signal: AbortSignal.timeout(20000) });
  if (!res.ok) throw new Error(`image ${res.status}`);
  const buf = Buffer.from(await res.arrayBuffer());
  if (buf.length > 5 * 1024 * 1024) throw new Error('image over 5 MB');
  const mediaType = (res.headers.get('content-type') || 'image/png').split(';')[0].trim();
  return { type: 'image', mediaType, data: buf.toString('base64') };
}

/** Accepts OpenAI parts, Gemini parts, plain strings. */
async function normaliseParts(content) {
  if (content == null) return [];
  if (typeof content === 'string') return [{ type: 'text', text: content }];
  const list = Array.isArray(content) ? content : [content];
  const out = [];
  for (const p of list) {
    if (p == null) continue;
    if (typeof p === 'string') out.push({ type: 'text', text: p });
    else if (p.type === 'text' || (p.text != null && !p.type)) out.push({ type: 'text', text: String(p.text) });
    else if (p.type === 'image_url' || p.image_url) {
      const url = typeof p.image_url === 'string' ? p.image_url : p.image_url?.url;
      try { out.push(await imageFromUrl(url)); }
      catch (e) { out.push({ type: 'text', text: `[image could not be loaded: ${e.message}]` }); }
    } else if (p.inlineData) out.push({ type: 'image', mediaType: p.inlineData.mimeType, data: p.inlineData.data });
    else if (p.type === 'image' && p.data) out.push(p);
    else if (Array.isArray(p.parts)) out.push(...(await normaliseParts(p.parts)));
  }
  return out;
}

// ── Providers ─────────────────────────────────────────────────────────

let running = 0;
const waiting = [];
const MAX_CONCURRENCY = Math.max(1, Number(env.LLM_MAX_CONCURRENCY) || 2);
async function withSlot(fn) {
  if (running >= MAX_CONCURRENCY) await new Promise(r => waiting.push(r));
  running++;
  try { return await fn(); } finally { running--; waiting.shift()?.(); }
}

const CLI_CWD = join(tmpdir(), 'inspoai-llm');

function claudeCli({ system, messages, model }) {
  return withSlot(() => new Promise((resolve, reject) => {
    mkdirSync(CLI_CWD, { recursive: true });
    const args = [
      '-p', '--input-format', 'stream-json', '--output-format', 'stream-json', '--verbose',
      '--tools', '', '--setting-sources', '', '--strict-mcp-config', '--disable-slash-commands',
      '--no-session-persistence', '--model', model,
    ];
    if (system) args.push('--system-prompt', system);

    // stream-json input takes user turns only: earlier assistant turns are folded into the text.
    const parts = [];
    for (const m of messages) {
      if (m.role === 'assistant') {
        const text = m.parts.filter(p => p.type === 'text').map(p => p.text).join('\n');
        parts.push({ type: 'text', text: `[Your earlier reply]\n${text}` });
        continue;
      }
      for (const p of m.parts) {
        if (p.type === 'text') parts.push({ type: 'text', text: p.text });
        else if (IMAGE_TYPES.has(p.mediaType)) parts.push({ type: 'image', source: { type: 'base64', media_type: p.mediaType, data: p.data } });
        else parts.push({ type: 'text', text: `[image of type ${p.mediaType} left out]` });
      }
    }
    if (!parts.length) parts.push({ type: 'text', text: '(empty)' });

    const started = Date.now();
    const child = spawn(env.CLAUDE_CLI_PATH || 'claude', args, { cwd: CLI_CWD, env, stdio: ['pipe', 'pipe', 'pipe'] });
    let out = '';
    let err = '';
    const timer = setTimeout(() => child.kill('SIGKILL'), Number(env.LLM_TIMEOUT_MS) || 300000);
    child.stdout.on('data', d => { out += d; });
    child.stderr.on('data', d => { err += d; });
    child.on('error', e => { clearTimeout(timer); reject(new Error(`claude cli: ${e.message}`)); });
    child.on('close', code => {
      clearTimeout(timer);
      const result = out.split('\n').reverse().map(l => { try { return JSON.parse(l); } catch { return null; } })
        .find(o => o && o.type === 'result');
      if (!result) return reject(new Error(`claude cli exited ${code}: ${(err || out).slice(-400)}`));
      if (result.is_error) return reject(new Error(`claude cli: ${String(result.result || result.subtype).slice(0, 400)}`));
      console.log(`   [llm] claude-cli ${model} ${Date.now() - started}ms`);
      resolve(String(result.result ?? ''));
    });
    child.stdin.end(JSON.stringify({ type: 'user', message: { role: 'user', content: parts } }) + '\n');
  }));
}

let geminiClient = null;
async function gemini({ system, messages, model, json, temperature }) {
  if (!hasGemini()) throw new Error('GEMINI_API_KEY not configured');
  geminiClient ||= new OpenAI({ apiKey: env.GEMINI_API_KEY, baseURL: 'https://generativelanguage.googleapis.com/v1beta/openai/' });
  const msgs = [];
  if (system) msgs.push({ role: 'system', content: system });
  for (const m of messages) {
    msgs.push({
      role: m.role,
      content: m.parts.map(p => p.type === 'text'
        ? { type: 'text', text: p.text }
        : { type: 'image_url', image_url: { url: `data:${p.mediaType};base64,${p.data}` } }),
    });
  }
  const started = Date.now();
  const res = await geminiClient.chat.completions.create({
    model,
    messages: msgs,
    ...(temperature != null ? { temperature } : {}),
    ...(json ? { response_format: { type: 'json_object' } } : {}),
  });
  console.log(`   [llm] gemini ${model} ${Date.now() - started}ms`);
  return res.choices?.[0]?.message?.content || '';
}

const JSON_RULE = '\n\nRespond with one valid JSON value only: no prose, no markdown code fences.';

export function stripFences(s = '') {
  return s.trim().replace(/^```(?:json|html)?\s*/i, '').replace(/```\s*$/, '').trim();
}

/**
 * The one call: returns the model's text.
 * @param {object} o
 * @param {string} [o.system]
 * @param {Array}  [o.messages]  [{ role, content }] with OpenAI or Gemini style content
 * @param {string|Array} [o.user] shorthand for one user message
 * @param {'smart'|'fast'} [o.tier]
 * @param {boolean} [o.json]
 */
export async function llmComplete({ system = '', messages, user, tier = 'smart', json = false, temperature } = {}) {
  const raw = messages || [{ role: 'user', content: user ?? '' }];
  const norm = [];
  for (const m of raw) {
    if (m.role === 'system') { system = [system, typeof m.content === 'string' ? m.content : ''].filter(Boolean).join('\n\n'); continue; }
    norm.push({ role: m.role === 'assistant' || m.role === 'model' ? 'assistant' : 'user', parts: await normaliseParts(m.content ?? m.parts) });
  }
  const sys = json ? system + JSON_RULE : system;
  const provider = llmProvider();

  if (provider === 'claude-cli') {
    try {
      const text = await claudeCli({ system: sys, messages: norm, model: MODELS['claude-cli'][tier] });
      return json ? stripFences(text) : text;
    } catch (e) {
      if (!hasGemini() || env.LLM_FALLBACK === 'off') throw e;
      console.warn(`  [Warning] [llm] claude-cli failed (${e.message}); falling back to gemini`);
    }
  } else if (provider !== 'gemini') {
    throw new Error('No LLM configured: set LLM_PROVIDER with CLAUDE_CODE_OAUTH_TOKEN, or GEMINI_API_KEY');
  }
  const text = await gemini({ system: sys, messages: norm, model: MODELS.gemini[tier], json, temperature });
  return json ? stripFences(text) : text;
}

/** Text embeddings (Gemini only: Claude has no embeddings API). 1536 dims to match inspoai.design_assets. */
export async function llmEmbed(input, dimensions = 1536) {
  if (!hasGemini()) throw new Error('Embeddings need GEMINI_API_KEY');
  geminiClient ||= new OpenAI({ apiKey: env.GEMINI_API_KEY, baseURL: 'https://generativelanguage.googleapis.com/v1beta/openai/' });
  const res = await geminiClient.embeddings.create({ model: env.GEMINI_EMBED_MODEL || 'gemini-embedding-001', input, dimensions });
  return res.data.map(d => d.embedding);
}

// ── Shims ─────────────────────────────────────────────────────────────

/** Drop-in for `new OpenAI(...)`: chat.completions.create and embeddings.create. */
export function createOpenAICompat() {
  return {
    chat: {
      completions: {
        async create({ model, messages, response_format, temperature } = {}) {
          const content = await llmComplete({
            messages,
            tier: tierFor(model),
            json: response_format?.type === 'json_object' || response_format?.type === 'json_schema',
            temperature,
          });
          return { choices: [{ index: 0, message: { role: 'assistant', content }, finish_reason: 'stop' }], model: llmProvider() };
        },
      },
    },
    embeddings: {
      async create({ input, dimensions } = {}) {
        const vectors = await llmEmbed(input, dimensions || 1536);
        return { data: vectors.map((embedding, index) => ({ index, embedding })) };
      },
    },
  };
}

/** Drop-in for `new GoogleGenerativeAI(key)`: getGenerativeModel().generateContent(). */
export function createGeminiCompat() {
  return {
    getGenerativeModel({ model, systemInstruction, generationConfig } = {}) {
      const system = typeof systemInstruction === 'string'
        ? systemInstruction
        : (systemInstruction?.parts || []).map(p => p.text).filter(Boolean).join('\n');
      const json = /json/i.test(generationConfig?.responseMimeType || '');
      return {
        async generateContent(input) {
          const messages = input?.contents
            ? input.contents.map(c => ({ role: c.role === 'model' ? 'assistant' : 'user', content: c.parts }))
            : [{ role: 'user', content: input }];
          const text = await llmComplete({ system, messages, tier: tierFor(model), json, temperature: generationConfig?.temperature });
          return { response: { text: () => text } };
        },
      };
    },
  };
}
