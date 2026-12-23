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
  is_print_verified     INTEGER NOT NULL DEFAULT 0 CHECK (is_print_verified IN (0, 1)),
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
  )
);
CREATE INDEX IF NOT EXISTS idx_books_cat_sort ON books(category_id, sort_key);
CREATE INDEX IF NOT EXISTS idx_books_lang_fmt ON books(language, book_format);
CREATE INDEX IF NOT EXISTS idx_books_print ON books(is_print_verified);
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
