-- ═══════════════════════════════════════════════════════════════════════════
-- inspoai: columns and tables the backend uses but schema_inspoai.sql lacked
-- (the upstream schema.sql lacks them too).
--
-- Found on lab-inspoai (2026-12-19): backend logs showed
--   "Could not find the 'extension' column of 'profiles' in the schema cache"
--   "Could not find the table 'inspoai.ui_generations' in the schema cache"
-- so the lab-admin profile was never created and every /api/user/* call
-- answered 404 "User not found".
--
-- Idempotent: safe to run again. Touches only schema `inspoai`.
-- Column sets come from the code that reads/writes them:
--   profiles             backend/src/services/userService.js (createUser, updateUser)
--   ui_generations       backend/src/routes/agenticUIRoutes.js (saveGeneration, sessions, shared)
--   creator_projects     backend/src/routes/creatorProjectRoutes.js
--   design_preferences   backend/src/routes/creatorProjectRoutes.js (updateUserPreferences)
--   extension_events     backend/src/services/userService.js (logUserActivity, extension events)
--   logo_searches        backend/src/services/logoService.js (cacheSearch upserts onConflict 'query')
-- ═══════════════════════════════════════════════════════════════════════════

BEGIN;

-- 1. profiles: JSONB columns written by createUser / updateUser
ALTER TABLE inspoai.profiles ADD COLUMN IF NOT EXISTS referral      jsonb DEFAULT '{}'::jsonb;
ALTER TABLE inspoai.profiles ADD COLUMN IF NOT EXISTS extension     jsonb DEFAULT '{}'::jsonb;
ALTER TABLE inspoai.profiles ADD COLUMN IF NOT EXISTS onboarding    jsonb DEFAULT '{}'::jsonb;
ALTER TABLE inspoai.profiles ADD COLUMN IF NOT EXISTS notifications jsonb DEFAULT '[]'::jsonb;

-- 2. ui_generations: Agentic UI screens
CREATE TABLE IF NOT EXISTS inspoai.ui_generations (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id         text NOT NULL,
  session_id      uuid,
  prompt          text DEFAULT '',
  platform        text DEFAULT 'ios',
  theme           text DEFAULT 'dark',
  screen_type     text DEFAULT '',
  industry        text DEFAULT '',
  title           text DEFAULT '',
  html            text,
  design_brief    jsonb DEFAULT '{}'::jsonb,
  references_used jsonb DEFAULT '[]'::jsonb,
  vision_notes    text DEFAULT '',
  canvas_x        double precision DEFAULT 60,
  canvas_y        double precision DEFAULT 60,
  canvas_width    double precision DEFAULT 393,
  canvas_height   double precision DEFAULT 892,
  timing_ms       double precision DEFAULT 0,
  created_at      timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_ui_generations_user_created
  ON inspoai.ui_generations (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_inspoai_ui_generations_session
  ON inspoai.ui_generations (session_id, created_at);

-- 3. creator_projects: Creator Studio projects
CREATE TABLE IF NOT EXISTS inspoai.creator_projects (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       text NOT NULL,
  name          text,
  description   text,
  type          text,
  design_system jsonb DEFAULT '{}'::jsonb,
  sections      jsonb DEFAULT '[]'::jsonb,
  created_at    timestamptz DEFAULT now(),
  updated_at    timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_creator_projects_user_updated
  ON inspoai.creator_projects (user_id, updated_at DESC);

-- 4. design_preferences: one row per user (read with .eq('user_id').single())
CREATE TABLE IF NOT EXISTS inspoai.design_preferences (
  user_id             text PRIMARY KEY,
  style_profile       jsonb DEFAULT '{}'::jsonb,
  interaction_history jsonb DEFAULT '[]'::jsonb,
  ai_learning         jsonb DEFAULT '{}'::jsonb,
  stats               jsonb DEFAULT '{}'::jsonb,
  created_at          timestamptz DEFAULT now(),
  updated_at          timestamptz DEFAULT now()
);

-- 5. extension_events: extension + app activity log (admin views filter by email/type/date)
CREATE TABLE IF NOT EXISTS inspoai.extension_events (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    text,
  email      text,
  event_type text NOT NULL,
  metadata   jsonb DEFAULT '{}'::jsonb,
  created_at timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_inspoai_extension_events_created
  ON inspoai.extension_events (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_inspoai_extension_events_type_created
  ON inspoai.extension_events (event_type, created_at DESC);

-- 6. logo_searches: logo lookup cache (upsert onConflict 'query' needs query unique)
CREATE TABLE IF NOT EXISTS inspoai.logo_searches (
  query      text PRIMARY KEY,
  type       text,
  payload    jsonb DEFAULT '{}'::jsonb,
  created_at timestamptz DEFAULT now(),
  updated_at timestamptz DEFAULT now()
);

-- 7. RLS + grants, same model as the rest of schema_inspoai.sql:
--    the backend uses service_role (bypasses RLS); anon/authenticated get only
--    what a policy allows. logo_searches is a public cache like icon_cache.
ALTER TABLE inspoai.ui_generations     ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.creator_projects   ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.design_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.extension_events   ENABLE ROW LEVEL SECURITY;
ALTER TABLE inspoai.logo_searches      ENABLE ROW LEVEL SECURITY;

GRANT ALL ON inspoai.ui_generations, inspoai.creator_projects, inspoai.design_preferences,
             inspoai.extension_events, inspoai.logo_searches TO service_role;
GRANT SELECT ON inspoai.logo_searches TO anon, authenticated;

DROP POLICY IF EXISTS "anon_read_logo_searches" ON inspoai.logo_searches;
CREATE POLICY "anon_read_logo_searches" ON inspoai.logo_searches
  FOR SELECT TO anon, authenticated USING (true);

COMMIT;

-- PostgREST caches the schema: reload it so the new columns/tables are seen.
NOTIFY pgrst, 'reload schema';
