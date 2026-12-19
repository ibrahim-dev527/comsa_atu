-- ═══════════════════════════════════════════════════════════
-- COMSA–ATU WEBSITE · COMPLETE CLEAN-SLATE DATABASE SETUP
-- Supabase → SQL Editor → New query → paste ALL → Run
-- Safe to run more than once. It ERASES the 4 site tables.
-- ═══════════════════════════════════════════════════════════

-- Tables: events, posts, past_questions, gallery_photos, messages
-- 1. WIPE OLD TABLES --------------------------------------------------
DROP TABLE IF EXISTS public.gallery_photos  CASCADE;
DROP TABLE IF EXISTS public.past_questions  CASCADE;
DROP TABLE IF EXISTS public.posts           CASCADE;
DROP TABLE IF EXISTS public.events          CASCADE;
DROP TABLE IF EXISTS public.messages        CASCADE;

-- 2. WIPE ALL OLD STORAGE POLICIES (any name) -------------------------
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT policyname FROM pg_policies
           WHERE schemaname = 'storage' AND tablename = 'objects'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON storage.objects', r.policyname);
  END LOOP;
END $$;

-- 3. TABLES ------------------------------------------------------------
CREATE TABLE public.events (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title       text NOT NULL,
  description text,
  category    text,
  event_date  date NOT NULL,
  event_time  text,
  venue       text,
  audience    text,
  status      text NOT NULL DEFAULT 'upcoming',
  icon        text DEFAULT '🎉',
  image_url   text,
  week_group  text,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.posts (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title       text NOT NULL,
  excerpt     text,
  content     text,
  category    text DEFAULT 'news',
  author      text DEFAULT 'COMSA Secretariat',
  image_url   text,
  is_featured boolean NOT NULL DEFAULT false,
  tags        text[] DEFAULT '{}',
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.past_questions (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_title text NOT NULL,
  course_code  text,
  year_sem     text,
  programme    text,
  pdf_url      text,
  storage_path text,
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE public.gallery_photos (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  caption      text,
  image_url    text,
  storage_path text,
  created_at   timestamptz NOT NULL DEFAULT now()
);

-- Messages sent from the website Contact page (read by the admin inbox)
CREATE TABLE public.messages (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name       text NOT NULL CHECK (char_length(name)    BETWEEN 1 AND 120),
  phone      text NOT NULL CHECK (char_length(phone)   BETWEEN 7 AND 20),
  programme  text CHECK (char_length(programme) <= 120),
  level      text CHECK (char_length(level)     <= 60),
  subject    text CHECK (char_length(subject)   <= 120),
  send_to    text NOT NULL DEFAULT 'pro' CHECK (send_to IN ('pro','sec')),
  message    text NOT NULL CHECK (char_length(message) BETWEEN 1 AND 2000),
  status     text NOT NULL DEFAULT 'new' CHECK (status IN ('new','read','replied')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX events_date_idx    ON public.events (event_date);
CREATE INDEX posts_created_idx  ON public.posts (created_at DESC);
CREATE INDEX pq_created_idx     ON public.past_questions (created_at DESC);
CREATE INDEX gallery_created_idx ON public.gallery_photos (created_at DESC);
CREATE INDEX messages_created_idx ON public.messages (created_at DESC);

-- 4. ROW LEVEL SECURITY: everyone reads, only logged-in admin writes ---
ALTER TABLE public.events          ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.posts           ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.past_questions  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gallery_photos  ENABLE ROW LEVEL SECURITY;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['events','posts','past_questions','gallery_photos'] LOOP
    EXECUTE format('CREATE POLICY "Public read" ON public.%I FOR SELECT TO anon, authenticated USING (true)', t);
    EXECUTE format('CREATE POLICY "Admin insert" ON public.%I FOR INSERT TO authenticated WITH CHECK (auth.uid() IS NOT NULL)', t);
    EXECUTE format('CREATE POLICY "Admin update" ON public.%I FOR UPDATE TO authenticated USING (auth.uid() IS NOT NULL) WITH CHECK (auth.uid() IS NOT NULL)', t);
    EXECUTE format('CREATE POLICY "Admin delete" ON public.%I FOR DELETE TO authenticated USING (auth.uid() IS NOT NULL)', t);
  END LOOP;
END $$;

-- MESSAGES: the public can ONLY send (insert). Only the logged-in admin can read, update or delete.
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Public can send" ON public.messages FOR INSERT TO anon, authenticated WITH CHECK (status = 'new');
CREATE POLICY "Admin read"   ON public.messages FOR SELECT TO authenticated USING (auth.uid() IS NOT NULL);
CREATE POLICY "Admin update" ON public.messages FOR UPDATE TO authenticated USING (auth.uid() IS NOT NULL) WITH CHECK (auth.uid() IS NOT NULL);
CREATE POLICY "Admin delete" ON public.messages FOR DELETE TO authenticated USING (auth.uid() IS NOT NULL);

GRANT USAGE ON SCHEMA public TO anon, authenticated;
GRANT INSERT ON public.messages TO anon;
GRANT ALL    ON public.messages TO authenticated;
GRANT SELECT ON public.events, public.posts, public.past_questions, public.gallery_photos TO anon;
GRANT ALL    ON public.events, public.posts, public.past_questions, public.gallery_photos TO authenticated;

-- 5. STORAGE BUCKETS (public so images/PDFs show on the website) ------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('gallery', 'gallery', true, 10485760,
     ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/gif']),
  ('past-questions', 'past-questions', true, 20971520,
     ARRAY['application/pdf'])
ON CONFLICT (id) DO UPDATE SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- 6. STORAGE POLICIES ---------------------------------------------------
CREATE POLICY "Public read site files" ON storage.objects
  FOR SELECT TO anon, authenticated
  USING (bucket_id IN ('gallery','past-questions'));

CREATE POLICY "Admin upload site files" ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (bucket_id IN ('gallery','past-questions') AND auth.uid() IS NOT NULL);

CREATE POLICY "Admin update site files" ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id IN ('gallery','past-questions') AND auth.uid() IS NOT NULL)
  WITH CHECK (bucket_id IN ('gallery','past-questions'));

CREATE POLICY "Admin delete site files" ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id IN ('gallery','past-questions') AND auth.uid() IS NOT NULL);

-- 7. REFRESH API CACHE --------------------------------------------------
NOTIFY pgrst, 'reload schema';

-- DONE ✅
