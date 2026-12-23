-- Upgrade bridge for the pre-v1.3 PostgreSQL schema found in existing volumes.
-- Its table names overlap the canonical model, but its columns and constraints
-- are materially different. Preserve the complete old model under a separate
-- schema, then apply 0001_init.up.sql and 0002_preserve_legacy_schema.verify.sql
-- in the same transaction to create and verify the canonical public model.
-- No legacy rows are copied, rewritten, or discarded. Do not run this archive
-- step by itself; the explicit opt-in flag and final verification are required.

DO $migration$
DECLARE
  expected_tables TEXT[] := ARRAY[
    'auth_identities',
    'bookmarks',
    'device_download_history',
    'devices',
    'email_otp_challenges',
    'highlights',
    'ignored_books',
    'notes',
    'reading_progress',
    'reading_sessions',
    'refresh_tokens',
    'research_workspaces',
    'restore_preferences',
    'search_scopes',
    'sync_changes',
    'user_library_items',
    'user_sync_state',
    'users',
    'workspace_items'
  ];
  actual_tables TEXT[];
BEGIN
  IF current_setting('maktaba.allow_legacy_archive_upgrade', TRUE) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION
      'Refusing legacy-schema upgrade: apply this file with SET LOCAL maktaba.allow_legacy_archive_upgrade = on in the same transaction as 0001_init.up.sql';
  END IF;

  SELECT COALESCE(array_agg(c.relname::TEXT ORDER BY c.relname), ARRAY[]::TEXT[])
    INTO actual_tables
    FROM pg_class AS c
    JOIN pg_namespace AS n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p');

  IF actual_tables IS DISTINCT FROM expected_tables THEN
    RAISE EXCEPTION
      'Refusing legacy-schema upgrade: public tables do not match the audited pre-v1.3 layout. Found: %',
      actual_tables;
  END IF;

  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'legacy_pre_v1_3') THEN
    RAISE EXCEPTION 'Refusing legacy-schema upgrade: schema legacy_pre_v1_3 already exists';
  END IF;

  IF NOT EXISTS (
       SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'primary_email'
     )
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'auth_identities' AND column_name = 'email_verified'
     )
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'email_otp_challenges' AND column_name = 'code_hmac'
     )
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public' AND table_name = 'devices' AND column_name = 'device_class'
     ) THEN
    RAISE EXCEPTION 'Refusing legacy-schema upgrade: required pre-v1.3 column signature was not found';
  END IF;
END;
$migration$;

CREATE SCHEMA legacy_pre_v1_3;

DO $migration$
DECLARE
  legacy_table TEXT;
  legacy_tables TEXT[] := ARRAY[
    'auth_identities',
    'bookmarks',
    'device_download_history',
    'devices',
    'email_otp_challenges',
    'highlights',
    'ignored_books',
    'notes',
    'reading_progress',
    'reading_sessions',
    'refresh_tokens',
    'research_workspaces',
    'restore_preferences',
    'search_scopes',
    'sync_changes',
    'user_library_items',
    'user_sync_state',
    'users',
    'workspace_items'
  ];
BEGIN
  FOREACH legacy_table IN ARRAY legacy_tables LOOP
    EXECUTE format(
      'ALTER TABLE public.%I SET SCHEMA legacy_pre_v1_3',
      legacy_table
    );
  END LOOP;
END;
$migration$;
