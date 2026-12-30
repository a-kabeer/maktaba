-- Maktabatul Kabeer: catalog/catalog.db (opened mode=ro&immutable=1)
-- Rev 1.3: Zero SQLite FTS5 tables; search & dictionary indexing via Rust Tantivy exclusively.
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS categories (
  category_id TEXT PRIMARY KEY,
  parent_id   TEXT NULL REFERENCES categories(category_id),
  name_ar     TEXT NULL,
  name_ur     TEXT NULL,
  name_en     TEXT NULL,
  sort_order  INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_cat_parent_sort ON categories(parent_id, sort_order);

CREATE TABLE IF NOT EXISTS authors (
  author_id       TEXT PRIMARY KEY,
  name_ar         TEXT NULL,
  name_ur         TEXT NULL,
  name_en         TEXT NULL,
  death_hijri     INTEGER NULL,
  death_ce        INTEGER NULL,
  century_hijri   INTEGER NULL,
  is_contemporary INTEGER NOT NULL DEFAULT 0,
  biography_json  TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_authors_century ON authors(century_hijri, death_hijri);

CREATE TABLE IF NOT EXISTS publishers (
  publisher_id TEXT PRIMARY KEY,
  name_ar      TEXT NULL,
  name_ur      TEXT NULL,
  name_en      TEXT NULL,
  intro_text   TEXT NULL
);

CREATE TABLE IF NOT EXISTS books (
  book_id               TEXT NOT NULL,
  edition_id            TEXT NOT NULL,
  version               INTEGER NOT NULL,
  category_id           TEXT NOT NULL REFERENCES categories(category_id),
  publisher_id          TEXT NULL REFERENCES publishers(publisher_id),
  title_ar              TEXT NULL,
  title_ur              TEXT NULL,
  title_en              TEXT NULL,
  language              TEXT NOT NULL,
  rtl_script            TEXT NOT NULL,
  book_format           TEXT NOT NULL CHECK (book_format IN ('unicode','pdf_only','hybrid_pdf_unicode','pdf_with_toc_index')),
  has_companion_pdf     INTEGER NOT NULL DEFAULT 0,
  -- Legacy binary AMD-02 compatibility projection (1 iff effective_print_parity_status = 'VERIFIED')
  is_print_verified     INTEGER NOT NULL DEFAULT 0 CHECK (is_print_verified IN (0, 1)),
  -- MKB-83: 3-level text provenance & 4-state print parity (fail-closed defaults for additive compatibility)
  text_provenance_level TEXT NOT NULL DEFAULT 'LEVEL_2_DIGITIZED_UNICODE' CHECK (
    text_provenance_level IN (
      'LEVEL_1_PRINT_VERIFIED_PROOFREAD',
      'LEVEL_2_DIGITIZED_UNICODE',
      'LEVEL_3_MACHINE_OCR'
    )
  ),
  print_parity_status   TEXT NOT NULL DEFAULT 'NOT_VERIFIED' CHECK (
    print_parity_status IN ('VERIFIED', 'PARTIAL', 'NOT_VERIFIED', 'MISMATCH')
  ),
  print_parity_evidence_ref    TEXT NULL,
  print_parity_coverage        TEXT NOT NULL DEFAULT 'NONE' CHECK (length(trim(print_parity_coverage)) > 0),
  print_parity_verified_at_utc TEXT NULL CHECK (
    print_parity_verified_at_utc IS NULL
    OR print_parity_verified_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  ),
  is_dictionary         INTEGER NOT NULL DEFAULT 0,
  dict_source_lang      TEXT NULL,
  dict_target_lang      TEXT NULL,
  edition_label         TEXT NULL,
  pub_year_hijri        INTEGER NULL,
  pub_year_ce           INTEGER NULL,
  volume_count          INTEGER NOT NULL DEFAULT 1,
  page_count            INTEGER NULL,
  sort_key              INTEGER NOT NULL DEFAULT 0,
  thumb_hash            TEXT NULL,
  db_compressed_bytes   INTEGER NULL,
  db_uncompressed_bytes INTEGER NULL,
  db_zst_sha256         TEXT NULL,
  db_sha256             TEXT NULL,
  pdf_bytes             INTEGER NULL,
  pdf_sha256            TEXT NULL,
  source_library        TEXT NOT NULL,
  source_hash           TEXT NULL,
  -- Legacy flat catalog projection derived from fail-closed rights_manifest + schemas/sqlite/queries/distribution_gate.sql (MKB-84)
  rights_status         TEXT NOT NULL CHECK (rights_status IN ('public_domain','authorized_partner','open_license','restricted_hidden')),
  -- MKB-84: Optional link to abstract intellectual work (separating works from editions)
  work_id               TEXT NULL REFERENCES works(work_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  underlying_text_status TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK (
    underlying_text_status IN ('PUBLIC_DOMAIN_CLASSICAL', 'COPYRIGHTED_MODERN', 'UNKNOWN')
  ),
  is_hidden             INTEGER NOT NULL DEFAULT 0 CHECK (is_hidden IN (0, 1)),
  PRIMARY KEY (book_id, edition_id),
  CHECK (
    is_print_verified = 0
    OR (
      is_print_verified = 1
      AND edition_label IS NOT NULL
      AND publisher_id IS NOT NULL
      AND source_hash IS NOT NULL
      AND length(trim(source_hash)) > 0
    )
  ),
  -- MKB-83: LEVEL_1 requires VERIFIED full-edition parity; non-NOT_VERIFIED states require evidence_ref + UTC timestamp
  CHECK (
    text_provenance_level != 'LEVEL_1_PRINT_VERIFIED_PROOFREAD'
    OR print_parity_status = 'VERIFIED'
  ),
  CHECK (
    print_parity_status = 'NOT_VERIFIED'
    OR (
      print_parity_evidence_ref IS NOT NULL
      AND length(trim(print_parity_evidence_ref)) > 0
      AND print_parity_verified_at_utc IS NOT NULL
    )
  ),
  CHECK (
    (print_parity_status = 'NOT_VERIFIED' AND print_parity_coverage = 'NONE')
    OR (print_parity_status = 'VERIFIED' AND (print_parity_coverage = 'FULL_EDITION' OR print_parity_coverage LIKE 'FULL_EDITION:%'))
    OR (print_parity_status = 'PARTIAL' AND print_parity_coverage LIKE 'PARTIAL:%' AND length(trim(substr(print_parity_coverage, 9))) > 0)
    OR (print_parity_status = 'MISMATCH' AND print_parity_coverage LIKE 'MISMATCH:%' AND length(trim(substr(print_parity_coverage, 10))) > 0)
  )
);
CREATE INDEX IF NOT EXISTS idx_books_cat_sort ON books(category_id, sort_key);
CREATE INDEX IF NOT EXISTS idx_books_lang_fmt ON books(language, book_format);
CREATE INDEX IF NOT EXISTS idx_books_print ON books(is_print_verified);
CREATE INDEX IF NOT EXISTS idx_books_parity_prov ON books(text_provenance_level, print_parity_status);

-- MKB-83: Granular volume/page-range print-parity spans reconciled against books.print_parity_status
-- and live PARITY_AUDIT_LOG evidence verification state (v1.0.4 Deliverable 1 migration 0002).
CREATE TABLE IF NOT EXISTS edition_parity_spans (
  span_id         TEXT PRIMARY KEY CHECK (length(trim(span_id)) > 0),
  book_id         TEXT NOT NULL,
  edition_id      TEXT NOT NULL,
  volume_number   INTEGER NOT NULL CHECK (volume_number >= 1),
  page_start      INTEGER NOT NULL CHECK (page_start >= 1),
  page_end        INTEGER NOT NULL CHECK (page_end >= page_start),
  span_status     TEXT NOT NULL CHECK (span_status IN ('VERIFIED', 'NOT_VERIFIED', 'MISMATCH')),
  offset_note     TEXT NULL,
  evidence_ref    TEXT NULL,
  verified_at_utc TEXT NULL CHECK (
    verified_at_utc IS NULL
    OR verified_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  ),
  FOREIGN KEY (book_id, edition_id) REFERENCES books(book_id, edition_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  CHECK (
    span_status = 'NOT_VERIFIED'
    OR (
      evidence_ref IS NOT NULL
      AND length(trim(evidence_ref)) > 0
      AND verified_at_utc IS NOT NULL
    )
  ),
  CHECK (
    span_status != 'MISMATCH'
    OR length(trim(coalesce(offset_note, ''))) > 0
  )
);
CREATE INDEX IF NOT EXISTS idx_parity_spans_edition_vol
  ON edition_parity_spans(book_id, edition_id, volume_number, page_start);

CREATE TRIGGER IF NOT EXISTS trg_parity_spans_reconcile_ins
BEFORE INSERT ON edition_parity_spans
BEGIN
  SELECT RAISE(ABORT, 'Span volume_number exceeds books.volume_count')
  WHERE NEW.volume_number > (
    SELECT volume_count FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  );
  SELECT RAISE(ABORT, 'Cannot attach parity spans to a NOT_VERIFIED edition')
  WHERE (
    SELECT print_parity_status FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  ) = 'NOT_VERIFIED';
  SELECT RAISE(ABORT, 'A VERIFIED full-edition cannot contain MISMATCH or NOT_VERIFIED spans')
  WHERE (
    SELECT print_parity_status FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  ) = 'VERIFIED' AND NEW.span_status != 'VERIFIED';
  SELECT RAISE(ABORT, 'A PARTIAL edition cannot contain MISMATCH spans; transition edition print_parity_status to MISMATCH')
  WHERE (
    SELECT print_parity_status FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  ) = 'PARTIAL' AND NEW.span_status = 'MISMATCH';
  SELECT RAISE(ABORT, 'Overlapping page span detected for same (book_id, edition_id, volume_number)')
  WHERE EXISTS (
    SELECT 1 FROM edition_parity_spans s
    WHERE s.book_id = NEW.book_id
      AND s.edition_id = NEW.edition_id
      AND s.volume_number = NEW.volume_number
      AND NOT (NEW.page_end < s.page_start OR NEW.page_start > s.page_end)
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_parity_spans_reconcile_upd
BEFORE UPDATE ON edition_parity_spans
BEGIN
  SELECT RAISE(ABORT, 'Span volume_number exceeds books.volume_count')
  WHERE NEW.volume_number > (
    SELECT volume_count FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  );
  SELECT RAISE(ABORT, 'Cannot attach parity spans to a NOT_VERIFIED edition')
  WHERE (
    SELECT print_parity_status FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  ) = 'NOT_VERIFIED';
  SELECT RAISE(ABORT, 'A VERIFIED full-edition cannot contain MISMATCH or NOT_VERIFIED spans')
  WHERE (
    SELECT print_parity_status FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  ) = 'VERIFIED' AND NEW.span_status != 'VERIFIED';
  SELECT RAISE(ABORT, 'A PARTIAL edition cannot contain MISMATCH spans; transition edition print_parity_status to MISMATCH')
  WHERE (
    SELECT print_parity_status FROM books WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
  ) = 'PARTIAL' AND NEW.span_status = 'MISMATCH';
  SELECT RAISE(ABORT, 'Overlapping page span detected for same (book_id, edition_id, volume_number)')
  WHERE EXISTS (
    SELECT 1 FROM edition_parity_spans s
    WHERE s.span_id != OLD.span_id
      AND s.book_id = NEW.book_id
      AND s.edition_id = NEW.edition_id
      AND s.volume_number = NEW.volume_number
      AND NOT (NEW.page_end < s.page_start OR NEW.page_start > s.page_end)
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_books_reconcile_existing_spans
BEFORE UPDATE OF print_parity_status ON books
BEGIN
  SELECT RAISE(ABORT, 'Cannot set edition to NOT_VERIFIED while parity spans exist')
  WHERE NEW.print_parity_status = 'NOT_VERIFIED'
    AND EXISTS (
      SELECT 1 FROM edition_parity_spans WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id
    );
  SELECT RAISE(ABORT, 'Cannot set edition to VERIFIED while non-VERIFIED parity spans exist')
  WHERE NEW.print_parity_status = 'VERIFIED'
    AND EXISTS (
      SELECT 1 FROM edition_parity_spans WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id AND span_status != 'VERIFIED'
    );
  SELECT RAISE(ABORT, 'Cannot set edition to PARTIAL while MISMATCH parity spans exist')
  WHERE NEW.print_parity_status = 'PARTIAL'
    AND EXISTS (
      SELECT 1 FROM edition_parity_spans WHERE book_id = NEW.book_id AND edition_id = NEW.edition_id AND span_status = 'MISMATCH'
    );
END;
CREATE INDEX IF NOT EXISTS idx_books_dict ON books(is_dictionary);

CREATE TABLE IF NOT EXISTS book_authors (
  book_id    TEXT NOT NULL,
  edition_id TEXT NOT NULL,
  author_id  TEXT NOT NULL REFERENCES authors(author_id),
  role       TEXT NOT NULL CHECK (role IN ('author','editor_muhaqqiq','translator','commentator')),
  sort_order INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (book_id, edition_id, author_id, role),
  FOREIGN KEY (book_id, edition_id) REFERENCES books(book_id, edition_id)
);
CREATE INDEX IF NOT EXISTS idx_ba_author ON book_authors(author_id, book_id, edition_id);

-- OPTIONAL (v1.1+ future): All 4 core SIL OFL 1.1 fonts (Mehr Nastaliq Web, Amiri,
-- Noto Sans Arabic, Inter) are direct-bundled in v1.0. This table is reserved only for
-- optional future add-on font packs in v1.1+.
CREATE TABLE IF NOT EXISTS font_packs (
  pack_id          TEXT PRIMARY KEY,
  version          INTEGER NOT NULL,
  display_name     TEXT NOT NULL,
  script_tag       TEXT NOT NULL,
  compressed_bytes INTEGER NOT NULL,
  sha256_zst       TEXT NOT NULL
);

-- ============================================================================
-- MKB-84: Jurisdictional/Edition Rights Governance, Immutable Evidence Registry,
--         Dedicated Content-Artifact Registry & Fail-Closed Distribution Gate
--         (Aligned with Engineering Deliverable 1 v1.0.4)
-- Security Boundary Qualification:
--   SQLite CHECK constraints and triggers enforce database-level application
--   integrity only (not cryptographic tamper-proofing against privileged host
--   access). Authoritative legal evidence documents and immutable compliance
--   audit exports MUST be stored outside SQLite (WORM / immutable object
--   storage + externally signed audit log exports).
-- Migration Contract & PRAGMA user_version Consistency Invariant:
--   Forward-only additive migrations MUST run inside an explicit atomic
--   BEGIN IMMEDIATE transaction (with PRAGMA foreign_keys = ON set prior to
--   BEGIN IMMEDIATE), inserting the migration row into schema_migrations and
--   setting PRAGMA user_version = <version> in the SAME transaction before
--   COMMIT (never via executescript()).
--   Post-migration consistency invariant (verified before/after every run):
--     PRAGMA user_version == COALESCE((SELECT MAX(version) FROM schema_migrations), 0)
--   Canonical distribution-gate query: schemas/sqlite/queries/distribution_gate.sql
-- ============================================================================

CREATE TABLE IF NOT EXISTS schema_migrations (
  version          INTEGER PRIMARY KEY CHECK (version >= 1),
  name             TEXT    NOT NULL UNIQUE CHECK (length(trim(name)) > 0),
  checksum_sha256  TEXT    NOT NULL CHECK (length(checksum_sha256) = 64 AND checksum_sha256 NOT GLOB '*[^0-9a-f]*'),
  applied_at_utc   TEXT    NOT NULL CHECK (applied_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z')
);

CREATE TRIGGER IF NOT EXISTS trg_schema_migrations_no_delete
BEFORE DELETE ON schema_migrations
BEGIN
  SELECT RAISE(ABORT, 'schema_migrations is append-only; DELETE is forbidden');
END;

CREATE TRIGGER IF NOT EXISTS trg_schema_migrations_no_update
BEFORE UPDATE ON schema_migrations
BEGIN
  SELECT RAISE(ABORT, 'schema_migrations is append-only; UPDATE is forbidden');
END;

CREATE TABLE IF NOT EXISTS works (
  work_id                TEXT    PRIMARY KEY CHECK (length(trim(work_id)) > 0 AND work_id = lower(work_id) AND work_id NOT GLOB '*[^a-z0-9_-]*'),
  canonical_title_ar     TEXT    NULL,
  canonical_title_ur     TEXT    NULL,
  canonical_title_en     TEXT    NULL,
  primary_language       TEXT    NOT NULL CHECK (primary_language IN ('ur', 'ar', 'fa', 'en', 'multi')),
  primary_author_name    TEXT    NOT NULL CHECK (length(trim(primary_author_name)) > 0),
  author_death_hijri     INTEGER NULL CHECK (author_death_hijri IS NULL OR (author_death_hijri >= 1 AND author_death_hijri <= 1600)),
  underlying_text_status TEXT    NOT NULL CHECK (underlying_text_status IN ('PUBLIC_DOMAIN_CLASSICAL', 'COPYRIGHTED_MODERN', 'UNKNOWN')),
  created_at_utc         TEXT    NOT NULL CHECK (created_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  updated_at_utc         TEXT    NOT NULL CHECK (updated_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  CHECK (
    length(trim(coalesce(canonical_title_ar, ''))) > 0
    OR length(trim(coalesce(canonical_title_ur, ''))) > 0
    OR length(trim(coalesce(canonical_title_en, ''))) > 0
  ),
  CHECK (updated_at_utc >= created_at_utc)
);

-- Strict Territory Registry: prevents invalid/unregistered codes from falling back to GLOBAL
CREATE TABLE IF NOT EXISTS jurisdictions (
  territory_code   TEXT    PRIMARY KEY CHECK (
    territory_code = 'GLOBAL'
    OR (length(territory_code) = 2 AND territory_code = upper(territory_code) AND territory_code NOT GLOB '*[^A-Z]*')
  ),
  territory_name   TEXT    NOT NULL CHECK (length(trim(territory_name)) > 0),
  is_active        INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1))
);

INSERT OR IGNORE INTO jurisdictions (territory_code, territory_name, is_active) VALUES
  ('GLOBAL', 'Global Fallback Policy (Never Valid as User Territory Input)', 1),
  ('AE', 'United Arab Emirates', 1),
  ('AF', 'Afghanistan', 1),
  ('AU', 'Australia', 1),
  ('BD', 'Bangladesh', 1),
  ('BH', 'Bahrain', 1),
  ('CA', 'Canada', 1),
  ('DE', 'Germany', 1),
  ('EG', 'Egypt', 1),
  ('FR', 'France', 1),
  ('GB', 'United Kingdom', 1),
  ('ID', 'Indonesia', 1),
  ('IN', 'India', 1),
  ('IQ', 'Iraq', 1),
  ('IR', 'Iran', 1),
  ('JO', 'Jordan', 1),
  ('KW', 'Kuwait', 1),
  ('LB', 'Lebanon', 1),
  ('MA', 'Morocco', 1),
  ('MY', 'Malaysia', 1),
  ('NL', 'Netherlands', 1),
  ('NO', 'Norway', 1),
  ('NZ', 'New Zealand', 1),
  ('OM', 'Oman', 1),
  ('PK', 'Pakistan', 1),
  ('QA', 'Qatar', 1),
  ('SA', 'Saudi Arabia', 1),
  ('SE', 'Sweden', 1),
  ('SG', 'Singapore', 1),
  ('SY', 'Syria', 1),
  ('TR', 'Turkey', 1),
  ('US', 'United States', 1),
  ('YE', 'Yemen', 1),
  ('ZA', 'South Africa', 1);

CREATE TRIGGER IF NOT EXISTS trg_jurisdictions_no_delete
BEFORE DELETE ON jurisdictions
BEGIN
  SELECT RAISE(ABORT, 'jurisdictions registry rows cannot be physically deleted; set is_active = 0 instead');
END;

-- Immutable Evidence Artifact Registry (v1.0.4: Single Combined BEFORE UPDATE Trigger + Terminal REVOKED)
CREATE TABLE IF NOT EXISTS evidence_artifacts (
  evidence_ref         TEXT    PRIMARY KEY CHECK (length(trim(evidence_ref)) > 0),
  artifact_type        TEXT    NOT NULL CHECK (
    artifact_type IN ('PARITY_AUDIT_LOG', 'LEGAL_MEMO', 'PUBLISHER_GRANT', 'LICENSE_SNAPSHOT', 'TAKEDOWN_NOTICE')
  ),
  artifact_uri         TEXT    NOT NULL CHECK (length(trim(artifact_uri)) > 0),
  artifact_sha256      TEXT    NOT NULL CHECK (length(artifact_sha256) = 64 AND artifact_sha256 NOT GLOB '*[^0-9a-f]*'),
  verification_state   TEXT    NOT NULL CHECK (verification_state IN ('VERIFIED', 'PENDING', 'REVOKED')),
  recorded_by          TEXT    NOT NULL CHECK (length(trim(recorded_by)) > 0),
  recorded_at_utc      TEXT    NOT NULL CHECK (recorded_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  state_changed_by     TEXT    NULL CHECK (state_changed_by IS NULL OR length(trim(state_changed_by)) > 0),
  state_change_reason  TEXT    NULL CHECK (state_change_reason IS NULL OR length(trim(state_change_reason)) > 0),
  state_changed_at_utc TEXT    NULL CHECK (
    state_changed_at_utc IS NULL
    OR state_changed_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  )
);

CREATE TRIGGER IF NOT EXISTS trg_evidence_artifacts_no_delete
BEFORE DELETE ON evidence_artifacts
BEGIN
  SELECT RAISE(ABORT, 'evidence_artifacts is immutable against physical DELETE; transition verification_state to REVOKED');
END;

-- Single combined BEFORE UPDATE trigger guarantees deterministic validation order in SQLite:
-- (1) immutable metadata, (2) terminal REVOKED guard, (3) permitted FSM transitions only.
CREATE TRIGGER IF NOT EXISTS trg_evidence_artifacts_validate_update
BEFORE UPDATE ON evidence_artifacts
BEGIN
  SELECT RAISE(ABORT, 'Evidence artifact metadata (evidence_ref, artifact_type, artifact_uri, artifact_sha256, recorded_by, recorded_at_utc) is immutable; register a new evidence_ref instead')
  WHERE NEW.evidence_ref IS NOT OLD.evidence_ref
     OR NEW.artifact_type IS NOT OLD.artifact_type
     OR NEW.artifact_uri IS NOT OLD.artifact_uri
     OR NEW.artifact_sha256 IS NOT OLD.artifact_sha256
     OR NEW.recorded_by IS NOT OLD.recorded_by
     OR NEW.recorded_at_utc IS NOT OLD.recorded_at_utc;

  SELECT RAISE(ABORT, 'REVOKED evidence is terminal; register a new evidence_ref for re-verification')
  WHERE OLD.verification_state = 'REVOKED';

  SELECT RAISE(ABORT, 'Invalid evidence state transition; allowed transitions are PENDING->VERIFIED, PENDING->REVOKED, VERIFIED->REVOKED')
  WHERE NOT (
    (OLD.verification_state = 'PENDING' AND NEW.verification_state IN ('VERIFIED', 'REVOKED'))
    OR (OLD.verification_state = 'VERIFIED' AND NEW.verification_state = 'REVOKED')
  );
END;

CREATE TABLE IF NOT EXISTS evidence_audit_log (
  audit_id                INTEGER PRIMARY KEY AUTOINCREMENT,
  evidence_ref            TEXT    NOT NULL,
  artifact_type           TEXT    NOT NULL,
  artifact_sha256         TEXT    NOT NULL,
  event_type              TEXT    NOT NULL CHECK (event_type IN ('INSERT', 'UPDATE')),
  old_verification_state  TEXT    NULL,
  new_verification_state  TEXT    NOT NULL,
  actor                   TEXT    NOT NULL,
  change_reason           TEXT    NOT NULL,
  logged_at_utc           TEXT    NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_evidence_artifacts_after_insert
AFTER INSERT ON evidence_artifacts
BEGIN
  INSERT INTO evidence_audit_log (
    evidence_ref, artifact_type, artifact_sha256, event_type,
    old_verification_state, new_verification_state, actor, change_reason, logged_at_utc
  ) VALUES (
    NEW.evidence_ref, NEW.artifact_type, NEW.artifact_sha256, 'INSERT',
    NULL, NEW.verification_state, NEW.recorded_by,
    coalesce(NEW.state_change_reason, 'initial_registration'), NEW.recorded_at_utc
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_evidence_artifacts_after_update
AFTER UPDATE ON evidence_artifacts
BEGIN
  INSERT INTO evidence_audit_log (
    evidence_ref, artifact_type, artifact_sha256, event_type,
    old_verification_state, new_verification_state, actor, change_reason, logged_at_utc
  ) VALUES (
    NEW.evidence_ref, NEW.artifact_type, NEW.artifact_sha256, 'UPDATE',
    OLD.verification_state, NEW.verification_state,
    coalesce(NEW.state_changed_by, NEW.recorded_by),
    coalesce(NEW.state_change_reason, 'state_transition_' || OLD.verification_state || '_to_' || NEW.verification_state),
    coalesce(NEW.state_changed_at_utc, strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_evidence_audit_log_no_delete
BEFORE DELETE ON evidence_audit_log
BEGIN
  SELECT RAISE(ABORT, 'evidence_audit_log is append-only; DELETE is forbidden');
END;

CREATE TRIGGER IF NOT EXISTS trg_evidence_audit_log_no_update
BEFORE UPDATE ON evidence_audit_log
BEGIN
  SELECT RAISE(ABORT, 'evidence_audit_log is append-only; UPDATE is forbidden');
END;

-- Dedicated Content-Artifact Verification Registry (separates is_artifact_ready from is_rights_eligible)
CREATE TABLE IF NOT EXISTS content_artifacts (
  artifact_id         TEXT    PRIMARY KEY CHECK (length(trim(artifact_id)) > 0),
  book_id             TEXT    NOT NULL,
  edition_id          TEXT    NOT NULL,
  book_revision       INTEGER NOT NULL CHECK (book_revision >= 1),
  storage_ref         TEXT    NOT NULL CHECK (length(trim(storage_ref)) > 0),
  artifact_sha256     TEXT    NOT NULL CHECK (length(artifact_sha256) = 64 AND artifact_sha256 NOT GLOB '*[^0-9a-f]*'),
  byte_size           INTEGER NOT NULL CHECK (byte_size > 0),
  verification_state  TEXT    NOT NULL CHECK (verification_state IN ('VERIFIED', 'PENDING', 'FAILED', 'REVOKED')),
  verified_by         TEXT    NULL,
  verified_at_utc     TEXT    NULL CHECK (
    verified_at_utc IS NULL
    OR verified_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  ),
  created_at_utc      TEXT    NOT NULL CHECK (created_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  updated_at_utc      TEXT    NOT NULL CHECK (updated_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  FOREIGN KEY (book_id, edition_id) REFERENCES books(book_id, edition_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  UNIQUE (book_id, edition_id, book_revision),
  CHECK (
    verification_state != 'VERIFIED'
    OR (length(trim(coalesce(verified_by, ''))) > 0 AND verified_at_utc IS NOT NULL)
  ),
  CHECK (updated_at_utc >= created_at_utc)
);

CREATE TRIGGER IF NOT EXISTS trg_content_artifacts_no_delete
BEFORE DELETE ON content_artifacts
BEGIN
  SELECT RAISE(ABORT, 'content_artifacts rows cannot be physically deleted; transition verification_state to REVOKED');
END;

CREATE TRIGGER IF NOT EXISTS trg_content_artifacts_immutable_identity_and_digest
BEFORE UPDATE OF artifact_id, book_id, edition_id, book_revision, storage_ref, artifact_sha256, byte_size
ON content_artifacts
WHEN NEW.artifact_id IS NOT OLD.artifact_id
  OR NEW.book_id IS NOT OLD.book_id
  OR NEW.edition_id IS NOT OLD.edition_id
  OR NEW.book_revision IS NOT OLD.book_revision
  OR NEW.storage_ref IS NOT OLD.storage_ref
  OR NEW.artifact_sha256 IS NOT OLD.artifact_sha256
  OR NEW.byte_size IS NOT OLD.byte_size
BEGIN
  SELECT RAISE(ABORT, 'Content artifact identity, storage_ref, digest, and byte_size are immutable; publish a new book_revision instead');
END;

-- Versioned Jurisdictional Rights Manifest (NO DELETE, immutable identity, policy_version + 1)
CREATE TABLE IF NOT EXISTS rights_manifest (
  rights_id                          TEXT    PRIMARY KEY CHECK (length(trim(rights_id)) > 0),
  book_id                            TEXT    NOT NULL,
  edition_id                         TEXT    NOT NULL,
  territory_code                     TEXT    NOT NULL REFERENCES jurisdictions(territory_code) ON DELETE RESTRICT ON UPDATE RESTRICT,
  policy_version                     INTEGER NOT NULL DEFAULT 1 CHECK (policy_version >= 1),
  jurisdiction_evaluation_note       TEXT    NOT NULL CHECK (length(trim(jurisdiction_evaluation_note)) > 0),
  distribution_clearance             TEXT    NOT NULL CHECK (distribution_clearance IN ('CLEARED', 'RESTRICTED', 'UNKNOWN', 'EXPIRED', 'REVOKED')),
  rights_tier                        TEXT    NOT NULL CHECK (
    rights_tier IN (
      'TIER_1_PUBLIC_DOMAIN_VERIFIED_EDITION',
      'TIER_2_OPEN_LICENSED',
      'TIER_3_PUBLISHER_PERMITTED',
      'RESTRICTED_EXCLUDED',
      'UNVERIFIED_HOLD'
    )
  ),
  rights_holder                      TEXT    NOT NULL CHECK (length(trim(rights_holder)) > 0),
  license_basis                      TEXT    NOT NULL CHECK (
    license_basis IN (
      'PUBLIC_DOMAIN_EDITION', 'CC_BY_4_0', 'CC_BY_SA_4_0', 'CC0_1_0',
      'WRITTEN_PUBLISHER_GRANT', 'OPEN_SCHOLARLY_LICENSE', 'ALL_RIGHTS_RESERVED', 'UNKNOWN'
    )
  ),
  permitted_uses_json                TEXT    NOT NULL CHECK (json_valid(permitted_uses_json) = 1 AND json_type(permitted_uses_json) = 'array'),
  attribution_required               INTEGER NOT NULL DEFAULT 1 CHECK (attribution_required IN (0, 1)),
  attribution_text                   TEXT    NULL,
  restrictions_json                  TEXT    NOT NULL DEFAULT '[]' CHECK (json_valid(restrictions_json) = 1 AND json_type(restrictions_json) = 'array'),
  effective_from_utc                 TEXT    NOT NULL CHECK (effective_from_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  expires_at_utc                     TEXT    NULL CHECK (expires_at_utc IS NULL OR expires_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  review_due_utc                     TEXT    NOT NULL CHECK (review_due_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  overdue_review_policy              TEXT    NOT NULL DEFAULT 'BLOCK_DISTRIBUTION' CHECK (overdue_review_policy IN ('BLOCK_DISTRIBUTION', 'WARN_ONLY')),
  supporting_evidence_ref            TEXT    NULL REFERENCES evidence_artifacts(evidence_ref) ON DELETE RESTRICT ON UPDATE RESTRICT,
  critical_edition_apparatus_cleared INTEGER NOT NULL DEFAULT 0 CHECK (critical_edition_apparatus_cleared IN (0, 1)),
  changed_by                         TEXT    NOT NULL CHECK (length(trim(changed_by)) > 0),
  change_reason                      TEXT    NOT NULL CHECK (length(trim(change_reason)) > 0),
  reviewed_by                        TEXT    NULL,
  reviewed_at_utc                    TEXT    NULL CHECK (reviewed_at_utc IS NULL OR reviewed_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  created_at_utc                     TEXT    NOT NULL CHECK (created_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  updated_at_utc                     TEXT    NOT NULL CHECK (updated_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'),
  FOREIGN KEY (book_id, edition_id) REFERENCES books(book_id, edition_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
  UNIQUE (book_id, edition_id, territory_code),
  CHECK (attribution_required = 0 OR length(trim(coalesce(attribution_text, ''))) > 0),
  CHECK (expires_at_utc IS NULL OR expires_at_utc > effective_from_utc),
  CHECK (review_due_utc >= effective_from_utc),
  CHECK (updated_at_utc >= created_at_utc),
  CHECK (
    distribution_clearance != 'CLEARED'
    OR (
      rights_tier IN ('TIER_1_PUBLIC_DOMAIN_VERIFIED_EDITION', 'TIER_2_OPEN_LICENSED', 'TIER_3_PUBLISHER_PERMITTED')
      AND license_basis NOT IN ('ALL_RIGHTS_RESERVED', 'UNKNOWN')
      AND supporting_evidence_ref IS NOT NULL
      AND critical_edition_apparatus_cleared = 1
      AND json_array_length(permitted_uses_json) > 0
      AND length(trim(coalesce(reviewed_by, ''))) > 0
      AND reviewed_at_utc IS NOT NULL
    )
  ),
  CHECK (rights_tier NOT IN ('RESTRICTED_EXCLUDED', 'UNVERIFIED_HOLD') OR distribution_clearance != 'CLEARED')
);

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_no_delete
BEFORE DELETE ON rights_manifest
BEGIN
  SELECT RAISE(ABORT, 'Physical DELETE on rights_manifest is forbidden; update distribution_clearance to REVOKED/RESTRICTED/EXPIRED with incremented policy_version');
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_identity_immutable
BEFORE UPDATE OF rights_id, book_id, edition_id, territory_code
ON rights_manifest
WHEN NEW.rights_id IS NOT OLD.rights_id
  OR NEW.book_id IS NOT OLD.book_id
  OR NEW.edition_id IS NOT OLD.edition_id
  OR NEW.territory_code IS NOT OLD.territory_code
BEGIN
  SELECT RAISE(ABORT, 'Rights policy identity is immutable');
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_before_update_version
BEFORE UPDATE ON rights_manifest
WHEN NEW.policy_version != OLD.policy_version + 1
BEGIN
  SELECT RAISE(ABORT, 'policy_version must increment by exactly 1 on every rights_manifest UPDATE');
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_validate_evidence_ins
BEFORE INSERT ON rights_manifest
WHEN NEW.distribution_clearance = 'CLEARED'
BEGIN
  SELECT RAISE(ABORT, 'CLEARED rights_manifest row must reference a VERIFIED rights evidence artifact')
  WHERE NOT EXISTS (
    SELECT 1 FROM evidence_artifacts ea
    WHERE ea.evidence_ref = NEW.supporting_evidence_ref
      AND ea.artifact_type IN ('LEGAL_MEMO', 'PUBLISHER_GRANT', 'LICENSE_SNAPSHOT')
      AND ea.verification_state = 'VERIFIED'
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_validate_evidence_upd
BEFORE UPDATE ON rights_manifest
WHEN NEW.distribution_clearance = 'CLEARED'
BEGIN
  SELECT RAISE(ABORT, 'CLEARED rights_manifest row must reference a VERIFIED rights evidence artifact')
  WHERE NOT EXISTS (
    SELECT 1 FROM evidence_artifacts ea
    WHERE ea.evidence_ref = NEW.supporting_evidence_ref
      AND ea.artifact_type IN ('LEGAL_MEMO', 'PUBLISHER_GRANT', 'LICENSE_SNAPSHOT')
      AND ea.verification_state = 'VERIFIED'
  );
END;

-- Append-Only Rights Audit Log (full old/new JSON snapshots)
CREATE TABLE IF NOT EXISTS rights_audit_log (
  audit_id                  INTEGER PRIMARY KEY AUTOINCREMENT,
  rights_id                 TEXT    NOT NULL,
  book_id                   TEXT    NOT NULL,
  edition_id                TEXT    NOT NULL,
  territory_code            TEXT    NOT NULL,
  event_type                TEXT    NOT NULL CHECK (event_type IN ('INSERT', 'UPDATE')),
  old_policy_version        INTEGER NULL,
  new_policy_version        INTEGER NOT NULL,
  old_clearance             TEXT    NULL,
  new_clearance             TEXT    NOT NULL,
  old_rights_tier           TEXT    NULL,
  new_rights_tier           TEXT    NOT NULL,
  changed_by                TEXT    NOT NULL,
  change_reason             TEXT    NOT NULL,
  reviewed_by               TEXT    NULL,
  evidence_ref              TEXT    NULL,
  old_policy_snapshot_json  TEXT    NULL CHECK (old_policy_snapshot_json IS NULL OR json_valid(old_policy_snapshot_json) = 1),
  new_policy_snapshot_json  TEXT    NOT NULL CHECK (json_valid(new_policy_snapshot_json) = 1),
  logged_at_utc             TEXT    NOT NULL
);

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_after_insert
AFTER INSERT ON rights_manifest
BEGIN
  INSERT INTO rights_audit_log (
    rights_id, book_id, edition_id, territory_code, event_type,
    old_policy_version, new_policy_version, old_clearance, new_clearance,
    old_rights_tier, new_rights_tier, changed_by, change_reason, reviewed_by, evidence_ref,
    old_policy_snapshot_json, new_policy_snapshot_json, logged_at_utc
  ) VALUES (
    NEW.rights_id, NEW.book_id, NEW.edition_id, NEW.territory_code, 'INSERT',
    NULL, NEW.policy_version, NULL, NEW.distribution_clearance,
    NULL, NEW.rights_tier, NEW.changed_by, NEW.change_reason, NEW.reviewed_by, NEW.supporting_evidence_ref,
    NULL,
    json_object(
      'policy_version', NEW.policy_version,
      'distribution_clearance', NEW.distribution_clearance,
      'rights_tier', NEW.rights_tier,
      'rights_holder', NEW.rights_holder,
      'license_basis', NEW.license_basis,
      'permitted_uses', json(NEW.permitted_uses_json),
      'attribution_required', NEW.attribution_required,
      'attribution_text', NEW.attribution_text,
      'restrictions', json(NEW.restrictions_json),
      'effective_from_utc', NEW.effective_from_utc,
      'expires_at_utc', NEW.expires_at_utc,
      'review_due_utc', NEW.review_due_utc,
      'overdue_review_policy', NEW.overdue_review_policy,
      'supporting_evidence_ref', NEW.supporting_evidence_ref,
      'critical_edition_apparatus_cleared', NEW.critical_edition_apparatus_cleared,
      'jurisdiction_evaluation_note', NEW.jurisdiction_evaluation_note,
      'reviewed_by', NEW.reviewed_by,
      'reviewed_at_utc', NEW.reviewed_at_utc
    ),
    NEW.updated_at_utc
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_manifest_after_update
AFTER UPDATE ON rights_manifest
BEGIN
  INSERT INTO rights_audit_log (
    rights_id, book_id, edition_id, territory_code, event_type,
    old_policy_version, new_policy_version, old_clearance, new_clearance,
    old_rights_tier, new_rights_tier, changed_by, change_reason, reviewed_by, evidence_ref,
    old_policy_snapshot_json, new_policy_snapshot_json, logged_at_utc
  ) VALUES (
    NEW.rights_id, NEW.book_id, NEW.edition_id, NEW.territory_code, 'UPDATE',
    OLD.policy_version, NEW.policy_version, OLD.distribution_clearance, NEW.distribution_clearance,
    OLD.rights_tier, NEW.rights_tier, NEW.changed_by, NEW.change_reason, NEW.reviewed_by, NEW.supporting_evidence_ref,
    json_object(
      'policy_version', OLD.policy_version,
      'distribution_clearance', OLD.distribution_clearance,
      'rights_tier', OLD.rights_tier,
      'rights_holder', OLD.rights_holder,
      'license_basis', OLD.license_basis,
      'permitted_uses', json(OLD.permitted_uses_json),
      'attribution_required', OLD.attribution_required,
      'attribution_text', OLD.attribution_text,
      'restrictions', json(OLD.restrictions_json),
      'effective_from_utc', OLD.effective_from_utc,
      'expires_at_utc', OLD.expires_at_utc,
      'review_due_utc', OLD.review_due_utc,
      'overdue_review_policy', OLD.overdue_review_policy,
      'supporting_evidence_ref', OLD.supporting_evidence_ref,
      'critical_edition_apparatus_cleared', OLD.critical_edition_apparatus_cleared,
      'jurisdiction_evaluation_note', OLD.jurisdiction_evaluation_note,
      'reviewed_by', OLD.reviewed_by,
      'reviewed_at_utc', OLD.reviewed_at_utc
    ),
    json_object(
      'policy_version', NEW.policy_version,
      'distribution_clearance', NEW.distribution_clearance,
      'rights_tier', NEW.rights_tier,
      'rights_holder', NEW.rights_holder,
      'license_basis', NEW.license_basis,
      'permitted_uses', json(NEW.permitted_uses_json),
      'attribution_required', NEW.attribution_required,
      'attribution_text', NEW.attribution_text,
      'restrictions', json(NEW.restrictions_json),
      'effective_from_utc', NEW.effective_from_utc,
      'expires_at_utc', NEW.expires_at_utc,
      'review_due_utc', NEW.review_due_utc,
      'overdue_review_policy', NEW.overdue_review_policy,
      'supporting_evidence_ref', NEW.supporting_evidence_ref,
      'critical_edition_apparatus_cleared', NEW.critical_edition_apparatus_cleared,
      'jurisdiction_evaluation_note', NEW.jurisdiction_evaluation_note,
      'reviewed_by', NEW.reviewed_by,
      'reviewed_at_utc', NEW.reviewed_at_utc
    ),
    NEW.updated_at_utc
  );
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_audit_log_no_delete
BEFORE DELETE ON rights_audit_log
BEGIN
  SELECT RAISE(ABORT, 'rights_audit_log is append-only; DELETE is forbidden');
END;

CREATE TRIGGER IF NOT EXISTS trg_rights_audit_log_no_update
BEFORE UPDATE ON rights_audit_log
BEGIN
  SELECT RAISE(ABORT, 'rights_audit_log is append-only; UPDATE is forbidden');
END;
