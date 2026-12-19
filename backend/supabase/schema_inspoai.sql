-- ═══════════════════════════════════════════════════════════════════════════
-- Inspo AI Studio: Isolated Schema Deployment (`inspoai`) for hrcva Supabase
-- Safe to run on shared `postgres` DB without touching `public.*` tables.
-- After this file, run every file in `migrations/` in name order
-- (e.g. 20261219_inspoai_missing_tables.sql adds tables/columns the code needs).
-- ═══════════════════════════════════════════════════════════════════════════

-- 1. ISOLATED SCHEMA & EXTENSIONS
CREATE SCHEMA IF NOT EXISTS inspoai;

CREATE EXTENSION IF NOT EXISTS vector SCHEMA public;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp" SCHEMA public;

SET search_path TO inspoai, public;

-- ─────────────────────────────────────────────────────────────────────────
-- 2. USER & WORKSPACE TABLES
-- ─────────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS inspoai.profiles (
  id                  text PRIMARY KEY,
  email               text NOT NULL,
  display_name        text,
  photo_url           text,
  role                text DEFAULT 'trial',
  is_active           boolean DEFAULT true,
  onboarding_complete boolean DEFAULT false,
  credits             jsonb DEFAULT '{"used": 0, "total": 25}'::jsonb,
  usage               jsonb DEFAULT '{}'::jsonb,
  trial               jsonb DEFAULT '{}'::jsonb,
  subscription        jsonb DEFAULT '{}'::jsonb,
  team                jsonb DEFAULT '{}'::jsonb,
  search_history      jsonb DEFAULT '[]'::jsonb,
  acquisition         jsonb DEFAULT '{}'::jsonb,
  created_at          timestamptz DEFAULT now(),
  updated_at          timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_profiles_email ON inspoai.profiles(email);

CREATE TABLE IF NOT EXISTS inspoai.moodboards (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    text NOT NULL,
  title      text NOT NULL DEFAULT 'Untitled Moodboard',
  is_public  boolean DEFAULT false,
  images     jsonb DEFAULT '[]'::jsonb,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_moodboards_user ON inspoai.moodboards(user_id);

CREATE TABLE IF NOT EXISTS inspoai.shared_moodboards (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    text NOT NULL,
  title      text NOT NULL DEFAULT 'Shared Moodboard',
  share_code text UNIQUE,
  is_public  boolean DEFAULT true,
  images     jsonb DEFAULT '[]'::jsonb,
  views      int DEFAULT 0,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_shared_moodboards_code ON inspoai.shared_moodboards(share_code);
CREATE INDEX IF NOT EXISTS idx_inspoai_shared_moodboards_user ON inspoai.shared_moodboards(user_id);

CREATE TABLE IF NOT EXISTS inspoai.scan_results (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  url        text UNIQUE NOT NULL,
  data       jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_inspoai_scan_results_url ON inspoai.scan_results(url);

CREATE TABLE IF NOT EXISTS inspoai.live_sessions (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  invite_code   text UNIQUE NOT NULL,
  host_user_id  text NOT NULL,
  title         text,
  images        jsonb DEFAULT '[]'::jsonb,
  edges         jsonb DEFAULT '[]'::jsonb,
  participants  jsonb DEFAULT '[]'::jsonb,
  expires_at    timestamptz,
  last_activity timestamptz DEFAULT now(),
  created_at    timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_live_sessions_invite ON inspoai.live_sessions(invite_code);

-- ─────────────────────────────────────────────────────────────────────────
-- 3. INSPIRATION, ASSETS & FEED TABLES
-- ─────────────────────────────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS inspoai.curated_collections (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title        text NOT NULL,
  body         text CHECK (char_length(body) <= 300),
  source_url   text,
  tags         text[] DEFAULT '{}',
  media        jsonb NOT NULL DEFAULT '[]',
  is_published boolean DEFAULT true,
  created_at   timestamptz DEFAULT now(),
  updated_at   timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_curated_tags ON inspoai.curated_collections USING gin(tags);
CREATE INDEX IF NOT EXISTS idx_inspoai_curated_published ON inspoai.curated_collections (is_published, created_at DESC);

CREATE TABLE IF NOT EXISTS inspoai.visual_inspo (
  id            bigserial PRIMARY KEY,
  image_url     text NOT NULL UNIQUE,
  full_image    text,
  title         text,
  source        text,
  query         text,
  width         int,
  height        int,
  relevance     float,
  created_at    timestamptz DEFAULT now(),
  last_seen_at  timestamptz DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_inspoai_visual_inspo_url ON inspoai.visual_inspo(image_url);
CREATE INDEX IF NOT EXISTS idx_inspoai_visual_inspo_query ON inspoai.visual_inspo(query);
CREATE INDEX IF NOT EXISTS idx_inspoai_visual_inspo_source ON inspoai.visual_inspo(source);
CREATE INDEX IF NOT EXISTS idx_inspoai_visual_inspo_seen ON inspoai.visual_inspo(last_seen_at DESC);

CREATE TABLE IF NOT EXISTS inspoai.savee_assets (
  id          uuid DEFAULT gen_random_uuid() PRIMARY KEY,
  image_url   text NOT NULL UNIQUE,
  title       text,
  tags        text[],
  colors      jsonb,
  width       int,
  height      int,
  source_url  text,
  created_at  timestamptz DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_inspoai_savee_assets_url ON inspoai.savee_assets(image_url);

CREATE TABLE IF NOT EXISTS inspoai.search_logs (
  id            bigserial PRIMARY KEY,
  user_email    text NOT NULL,
  query         text NOT NULL,
  search_mode   text,
  industry      text,
  design_style  text,
  color         text,
  result_count  int,
  page          int DEFAULT 0,
  searched_at   timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_search_logs_email ON inspoai.search_logs(user_email);
CREATE INDEX IF NOT EXISTS idx_inspoai_search_logs_mode ON inspoai.search_logs(search_mode);
CREATE INDEX IF NOT EXISTS idx_inspoai_search_logs_searched ON inspoai.search_logs(searched_at DESC);
CREATE INDEX IF NOT EXISTS idx_inspoai_search_logs_query ON inspoai.search_logs(query);

CREATE TABLE IF NOT EXISTS inspoai.design_assets (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  src           text NOT NULL,
  thumbnail     text,
  url           text,
  title         text,
  site_name     text,
  site_domain   text,
  source        text,
  platform      text,
  ux_patterns   text[] DEFAULT '{}',
  ui_elements   text[] DEFAULT '{}',
  page_types    text[] DEFAULT '{}',
  tags          text[] DEFAULT '{}',
  fonts         text[] DEFAULT '{}',
  colors        jsonb,
  width         int,
  height        int,
  embedding     public.vector(1536),
  created_at    timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_design_assets_platform ON inspoai.design_assets(platform);
CREATE INDEX IF NOT EXISTS idx_inspoai_design_assets_site_name ON inspoai.design_assets(site_name);
CREATE INDEX IF NOT EXISTS idx_inspoai_design_assets_ux ON inspoai.design_assets USING gin(ux_patterns);
CREATE INDEX IF NOT EXISTS idx_inspoai_design_assets_page_types ON inspoai.design_assets USING gin(page_types);
CREATE INDEX IF NOT EXISTS idx_inspoai_design_assets_tags ON inspoai.design_assets USING gin(tags);

CREATE TABLE IF NOT EXISTS inspoai.landbook_websites (id bigserial PRIMARY KEY, title text, url text, description text, thumbnail text, tags text[], created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS inspoai.lapa_websites (id bigserial PRIMARY KEY, title text, url text, description text, thumbnail text, tags text[], created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS inspoai.view_port_designs (id bigserial PRIMARY KEY, title text, url text, image_url text, created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS inspoai.design_spells (id bigserial PRIMARY KEY, title text, url text, video_url text, created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS inspoai.mobbin_cache (id bigserial PRIMARY KEY, app_name text, screen_url text, tags text[], created_at timestamptz DEFAULT now());
CREATE TABLE IF NOT EXISTS inspoai.icon_cache (id bigserial PRIMARY KEY, name text, svg text, tags text[], created_at timestamptz DEFAULT now());

-- ─────────────────────────────────────────────────────────────────────────
-- 4. ROW LEVEL SECURITY (RLS) & SCHEMA GRANTS FOR POSTGREST
-- ─────────────────────────────────────────────────────────────────────────

ALTER TABLE inspoai.profiles            ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.moodboards          ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.shared_moodboards   ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.scan_results        ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.live_sessions       ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.curated_collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.visual_inspo        ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.savee_assets        ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.search_logs         ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.design_assets       ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.landbook_websites   ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.lapa_websites       ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.view_port_designs   ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.design_spells       ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.mobbin_cache        ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.icon_cache          ENABLE ROW LEVEL SECURITY;

GRANT USAGE ON SCHEMA inspoai TO anon, authenticated, service_role;
GRANT ALL ON ALL TABLES IN SCHEMA inspoai TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA inspoai TO service_role;
GRANT SELECT ON ALL TABLES IN SCHEMA inspoai TO anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA inspoai GRANT ALL ON TABLES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA inspoai GRANT ALL ON SEQUENCES TO service_role;

CREATE POLICY "anon_read_design_assets"       ON inspoai.design_assets       FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_visual_inspo"        ON inspoai.visual_inspo        FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_savee_assets"        ON inspoai.savee_assets        FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_shared_moodboards"   ON inspoai.shared_moodboards   FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_scan_results"        ON inspoai.scan_results        FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_landbook"            ON inspoai.landbook_websites   FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_lapa"                ON inspoai.lapa_websites       FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_viewport"            ON inspoai.view_port_designs   FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_design_spells"       ON inspoai.design_spells       FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_mobbin"              ON inspoai.mobbin_cache        FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_icon_cache"          ON inspoai.icon_cache          FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "anon_read_curated_collections" ON inspoai.curated_collections FOR SELECT TO anon, authenticated USING (is_published = true);

CREATE POLICY "user_read_profiles"            ON inspoai.profiles            FOR SELECT TO authenticated USING (true);
CREATE POLICY "user_update_profiles"          ON inspoai.profiles            FOR UPDATE TO authenticated USING (auth.uid()::text = id);
CREATE POLICY "user_access_moodboards"        ON inspoai.moodboards          FOR ALL    TO authenticated USING (auth.uid()::text = user_id);

CREATE POLICY "public_access_live_sessions"   ON inspoai.live_sessions       FOR ALL    TO anon, authenticated USING (true) WITH CHECK (true);

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE inspoai.live_sessions;
EXCEPTION
  WHEN duplicate_object THEN NULL;
  WHEN undefined_object THEN NULL;
END $$;

-- ─────────────────────────────────────────────────────────────────────────
-- 5. VECTOR SEARCH FUNCTION (inspoai.match_design_assets)
-- ─────────────────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION inspoai.match_design_assets(
  query_embedding public.vector(1536),
  filter_platform text DEFAULT NULL,
  filter_ux_pattern text DEFAULT NULL,
  filter_page_type text DEFAULT NULL,
  match_count int DEFAULT 100,
  offset_val int DEFAULT 0
)
RETURNS TABLE (
  id uuid, src text, thumbnail text, url text, title text,
  site_name text, site_domain text, source text, platform text,
  ux_patterns text[], ui_elements text[], page_types text[],
  tags text[], fonts text[], colors jsonb, width int, height int, similarity float
)
LANGUAGE plpgsql VOLATILE
SET search_path = inspoai, public
AS $$
BEGIN
  RETURN QUERY
  SELECT
    da.id, da.src, da.thumbnail, da.url, da.title,
    da.site_name, da.site_domain, da.source, da.platform,
    da.ux_patterns, da.ui_elements, da.page_types, da.tags,
    da.fonts, da.colors, da.width, da.height,
    1 - (da.embedding <=> query_embedding) AS similarity
  FROM inspoai.design_assets da
  WHERE
    da.embedding IS NOT NULL
    AND (filter_platform IS NULL OR da.platform = filter_platform)
    AND (filter_ux_pattern IS NULL OR da.ux_patterns @> ARRAY[filter_ux_pattern])
    AND (filter_page_type IS NULL OR da.page_types @> ARRAY[filter_page_type])
  ORDER BY da.embedding <=> query_embedding
  LIMIT match_count
  OFFSET offset_val;
END;
$$;

GRANT EXECUTE ON FUNCTION inspoai.match_design_assets TO anon, authenticated, service_role;
