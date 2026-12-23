-- Reversible down migration for 0001_init.up.sql
DROP TABLE IF EXISTS deleted_user_ids;
DROP TABLE IF EXISTS ignored_books;
DROP TABLE IF EXISTS reading_sessions;
DROP TABLE IF EXISTS search_scopes;
DROP TABLE IF EXISTS workspace_items;
DROP TABLE IF EXISTS research_workspaces;
DROP TABLE IF EXISTS reading_progress;
DROP TABLE IF EXISTS highlights;
DROP TABLE IF EXISTS notes;
DROP TABLE IF EXISTS bookmarks;
DROP TABLE IF EXISTS restore_preferences;
DROP TABLE IF EXISTS device_download_history;
DROP TABLE IF EXISTS account_exports;
DROP TABLE IF EXISTS user_library_items;
DROP TABLE IF EXISTS sync_changes;
DROP TABLE IF EXISTS user_sync_state;
DROP TABLE IF EXISTS refresh_tokens;
DROP TABLE IF EXISTS devices;
DROP TABLE IF EXISTS email_otp_challenges;
DROP TABLE IF EXISTS auth_identities;
DROP TABLE IF EXISTS users;

-- pgcrypto is shared infrastructure and intentionally remains installed.
