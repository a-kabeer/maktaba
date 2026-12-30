-- Maktabatul Kabeer: books/{book_id}/{edition_id}/v{version}/book.db (opened mode=ro&immutable=1)
-- Rev 1.3: Zero SQLite FTS5 tables; search & dictionary indexing via Rust Tantivy exclusively.
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS book_meta (
  singleton_id      INTEGER PRIMARY KEY CHECK (singleton_id = 1),
  book_id           TEXT NOT NULL,
  edition_id        TEXT NOT NULL,
  version           INTEGER NOT NULL,
  title             TEXT NOT NULL,
  language          TEXT NOT NULL,
  rtl_script        TEXT NOT NULL,
  book_format       TEXT NOT NULL CHECK (book_format IN ('unicode','pdf_only','hybrid_pdf_unicode','pdf_with_toc_index')),
  -- Legacy binary AMD-02 compatibility projection (1 iff effective_print_parity_status = 'VERIFIED')
  is_print_verified            INTEGER NOT NULL DEFAULT 0 CHECK (is_print_verified IN (0, 1)),
  -- MKB-83: 3-level text provenance & 4-state print parity (fail-closed defaults for additive compatibility)
  text_provenance_level        TEXT NOT NULL DEFAULT 'LEVEL_2_DIGITIZED_UNICODE' CHECK (
    text_provenance_level IN (
      'LEVEL_1_PRINT_VERIFIED_PROOFREAD',
      'LEVEL_2_DIGITIZED_UNICODE',
      'LEVEL_3_MACHINE_OCR'
    )
  ),
  print_parity_status          TEXT NOT NULL DEFAULT 'NOT_VERIFIED' CHECK (
    print_parity_status IN ('VERIFIED', 'PARTIAL', 'NOT_VERIFIED', 'MISMATCH')
  ),
  print_parity_evidence_ref    TEXT NULL,
  print_parity_coverage        TEXT NOT NULL DEFAULT 'NONE' CHECK (length(trim(print_parity_coverage)) > 0),
  print_parity_verified_at_utc TEXT NULL CHECK (
    print_parity_verified_at_utc IS NULL
    OR print_parity_verified_at_utc GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  ),
  is_dictionary     INTEGER NOT NULL DEFAULT 0,
  edition_label     TEXT NULL,
  publisher_id      TEXT NULL,
  publisher_name    TEXT NULL,
  schema_version    INTEGER NOT NULL,
  source_library    TEXT NOT NULL,
  source_record_id  TEXT NOT NULL,
  -- Legacy flat rights projection derived from fail-closed rights_manifest + distribution_gate.sql (MKB-84)
  rights_status                      TEXT NOT NULL CHECK (rights_status IN ('public_domain','authorized_partner','open_license','restricted_hidden')),
  -- MKB-84: Additive jurisdictional/edition rights & artifact-verification provenance fields
  work_id                            TEXT NULL,
  underlying_text_status             TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK (
    underlying_text_status IN ('PUBLIC_DOMAIN_CLASSICAL', 'COPYRIGHTED_MODERN', 'UNKNOWN')
  ),
  rights_id                          TEXT NULL,
  rights_territory_code              TEXT NULL,
  rights_policy_version              INTEGER NULL CHECK (rights_policy_version IS NULL OR rights_policy_version >= 1),
  critical_edition_apparatus_cleared INTEGER NOT NULL DEFAULT 0 CHECK (critical_edition_apparatus_cleared IN (0, 1)),
  rights_evidence_ref                TEXT NULL,
  content_artifact_id                TEXT NULL,
  source_hash       TEXT NOT NULL,
  CHECK (
    is_print_verified = 0
    OR (is_print_verified = 1 AND edition_label IS NOT NULL AND publisher_id IS NOT NULL AND length(trim(source_hash)) > 0)
  ),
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

CREATE TABLE IF NOT EXISTS toc_nodes (
  node_id          TEXT PRIMARY KEY,
  parent_id        TEXT NULL,
  title            TEXT NOT NULL,
  start_passage_id TEXT NULL,
  pdf_page_no      INTEGER NULL,
  sort_order       INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_toc_parent_sort ON toc_nodes(parent_id, sort_order);

CREATE TABLE IF NOT EXISTS passages (
  passage_id      TEXT PRIMARY KEY,
  seq_no          INTEGER NOT NULL UNIQUE,
  toc_node_id     TEXT NULL,
  volume_no       INTEGER NULL,
  printed_page_no INTEGER NULL,
  pdf_page_no     INTEGER NULL,
  content_json    TEXT NOT NULL,
  body_display    TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_passages_vol_page ON passages(volume_no, printed_page_no, seq_no);
CREATE INDEX IF NOT EXISTS idx_passages_pdf_page ON passages(pdf_page_no);

CREATE TABLE IF NOT EXISTS footnotes (
  footnote_id   TEXT PRIMARY KEY,
  passage_id    TEXT NOT NULL REFERENCES passages(passage_id),
  marker_index  INTEGER NOT NULL,
  content_json  TEXT NOT NULL,
  body_display  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_footnotes_passage ON footnotes(passage_id, marker_index);

CREATE TABLE IF NOT EXISTS page_mappings (
  id              INTEGER PRIMARY KEY,
  pdf_edition_id  TEXT NOT NULL,
  passage_id      TEXT NULL,
  volume_no       INTEGER NULL,
  printed_page_no INTEGER NULL,
  pdf_page_no     INTEGER NOT NULL CHECK (pdf_page_no >= 1),
  char_start      INTEGER NULL,
  char_end        INTEGER NULL,
  bbox_norm_json  TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_pm_passage ON page_mappings(pdf_edition_id, passage_id);
CREATE INDEX IF NOT EXISTS idx_pm_page ON page_mappings(pdf_edition_id, pdf_page_no);

CREATE TABLE IF NOT EXISTS dictionary_entries (
  entry_id         TEXT PRIMARY KEY,
  headword_display TEXT NOT NULL,
  headword_exact   TEXT NOT NULL,
  headword_broad   TEXT NOT NULL,
  root_ar          TEXT NULL,
  passage_id       TEXT NOT NULL,
  printed_page_no  INTEGER NULL
);
CREATE INDEX IF NOT EXISTS idx_dict_exact ON dictionary_entries(headword_exact);

CREATE TABLE IF NOT EXISTS passage_anchors (
  anchor_id   TEXT PRIMARY KEY,
  ref_uri     TEXT NOT NULL,
  passage_id  TEXT NOT NULL,
  char_offset INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_anchors_ref ON passage_anchors(ref_uri, passage_id);

-- v1 -> v2 Book Revision Stability Policy:
-- passage_id values MUST remain immutable across minor corrections within the same edition.
-- If a passage is split/merged/removed in v2+, include an optional passage_id_remap(old_id, new_id)
-- mapping so existing user bookmarks, notes, and highlights survive without data loss.

CREATE TABLE IF NOT EXISTS passage_id_remap (
  old_passage_id TEXT PRIMARY KEY,
  new_passage_id TEXT NULL,
  reason         TEXT NOT NULL CHECK (reason IN ('split','merged','corrected','removed'))
);
