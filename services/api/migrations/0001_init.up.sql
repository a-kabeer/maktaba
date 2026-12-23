-- Maktabatul Kabeer: Cloud PostgreSQL 16 LTS Initial Schema
-- Active SSOT: docs/ADR-001_v1.3_unified.md (Rev 1.3)
-- Note: Off-DB keyed HMAC deletion ledgers (deleted_user_ids & refresh-token tombstones)
-- live outside PostgreSQL (isolated R2 / auth tombstone store per docs/03_deployment_and_ops_runbook.md)
-- so DR restores never resurrect deleted accounts.

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================================
-- 1. Identity, Auth & Devices
-- ============================================================================

CREATE TABLE IF NOT EXISTS users (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email      TEXT NOT NULL UNIQUE,
  locale     TEXT NOT NULL DEFAULT 'ur' CHECK (locale IN ('ur', 'ar', 'en')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS auth_identities (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider         TEXT NOT NULL CHECK (provider IN ('email_otp', 'google', 'apple')),
  provider_subject TEXT NOT NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (provider, provider_subject)
);
CREATE INDEX IF NOT EXISTS idx_auth_identities_user ON auth_identities(user_id);

CREATE TABLE IF NOT EXISTS email_otp_challenges (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  email            TEXT NOT NULL,
  code_hmac_hex    TEXT NOT NULL,
  attempt_count    INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0 AND attempt_count <= 5),
  expires_at       TIMESTAMPTZ NOT NULL,
  consumed_at      TIMESTAMPTZ NULL,
  invalidated_at   TIMESTAMPTZ NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_otp_email_active
  ON email_otp_challenges(email, created_at DESC)
  WHERE consumed_at IS NULL AND invalidated_at IS NULL;

CREATE TABLE IF NOT EXISTS devices (
  id           UUID PRIMARY KEY,
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_name  TEXT NOT NULL,
  platform     TEXT NOT NULL CHECK (platform IN ('android', 'ios', 'desktop', 'web')),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_sync_at TIMESTAMPTZ NULL,
  revoked_at   TIMESTAMPTZ NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_devices_user ON devices(user_id, revoked_at);

CREATE TABLE IF NOT EXISTS refresh_tokens (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id      UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  family_id      UUID NOT NULL,
  token_sha256   TEXT NOT NULL UNIQUE,
  rotated_at     TIMESTAMPTZ NULL,
  revoked_at     TIMESTAMPTZ NULL,
  expires_at     TIMESTAMPTZ NOT NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_rt_family ON refresh_tokens(family_id);
CREATE INDEX IF NOT EXISTS idx_rt_user_device ON refresh_tokens(user_id, device_id);

-- ============================================================================
-- 2. Account Preferences, Device History & Data Exports
-- ============================================================================

CREATE TABLE IF NOT EXISTS restore_preferences (
  user_id                    UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  sync_annotations_enabled   BOOLEAN NOT NULL DEFAULT TRUE,
  sync_history_enabled       BOOLEAN NOT NULL DEFAULT TRUE,
  remember_downloads_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  -- v1.1 Smart Restore fields (not exposed in v1.0 UI/API)
  wifi_only_default          BOOLEAN NOT NULL DEFAULT TRUE,
  auto_download_enabled      BOOLEAN NOT NULL DEFAULT FALSE,
  preferred_restore_format   TEXT NOT NULL DEFAULT 'unicode' CHECK (preferred_restore_format IN ('unicode', 'pdf', 'both')),
  updated_at                 TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS device_download_history (
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id        UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  book_id          TEXT NOT NULL,
  edition_id       TEXT NOT NULL,
  format           TEXT NOT NULL CHECK (format IN ('unicode', 'pdf')),
  book_version     INTEGER NOT NULL CHECK (book_version >= 1),
  freshness_state  TEXT NOT NULL CHECK (freshness_state IN ('installed_recent', 'installed_unconfirmed', 'stale_unknown', 'previously_downloaded')),
  reported_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, device_id, book_id, edition_id, format)
);

CREATE TABLE IF NOT EXISTS account_exports (
  export_id     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status        TEXT NOT NULL CHECK (status IN ('queued', 'ready', 'failed', 'expired')),
  object_key    TEXT NULL,
  expires_at    TIMESTAMPTZ NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  completed_at  TIMESTAMPTZ NULL
);
CREATE INDEX IF NOT EXISTS idx_exports_user ON account_exports(user_id, created_at DESC);

-- ============================================================================
-- 3. Per-User Gapless Sync State & Change Log
-- ============================================================================

CREATE TABLE IF NOT EXISTS user_sync_state (
  user_id                 UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  current_revision        BIGINT NOT NULL DEFAULT 0 CHECK (current_revision >= 0),
  min_available_revision  BIGINT NOT NULL DEFAULT 0 CHECK (min_available_revision >= 0),
  tombstone_pruned_before TIMESTAMPTZ NULL,
  updated_at              TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sync_changes (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  revision           BIGINT NOT NULL CHECK (revision >= 1),
  change_id          UUID NOT NULL,
  device_id          UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  entity_type        TEXT NOT NULL CHECK (entity_type IN (
    'bookmark', 'note', 'highlight', 'reading_progress',
    'workspace', 'workspace_item', 'search_scope',
    'reading_session', 'ignored_book', 'library_item'
  )),
  entity_id          TEXT NOT NULL,
  operation          TEXT NOT NULL CHECK (operation IN ('upsert', 'delete')),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  payload_json       JSONB NOT NULL,
  PRIMARY KEY (user_id, revision),
  UNIQUE (user_id, change_id)
);
CREATE INDEX IF NOT EXISTS idx_sync_changes_user_entity
  ON sync_changes(user_id, entity_type, entity_id);

-- ============================================================================
-- 4. Synced User Entities (10 Entities Aligned with schemas/sqlite/004_user_data.sql)
-- Composite-PK tables expose a generated cursor_key ('{book_id}::{edition_id}')
-- so /api/v1/sync/snapshot/page keyset pagination (cursor_key > after_id) is uniform.
-- ============================================================================

CREATE TABLE IF NOT EXISTS user_library_items (
  user_id           UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  book_id           TEXT NOT NULL,
  edition_id        TEXT NOT NULL,
  cursor_key        TEXT GENERATED ALWAYS AS (book_id || '::' || edition_id) STORED,
  preferred_format  TEXT NOT NULL CHECK (preferred_format IN ('unicode', 'pdf', 'both')),
  added_at          TIMESTAMPTZ NOT NULL,
  revision          BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id         UUID NOT NULL,
  deleted_at        TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_pg_uli_snapshot
  ON user_library_items(user_id, cursor_key) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS bookmarks (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                 UUID NOT NULL,
  book_id            TEXT NOT NULL,
  edition_id         TEXT NOT NULL,
  passage_id         TEXT NULL,
  pdf_page_no        INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
  label              TEXT NULL,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id),
  CHECK (passage_id IS NOT NULL OR pdf_page_no IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS idx_pg_bm_snapshot
  ON bookmarks(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS notes (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                 UUID NOT NULL,
  book_id            TEXT NOT NULL,
  edition_id         TEXT NOT NULL,
  passage_id         TEXT NULL,
  pdf_page_no        INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
  body_markdown      TEXT NOT NULL,
  conflict_of_id     UUID NULL,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX IF NOT EXISTS idx_pg_notes_snapshot
  ON notes(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS highlights (
  user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                  UUID NOT NULL,
  book_id             TEXT NOT NULL,
  edition_id          TEXT NOT NULL,
  anchor_type         TEXT NOT NULL CHECK (anchor_type IN ('unicode', 'pdf')),
  passage_id          TEXT NULL,
  char_start          INTEGER NULL,
  char_end            INTEGER NULL,
  pdf_page_no         INTEGER NULL,
  pdf_rects_norm_json JSONB NULL,
  color               TEXT NOT NULL,
  revision            BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at   TIMESTAMPTZ NOT NULL,
  server_received_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id           UUID NOT NULL,
  deleted_at          TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id),
  CHECK (
    (anchor_type = 'unicode' AND passage_id IS NOT NULL AND char_start >= 0 AND char_end > char_start)
    OR (anchor_type = 'pdf' AND pdf_page_no >= 1 AND pdf_rects_norm_json IS NOT NULL)
  )
);
CREATE INDEX IF NOT EXISTS idx_pg_hl_snapshot
  ON highlights(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS reading_progress (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  book_id            TEXT NOT NULL,
  edition_id         TEXT NOT NULL,
  cursor_key         TEXT GENERATED ALWAYS AS (book_id || '::' || edition_id) STORED,
  passage_id         TEXT NULL,
  pdf_page_no        INTEGER NULL CHECK (pdf_page_no IS NULL OR pdf_page_no >= 1),
  active_mode        TEXT NOT NULL CHECK (active_mode IN ('unicode', 'pdf')),
  scroll_ratio       DOUBLE PRECISION NOT NULL CHECK (scroll_ratio >= 0.0 AND scroll_ratio <= 1.0),
  device_id          UUID NOT NULL,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_pg_rp_snapshot
  ON reading_progress(user_id, cursor_key) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS research_workspaces (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                 UUID NOT NULL,
  title              TEXT NOT NULL,
  description        TEXT NULL,
  conflict_of_id     UUID NULL,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX IF NOT EXISTS idx_pg_rw_snapshot
  ON research_workspaces(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS workspace_items (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                 UUID NOT NULL,
  workspace_id       UUID NOT NULL,
  item_type          TEXT NOT NULL CHECK (item_type IN ('passage', 'bookmark', 'note', 'highlight', 'page_range')),
  book_id            TEXT NOT NULL,
  edition_id         TEXT NOT NULL,
  passage_id         TEXT NULL,
  end_passage_id     TEXT NULL,
  start_page         INTEGER NULL,
  end_page           INTEGER NULL,
  include_pdf_scan   BOOLEAN NOT NULL DEFAULT FALSE,
  ref_entity_id      UUID NULL,
  sort_order         INTEGER NOT NULL,
  annotation         TEXT NULL,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id),
  FOREIGN KEY (user_id, workspace_id) REFERENCES research_workspaces(user_id, id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_pg_wi_snapshot
  ON workspace_items(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS search_scopes (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                 UUID NOT NULL,
  name               TEXT NOT NULL,
  scope_type         TEXT NOT NULL CHECK (scope_type IN ('static_books', 'dynamic_rule')),
  book_ids_json      JSONB NULL,
  rule_json          JSONB NULL,
  saved_query_json   JSONB NULL,
  sort_order         INTEGER NOT NULL DEFAULT 0,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX IF NOT EXISTS idx_pg_ss_snapshot
  ON search_scopes(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS reading_sessions (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                 UUID NOT NULL,
  name               TEXT NOT NULL,
  tabs_json          JSONB NOT NULL,
  active_tab_idx     INTEGER NOT NULL DEFAULT 0,
  is_autosave        BOOLEAN NOT NULL DEFAULT FALSE,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX IF NOT EXISTS idx_pg_rs_snapshot
  ON reading_sessions(user_id, id) WHERE deleted_at IS NULL;

CREATE TABLE IF NOT EXISTS ignored_books (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  book_id            TEXT NOT NULL,
  edition_id         TEXT NOT NULL,
  cursor_key         TEXT GENERATED ALWAYS AS (book_id || '::' || edition_id) STORED,
  revision           BIGINT NOT NULL DEFAULT 0 CHECK (revision >= 0),
  client_updated_at  TIMESTAMPTZ NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  device_id          UUID NOT NULL,
  deleted_at         TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_pg_ib_snapshot
  ON ignored_books(user_id, cursor_key) WHERE deleted_at IS NULL;
