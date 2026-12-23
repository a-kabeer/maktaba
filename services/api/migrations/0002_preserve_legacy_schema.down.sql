-- Rollback is intentionally limited to an unused canonical schema. Once the
-- new public model contains user data, do not drop it to restore the archived
-- model; perform a separately reviewed reverse data migration instead.

DO $migration$
DECLARE
  canonical_table TEXT;
  canonical_tables TEXT[] := ARRAY[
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
  has_rows BOOLEAN;
BEGIN
  IF current_setting('maktaba.allow_legacy_archive_rollback', TRUE) IS DISTINCT FROM 'on' THEN
    RAISE EXCEPTION
      'Refusing rollback: apply this file with SET LOCAL maktaba.allow_legacy_archive_rollback = on in the same transaction';
  END IF;

  SELECT COALESCE(array_agg(c.relname::TEXT ORDER BY c.relname), ARRAY[]::TEXT[])
    INTO actual_tables
    FROM pg_class AS c
    JOIN pg_namespace AS n ON n.oid = c.relnamespace
   WHERE n.nspname = 'public'
     AND c.relkind IN ('r', 'p');

  IF actual_tables IS DISTINCT FROM canonical_tables THEN
    RAISE EXCEPTION
      'Refusing rollback: public tables do not match the expected canonical layout. Found: %',
      actual_tables;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'legacy_pre_v1_3') THEN
    RAISE EXCEPTION 'Refusing rollback: schema legacy_pre_v1_3 does not exist';
  END IF;

  FOREACH canonical_table IN ARRAY canonical_tables LOOP
    EXECUTE format('SELECT EXISTS (SELECT 1 FROM public.%I)', canonical_table)
      INTO has_rows;
    IF has_rows THEN
      RAISE EXCEPTION
        'Refusing rollback: public.% contains data; keep the archived schema and plan a data migration',
        canonical_table;
    END IF;
  END LOOP;
END;
$migration$;

-- RESTRICT is deliberate: unexpected dependencies must stop the rollback.
DROP TABLE
  public.account_exports,
  public.auth_identities,
  public.bookmarks,
  public.device_download_history,
  public.devices,
  public.email_otp_challenges,
  public.highlights,
  public.ignored_books,
  public.notes,
  public.reading_progress,
  public.reading_sessions,
  public.refresh_tokens,
  public.research_workspaces,
  public.restore_preferences,
  public.search_scopes,
  public.sync_changes,
  public.user_library_items,
  public.user_sync_state,
  public.users,
  public.workspace_items;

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
      'ALTER TABLE legacy_pre_v1_3.%I SET SCHEMA public',
      legacy_table
    );
  END LOOP;
END;
$migration$;

DROP SCHEMA legacy_pre_v1_3;
