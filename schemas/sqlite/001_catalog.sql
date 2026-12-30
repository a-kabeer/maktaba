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
  rights_status         TEXT NOT NULL CHECK (rights_status IN ('public_domain','authorized_partner','open_license','restricted_hidden')),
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
