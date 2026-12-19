/**
 * agentic-v3/llm.js — chat helpers for the v3 pipeline.
 * Calls go through ../llm/index.js (LLM_PROVIDER: claude-cli subscription or gemini) instead of DeepSeek.
 */
import { llmComplete, llmProvider } from '../llm/index.js';

export const DEFAULT_MODEL = process.env.AGENTIC_V3_MODEL || 'smart';

export async function chat(systemPrompt, userPrompt, { temperature = 0.7, attempt = 1 } = {}) {
  const started = Date.now();
  try {
    const content = await llmComplete({ system: systemPrompt, user: userPrompt, tier: 'smart', temperature });
    console.log(`   [v3] ${llmProvider()} ${Date.now() - started}ms, ${content.length} chars`);
    return content;
  } catch (err) {
    if (attempt <= 2 && !/No LLM configured/.test(err.message)) {
      console.warn(`  [Warning] [v3] LLM call failed (${err.message}), retrying`);
      return chat(systemPrompt, userPrompt, { temperature, attempt: attempt + 1 });
    }
    throw err;
  }
}

/**
 * "Streaming" chat. The CLI returns the whole answer at once, so onDelta gets called once
 * with the full text; callers that render progressively still work.
 */
export async function chatStream(systemPrompt, userPrompt, { temperature = 0.7, onDelta } = {}) {
  const full = await chat(systemPrompt, userPrompt, { temperature });
  if (onDelta) onDelta(full);
  return full;
}

/** Chat call that must return JSON — parses defensively, one retry on garbage. */
export async function chatJSON(systemPrompt, userPrompt, opts = {}) {
  const raw = await chat(systemPrompt, userPrompt, opts);
  const parsed = tryParseJSON(raw);
  if (parsed) return parsed;
  const retry = await chat(
    systemPrompt + '\n\nIMPORTANT: your last answer was not valid JSON. Output ONLY a valid JSON object, no markdown fences, no commentary.',
    userPrompt,
    { ...opts, attempt: 2 }
  );
  const parsed2 = tryParseJSON(retry);
  if (parsed2) return parsed2;
  throw new Error('LLM returned unparseable JSON');
}

export function tryParseJSON(raw = '') {
  let s = raw.trim().replace(/^```(?:json)?\s*/i, '').replace(/```\s*$/, '').trim();
  try { return JSON.parse(s); } catch {}
  // Salvage the outermost object
  const start = s.indexOf('{');
  const end = s.lastIndexOf('}');
  if (start !== -1 && end > start) {
    try { return JSON.parse(s.slice(start, end + 1)); } catch {}
  }
  return null;
}

/** Strip markdown fences from an HTML response. */
export function cleanHtmlResponse(raw = '') {
  let s = raw.trim();
  s = s.replace(/^```(?:html)?\s*/i, '').replace(/```\s*$/, '');
  // Some models narrate before the markup — cut anything before the first tag
  const firstTag = s.search(/<(!DOCTYPE|html|body|div|main|header|section|nav|aside|footer)\b/i);
  if (firstTag > 0) s = s.slice(firstTag);
  return s.trim();
}
