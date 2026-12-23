-- This verification step must follow 0002_preserve_legacy_schema.up.sql and
-- 0001_init.up.sql in the same transaction. If the bootstrap is omitted or
-- incomplete, psql --single-transaction rolls the archive step back.

DO $migration$
DECLARE
  expected_tables TEXT[] := ARRAY[
    'account_exports',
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
      'Refusing to verify legacy-schema upgrade: explicit archive-upgrade transaction flag is missing';
  END IF;

  SELECT COALESCE(array_agg(c.relname::TEXT ORDER BY c.relname), ARRAY[]::TEXT[])
    INTO actual_tables
    FROM pg_class AS c
    JOIN pg_namespace AS n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p');

  IF actual_tables IS DISTINCT FROM expected_tables THEN
    RAISE EXCEPTION
      'Refusing to complete legacy-schema upgrade: canonical bootstrap is missing or incomplete. Public tables found: %',
      actual_tables;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'legacy_pre_v1_3') THEN
    RAISE EXCEPTION
      'Refusing to complete legacy-schema upgrade: legacy_pre_v1_3 archive schema is missing';
  END IF;
END;
$migration$;
