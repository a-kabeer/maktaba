-- Maktabatul Kabeer: PostgreSQL 16 LTS Cloud Schema (T-004, ADR-001 Rev 1.3)
CREATE EXTENSION IF NOT EXISTS citext;

CREATE TABLE users (
  id            UUID PRIMARY KEY,
  primary_email CITEXT NULL,
  display_name  TEXT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  deleted_at    TIMESTAMPTZ NULL
);
CREATE UNIQUE INDEX idx_users_email_active ON users(primary_email) WHERE deleted_at IS NULL;

CREATE TABLE auth_identities (
  id               UUID PRIMARY KEY,
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider         TEXT NOT NULL CHECK (provider IN ('email_otp','google','apple')),
  provider_subject TEXT NOT NULL,
  email            CITEXT NULL,
  email_verified   BOOLEAN NOT NULL DEFAULT FALSE,
  verified_at      TIMESTAMPTZ NOT NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (provider, provider_subject)
);
CREATE INDEX idx_ai_user ON auth_identities(user_id);

CREATE TABLE email_otp_challenges (
  id             UUID PRIMARY KEY,
  email          CITEXT NOT NULL,
  code_hmac      BYTEA NOT NULL,
  expires_at     TIMESTAMPTZ NOT NULL,
  attempts       SMALLINT NOT NULL DEFAULT 0 CHECK (attempts >= 0 AND attempts <= 5),
  consumed_at    TIMESTAMPTZ NULL,
  invalidated_at TIMESTAMPTZ NULL,
  request_ip     INET NOT NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_otp_email_active ON email_otp_challenges(email, created_at DESC)
  WHERE consumed_at IS NULL AND invalidated_at IS NULL;

CREATE TABLE devices (
  id           UUID PRIMARY KEY,
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_name  TEXT NOT NULL,
  platform     TEXT NOT NULL CHECK (platform IN ('android','ios','windows','macos','linux','web')),
  device_class TEXT NOT NULL CHECK (device_class IN ('mobile','desktop','web')),
  app_version  TEXT NOT NULL,
  last_sync_at TIMESTAMPTZ NULL,
  revoked_at   TIMESTAMPTZ NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_devices_user_active ON devices(user_id, revoked_at);

CREATE TABLE refresh_tokens (
  id           UUID PRIMARY KEY,
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id    UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  family_id    UUID NOT NULL,
  token_sha256 BYTEA NOT NULL UNIQUE,
  expires_at   TIMESTAMPTZ NOT NULL,
  rotated_at   TIMESTAMPTZ NULL,
  revoked_at   TIMESTAMPTZ NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_rt_family ON refresh_tokens(family_id);
CREATE INDEX idx_rt_user_device ON refresh_tokens(user_id, device_id);

CREATE TABLE user_sync_state (
  user_id                 UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  current_revision        BIGINT NOT NULL DEFAULT 0 CHECK (current_revision >= 0),
  min_available_revision  BIGINT NOT NULL DEFAULT 0 CHECK (min_available_revision >= 0),
  tombstone_pruned_before TIMESTAMPTZ NULL,
  updated_at              TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE sync_changes (
  user_id            UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  revision           BIGINT NOT NULL CHECK (revision > 0),
  device_id          UUID NOT NULL REFERENCES devices(id),
  change_id          UUID NOT NULL,
  entity_type        TEXT NOT NULL,
  entity_id          TEXT NOT NULL,
  operation          TEXT NOT NULL CHECK (operation IN ('upsert','delete')),
  payload_json       JSONB NOT NULL,
  server_received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, revision),
  UNIQUE (user_id, change_id)
);
CREATE INDEX idx_sc_pruning ON sync_changes(user_id, server_received_at);

CREATE TABLE user_library_items (
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  book_id          TEXT NOT NULL,
  edition_id       TEXT NOT NULL,
  preferred_format TEXT NOT NULL CHECK (preferred_format IN ('unicode','pdf','both')),
  added_at         TIMESTAMPTZ NOT NULL,
  revision         BIGINT NOT NULL,
  updated_at       TIMESTAMPTZ NOT NULL,
  deleted_at       TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, book_id, edition_id)
);
CREATE INDEX idx_pg_uli_snap ON user_library_items(user_id, revision);

CREATE TABLE device_download_history (
  id                UUID PRIMARY KEY,
  user_id           UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_id         UUID NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
  book_id           TEXT NOT NULL,
  edition_id        TEXT NOT NULL,
  format            TEXT NOT NULL CHECK (format IN ('unicode','pdf')),
  book_version      INTEGER NOT NULL,
  completed_at      TIMESTAMPTZ NOT NULL,
  last_confirmed_at TIMESTAMPTZ NOT NULL,
  removed_at        TIMESTAMPTZ NULL,
  UNIQUE (user_id, device_id, book_id, edition_id, format)
);
CREATE INDEX idx_ddh_user_device ON device_download_history(user_id, device_id, removed_at);

CREATE TABLE restore_preferences (
  user_id                    UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  sync_annotations_enabled   BOOLEAN NOT NULL DEFAULT TRUE,
  sync_history_enabled       BOOLEAN NOT NULL DEFAULT TRUE,
  remember_downloads_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  wifi_only_default          BOOLEAN NOT NULL DEFAULT TRUE,
  auto_download_enabled      BOOLEAN NOT NULL DEFAULT FALSE,
  preferred_restore_format   TEXT NOT NULL DEFAULT 'unicode' CHECK (preferred_restore_format IN ('unicode','pdf','both')),
  revision                   BIGINT NOT NULL DEFAULT 0,
  updated_at                 TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE bookmarks (
  user_id     UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id          UUID NOT NULL,
  book_id     TEXT NOT NULL,
  edition_id  TEXT NOT NULL,
  passage_id  TEXT NULL,
  pdf_page_no INTEGER NULL,
  label       TEXT NULL,
  revision    BIGINT NOT NULL,
  updated_at  TIMESTAMPTZ NOT NULL,
  deleted_at  TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id),
  CHECK (passage_id IS NOT NULL OR pdf_page_no IS NOT NULL)
);
CREATE INDEX idx_pg_bm_snap ON bookmarks(user_id, revision);

CREATE TABLE notes (
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id             UUID NOT NULL,
  book_id        TEXT NOT NULL,
  edition_id     TEXT NOT NULL,
  passage_id     TEXT NULL,
  pdf_page_no    INTEGER NULL,
  body_markdown  TEXT NOT NULL,
  conflict_of_id UUID NULL,
  revision       BIGINT NOT NULL,
  updated_at     TIMESTAMPTZ NOT NULL,
  deleted_at     TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX idx_pg_notes_snap ON notes(user_id, revision);

CREATE TABLE highlights (
  user_id             UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id                  UUID NOT NULL,
  book_id             TEXT NOT NULL,
  edition_id          TEXT NOT NULL,
  anchor_type         TEXT NOT NULL CHECK (anchor_type IN ('unicode','pdf')),
  passage_id          TEXT NULL,
  char_start          INTEGER NULL,
  char_end            INTEGER NULL,
  pdf_page_no         INTEGER NULL,
  pdf_rects_norm_json JSONB NULL,
  color               TEXT NOT NULL,
  revision            BIGINT NOT NULL,
  updated_at          TIMESTAMPTZ NOT NULL,
  deleted_at          TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id),
  CHECK (
    (anchor_type = 'unicode' AND passage_id IS NOT NULL AND char_start >= 0 AND char_end > char_start)
    OR (anchor_type = 'pdf' AND pdf_page_no >= 1 AND pdf_rects_norm_json IS NOT NULL)
  )
);
CREATE INDEX idx_pg_hl_snap ON highlights(user_id, revision);

CREATE TABLE reading_progress (
  user_id                   UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  book_id                   TEXT NOT NULL,
  edition_id                TEXT NOT NULL,
  passage_id                TEXT NULL,
  pdf_page_no               INTEGER NULL,
  active_mode               TEXT NOT NULL CHECK (active_mode IN ('unicode','pdf')),
  scroll_ratio              DOUBLE PRECISION NOT NULL CHECK (scroll_ratio >= 0.0 AND scroll_ratio <= 1.0),
  device_id                 UUID NOT NULL REFERENCES devices(id),
  clamped_client_updated_at TIMESTAMPTZ NOT NULL,
  server_received_at        TIMESTAMPTZ NOT NULL,
  revision                  BIGINT NOT NULL,
  PRIMARY KEY (user_id, book_id, edition_id)
);
CREATE INDEX idx_pg_rp_recent ON reading_progress(user_id, clamped_client_updated_at DESC);

CREATE TABLE research_workspaces (
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id             UUID NOT NULL,
  title          TEXT NOT NULL,
  description    TEXT NULL,
  conflict_of_id UUID NULL,
  revision       BIGINT NOT NULL,
  updated_at     TIMESTAMPTZ NOT NULL,
  deleted_at     TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);

CREATE TABLE workspace_items (
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id               UUID NOT NULL,
  workspace_id     UUID NOT NULL,
  item_type        TEXT NOT NULL CHECK (item_type IN ('passage','bookmark','note','highlight','page_range')),
  book_id          TEXT NOT NULL,
  edition_id       TEXT NOT NULL,
  passage_id       TEXT NULL,
  end_passage_id   TEXT NULL,
  start_page       INTEGER NULL,
  end_page         INTEGER NULL,
  include_pdf_scan BOOLEAN NOT NULL DEFAULT FALSE,
  ref_entity_id    UUID NULL,
  sort_order       INTEGER NOT NULL,
  annotation       TEXT NULL,
  revision         BIGINT NOT NULL,
  updated_at       TIMESTAMPTZ NOT NULL,
  deleted_at       TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id),
  FOREIGN KEY (user_id, workspace_id) REFERENCES research_workspaces(user_id, id) ON DELETE CASCADE
);
CREATE INDEX idx_pg_wi_ws ON workspace_items(user_id, workspace_id, sort_order) WHERE deleted_at IS NULL;

CREATE TABLE search_scopes (
  user_id          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id               UUID NOT NULL,
  name             TEXT NOT NULL,
  scope_type       TEXT NOT NULL CHECK (scope_type IN ('static_books','dynamic_rule')),
  book_ids_json    JSONB NULL,
  rule_json        JSONB NULL,
  saved_query_json JSONB NULL,
  sort_order       INTEGER NOT NULL DEFAULT 0,
  revision         BIGINT NOT NULL,
  updated_at       TIMESTAMPTZ NOT NULL,
  deleted_at       TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX idx_pg_ss_snap ON search_scopes(user_id, revision);

CREATE TABLE reading_sessions (
  user_id        UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id             UUID NOT NULL,
  name           TEXT NOT NULL,
  tabs_json      JSONB NOT NULL,
  active_tab_idx INTEGER NOT NULL DEFAULT 0,
  is_autosave    BOOLEAN NOT NULL DEFAULT FALSE,
  revision       BIGINT NOT NULL,
  updated_at     TIMESTAMPTZ NOT NULL,
  deleted_at     TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX idx_pg_rs_snap ON reading_sessions(user_id, revision);

CREATE TABLE ignored_books (
  user_id    UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  book_id    TEXT NOT NULL,
  revision   BIGINT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL,
  deleted_at TIMESTAMPTZ NULL,
  PRIMARY KEY (user_id, book_id)
);
CREATE INDEX idx_pg_ib_snap ON ignored_books(user_id, revision);

-- Tombstone ledger for permanently deleted accounts (prevents replay / re-registration collisions).
CREATE TABLE IF NOT EXISTS deleted_user_ids (
  user_id    UUID PRIMARY KEY,
  deleted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  reason     TEXT NOT NULL DEFAULT 'user_requested'
);
