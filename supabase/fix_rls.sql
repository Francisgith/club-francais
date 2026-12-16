-- ============================================================================
-- Fix: enable Row-Level Security (RLS) on all public tables without weakening
--      existing fine-grained policies from 1_INSTALLATION.sql
-- Resolves Supabase alert "rls_disabled_in_public"
-- Run this in: Supabase Dashboard -> SQL Editor
-- ============================================================================

-- 1) Enable RLS dynamically on every existing table in schema `public`
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT tablename
    FROM pg_tables
    WHERE schemaname = 'public'
      AND rowsecurity = false
  LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY;', r.tablename);
  END LOOP;
END $$;

-- 2) Policies for optional tables outside 1_INSTALLATION.sql (only if present)
DO $$
BEGIN
  IF to_regclass('public.app_settings') IS NOT NULL THEN
    DROP POLICY IF EXISTS "auth_all_app_settings" ON public.app_settings;
    DROP POLICY IF EXISTS "app_settings_read" ON public.app_settings;
    CREATE POLICY "app_settings_read"
      ON public.app_settings FOR SELECT
      TO authenticated
      USING (public.is_active_user());

    DROP POLICY IF EXISTS "app_settings_admin_write" ON public.app_settings;
    CREATE POLICY "app_settings_admin_write"
      ON public.app_settings FOR ALL
      TO authenticated
      USING (public.is_admin())
      WITH CHECK (public.is_admin());
  END IF;

  IF to_regclass('public.activities') IS NOT NULL THEN
    DROP POLICY IF EXISTS "auth_all_activities" ON public.activities;
    DROP POLICY IF EXISTS "activities_read" ON public.activities;
    CREATE POLICY "activities_read"
      ON public.activities FOR SELECT
      TO authenticated
      USING (public.is_active_user());

    DROP POLICY IF EXISTS "activities_staff_write" ON public.activities;
    CREATE POLICY "activities_staff_write"
      ON public.activities FOR ALL
      TO authenticated
      USING (public.is_responsable() OR public.is_admin())
      WITH CHECK (public.is_responsable() OR public.is_admin());
  END IF;
END $$;

-- 3) Remove any legacy overly permissive "auth_all_*" policies if previously applied
DO $$
DECLARE
  t text;
BEGIN
  FOR t IN
    SELECT tablename
    FROM pg_tables
    WHERE schemaname = 'public'
  LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I;', 'auth_all_' || t, t);
  END LOOP;
END $$;

NOTIFY pgrst, 'reload schema';
