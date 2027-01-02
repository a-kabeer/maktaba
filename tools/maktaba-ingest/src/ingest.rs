use crate::catalog::{
    localize_single_field, pack_catalog_db, resolve_amd02_parity_state,
    upsert_and_pack_catalog_db, upsert_catalog_db_deferred, CatalogBookInput, CATALOG_DB_ZST_URL,
};
use crate::manifest::{
    build_and_sign_manifest, BookManifestEntry, CatalogManifestPayload, CoverArtifactEntry,
    DbArtifactEntry, PdfArtifactEntry,
};
use crate::packer::{atomic_write, pack_book_db, verify_packed};
use crate::parser::parse_content_markup;
use crypto_jcs::{sha256_hex, verify_manifest, SignatureEnvelope};
use ed25519_dalek::{SigningKey, VerifyingKey};
use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use tantivy_index::dictionary::{DictionaryEntryDoc, DictionaryIndex};
use tantivy_index::{PassageDoc, PassageSearchIndex};

/// Authorized unencrypted book export JSON schema for offline `C-05` ingestion.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AuthorizedBookExport {
    pub title: String,
    pub language: String,
    #[serde(default)]
    pub rtl_script: Option<String>,
    pub author_id: String,
    #[serde(default)]
    pub author_name_ar: Option<String>,
    #[serde(default)]
    pub author_name_ur: Option<String>,
    #[serde(default)]
    pub author_name_en: Option<String>,
    pub category_id: String,
    #[serde(default)]
    pub category_name_ar: Option<String>,
    #[serde(default)]
    pub category_name_ur: Option<String>,
    #[serde(default)]
    pub category_name_en: Option<String>,
    #[serde(default)]
    pub century_hijri: i64,
    #[serde(default)]
    pub book_format: Option<String>,
    #[serde(default)]
    pub is_dictionary: bool,
    pub rights_status: String,
    #[serde(default)]
    pub claimed_print_verified: bool,
    #[serde(default)]
    pub text_provenance_level: Option<String>,
    #[serde(default)]
    pub print_parity_status: Option<String>,
    #[serde(default)]
    pub print_parity_evidence_ref: Option<String>,
    #[serde(default)]
    pub print_parity_coverage: Option<String>,
    #[serde(default)]
    pub print_parity_verified_at_utc: Option<String>,
    #[serde(default)]
    pub edition_label: Option<String>,
    #[serde(default)]
    pub publisher_id: Option<String>,
    #[serde(default)]
    pub publisher_name: Option<String>,
    #[serde(default)]
    pub source_library: Option<String>,
    #[serde(default)]
    pub source_record_id: Option<String>,
    #[serde(default)]
    pub source_hash: Option<String>,
    #[serde(default)]
    pub toc_nodes: Vec<ExportTocNode>,
    pub passages: Vec<ExportPassage>,
    #[serde(default)]
    pub dictionary_entries: Vec<ExportDictionaryEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExportTocNode {
    pub node_id: String,
    #[serde(default)]
    pub parent_id: Option<String>,
    pub title: String,
    #[serde(default)]
    pub start_passage_id: Option<String>,
    #[serde(default)]
    pub pdf_page_no: Option<i64>,
    pub sort_order: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExportPassage {
    pub passage_id: String,
    pub seq_no: i64,
    #[serde(default)]
    pub toc_node_id: Option<String>,
    #[serde(default)]
    pub volume_no: Option<i64>,
    #[serde(default)]
    pub printed_page_no: Option<i64>,
    #[serde(default)]
    pub pdf_page_no: Option<i64>,
    pub raw_markup: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ExportDictionaryEntry {
    pub entry_id: String,
    pub headword_display: String,
    #[serde(default)]
    pub root_ar: Option<String>,
    pub passage_id: String,
    #[serde(default)]
    pub printed_page_no: Option<i64>,
}

#[derive(Debug, Clone)]
pub struct IngestOptions {
    pub input_path: PathBuf,
    pub book_id: String,
    pub edition_id: String,
    pub version: u32,
    pub output_dir: PathBuf,
    pub pdf_path: Option<PathBuf>,
    pub cover_path: Option<PathBuf>,
    pub signing_key_file: Option<PathBuf>,
    pub key_id: Option<String>,
    pub valid_days: u64,
    pub zstd_level: i32,
    pub skip_catalog_pack: bool,
}

#[derive(Debug, Clone)]
pub struct IngestSummary {
    pub book_id: String,
    pub edition_id: String,
    pub version: u32,
    pub db_path: PathBuf,
    pub zst_path: PathBuf,
    pub db_sha256: String,
    pub zst_sha256: String,
    pub catalog_db_path: PathBuf,
    pub catalog_zst_path: PathBuf,
    pub catalog_db_sha256: String,
    pub catalog_zst_sha256: String,
    pub pdf_path: Option<PathBuf>,
    pub pdf_sha256: Option<String>,
    pub pdf_size_bytes: Option<u64>,
    pub pdf_page_count: Option<u32>,
    pub cover_path: Option<PathBuf>,
    pub cover_sha256: Option<String>,
    pub cover_size_bytes: Option<u64>,
    pub passages_indexed: usize,
    pub footnotes_stored: usize,
    pub dictionary_entries_indexed: usize,
    pub is_print_verified: bool,
    pub manifest_version: u64,
    pub manifest_signed: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PublicKeyTrustEntry {
    pub key_id: String,
    pub algorithm: String,
    pub public_key_hex: String,
}

#[derive(Debug, Clone)]
pub struct GeneratedKeypair {
    pub key_id: String,
    pub private_key_path: PathBuf,
    pub public_key_path: PathBuf,
    pub public_key_hex: String,
}

#[derive(Debug, Clone)]
pub struct VerifiedManifestSummary {
    pub key_id: String,
    pub manifest_version: u64,
    pub book_count: usize,
}

fn count_pdf_pages_from_bytes(bytes: &[u8]) -> u32 {
    // 1) Prefer counting individual `/Type /Page` dictionaries (excluding `/Pages`).
    let mut page_count: u32 = 0;
    let mut i = 0;
    while i + 5 <= bytes.len() {
        if &bytes[i..i + 5] == b"/Type" {
            let mut j = i + 5;
            while j < bytes.len() && bytes[j].is_ascii_whitespace() {
                j += 1;
            }
            if j + 5 <= bytes.len() && &bytes[j..j + 5] == b"/Page" {
                let next = bytes.get(j + 5).copied();
                if next.is_none_or(|b| !b.is_ascii_alphabetic()) {
                    page_count = page_count.saturating_add(1);
                    i = j + 5;
                    continue;
                }
            }
        }
        i += 1;
    }
    if page_count > 0 {
        return page_count;
    }
    // 2) Fallback: max `/Count <N>` integer value found in `/Pages` tree.
    let mut max_count: u32 = 0;
    let mut k = 0;
    while k + 6 <= bytes.len() {
        if &bytes[k..k + 6] == b"/Count" {
            let mut m = k + 6;
            while m < bytes.len() && bytes[m].is_ascii_whitespace() {
                m += 1;
            }
            let start = m;
            while m < bytes.len() && bytes[m].is_ascii_digit() {
                m += 1;
            }
            if m > start {
                if let Ok(s) = std::str::from_utf8(&bytes[start..m]) {
                    if let Ok(n) = s.parse::<u32>() {
                        if n > max_count {
                            max_count = n;
                        }
                    }
                }
            }
            k = m;
            continue;
        }
        k += 1;
    }
    max_count
}

fn read_and_validate_pdf(path: &Path) -> Result<(Vec<u8>, String, u64, u32), Box<dyn std::error::Error>> {
    if !path.exists() {
        return Err(format!("PDF file not found: {}", path.display()).into());
    }
    let bytes = fs::read(path)?;
    if bytes.len() < 5 || &bytes[..5] != b"%PDF-" {
        return Err(format!(
            "file is not a valid PDF (missing %PDF- header): {}",
            path.display()
        )
        .into());
    }
    let sha = sha256_hex(&bytes);
    let size = bytes.len() as u64;
    let pages = count_pdf_pages_from_bytes(&bytes);
    Ok((bytes, sha, size, pages))
}

fn read_and_validate_cover(
    path: &Path,
) -> Result<(Vec<u8>, &'static str, String, u64), Box<dyn std::error::Error>> {
    if !path.exists() {
        return Err(format!("cover image not found: {}", path.display()).into());
    }
    let bytes = fs::read(path)?;
    let ext: &'static str = if bytes.len() >= 3 && bytes[0..3] == [0xFF, 0xD8, 0xFF] {
        "jpg"
    } else if bytes.len() >= 8
        && bytes[0..8] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    {
        "png"
    } else if bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        "webp"
    } else {
        return Err(format!(
            "file is not a valid cover image (expected jpg/png/webp magic bytes): {}",
            path.display()
        )
        .into());
    };
    let sha = sha256_hex(&bytes);
    let size = bytes.len() as u64;
    Ok((bytes, ext, sha, size))
}

#[derive(Debug, Clone)]
pub struct CatalogTaxonomyUpsert {
    pub catalog_db_path: PathBuf,
    pub author_id: Option<String>,
    pub author_name_ur: Option<String>,
    pub author_name_ar: Option<String>,
    pub author_name_en: Option<String>,
    pub category_id: Option<String>,
    pub category_name_ur: Option<String>,
    pub category_name_ar: Option<String>,
    pub category_name_en: Option<String>,
    pub category_parent_id: Option<String>,
}

#[derive(Debug, Clone)]
pub struct CatalogTaxonomyUpsertResult {
    pub author_inserted: Option<bool>,
    pub category_inserted: Option<bool>,
    pub author_count: i64,
    pub category_count: i64,
}

/// Idempotently inserts an author and/or category into `catalog.db` (`INSERT OR IGNORE`).
/// Accepts both placeholder IDs (e.g., `mj-author-52`, `mj-category-629`) and real IDs.
pub fn upsert_catalog_taxonomy(
    opts: &CatalogTaxonomyUpsert,
) -> Result<CatalogTaxonomyUpsertResult, Box<dyn std::error::Error>> {
    if opts.author_id.is_none() && opts.category_id.is_none() {
        return Err("provide at least --author-id or --category-id".into());
    }
    if let Some(parent) = opts.catalog_db_path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)?;
        }
    }
    let conn = crate::catalog::open_or_init_catalog_db(&opts.catalog_db_path)?;

    let mut category_inserted = None;
    if let Some(cat_id) = opts.category_id.as_deref() {
        validate_identifier("category_id", cat_id)?;
        if let Some(parent_id) = opts.category_parent_id.as_deref() {
            validate_identifier("category_parent_id", parent_id)?;
        }
        let changed = conn.execute(
            "INSERT OR IGNORE INTO categories (category_id, parent_id, name_ar, name_ur, name_en, sort_order)
             VALUES (?, ?, ?, ?, ?, 0)",
            params![
                cat_id,
                opts.category_parent_id,
                opts.category_name_ar,
                opts.category_name_ur,
                opts.category_name_en,
            ],
        )?;
        category_inserted = Some(changed > 0);
    }

    let mut author_inserted = None;
    if let Some(auth_id) = opts.author_id.as_deref() {
        validate_identifier("author_id", auth_id)?;
        let changed = conn.execute(
            "INSERT OR IGNORE INTO authors (author_id, name_ar, name_ur, name_en)
             VALUES (?, ?, ?, ?)",
            params![
                auth_id,
                opts.author_name_ar,
                opts.author_name_ur,
                opts.author_name_en,
            ],
        )?;
        author_inserted = Some(changed > 0);
    }

    let author_count: i64 = conn.query_row("SELECT COUNT(*) FROM authors", [], |r| r.get(0))?;
    let category_count: i64 =
        conn.query_row("SELECT COUNT(*) FROM categories", [], |r| r.get(0))?;

    Ok(CatalogTaxonomyUpsertResult {
        author_inserted,
        category_inserted,
        author_count,
        category_count,
    })
}

/// Fail-closed identifier validation preventing path traversal in artifact keys.
pub fn validate_identifier(label: &str, value: &str) -> Result<(), String> {
    if value.is_empty() || value.len() > 128 {
        return Err(format!("{label} must be 1..=128 ASCII characters"));
    }
    if !value
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
    {
        return Err(format!(
            "{label} '{value}' contains invalid characters (allowed: A-Z, a-z, 0-9, '-', '_')"
        ));
    }
    Ok(())
}

/// Fail-closed rights check matching `services/api/cmd/api/main.go`.
pub fn is_public_rights_status(status: &str) -> bool {
    matches!(
        status,
        "public_domain" | "authorized_partner" | "open_license"
    )
}

/// Strict AMD-02 + MKB-83 fail-closed print verification check matching `schemas/sqlite/001_catalog.sql`.
#[allow(clippy::too_many_arguments)]
pub fn resolve_amd02_print_verified(
    claimed_verified: bool,
    edition_label: Option<&str>,
    publisher_id: Option<&str>,
    source_hash: Option<&str>,
    print_parity_evidence_ref: Option<&str>,
    print_parity_coverage: Option<&str>,
    print_parity_verified_at_utc: Option<&str>,
) -> bool {
    resolve_amd02_parity_state(
        claimed_verified,
        edition_label,
        publisher_id,
        source_hash,
        None,
        print_parity_evidence_ref,
        print_parity_coverage,
        print_parity_verified_at_utc,
        None,
    )
    .is_print_verified
}

fn default_rtl_script(language: &str) -> &'static str {
    match language {
        "ur" => "arab-ur",
        "ar" => "arab",
        _ => "latn",
    }
}

fn current_unix_seconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn create_canonical_book_schema(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch(include_str!("../../../schemas/sqlite/002_book.sql"))
}

fn load_signing_key_from_hex_file(path: &Path) -> Result<SigningKey, Box<dyn std::error::Error>> {
    let raw = fs::read_to_string(path)?;
    let decoded = hex::decode(raw.trim())?;
    if decoded.len() != 32 {
        return Err(format!(
            "Ed25519 private key in {} must be exactly 32 bytes (64 hex chars), got {} bytes",
            path.display(),
            decoded.len()
        )
        .into());
    }
    let mut seed = [0u8; 32];
    seed.copy_from_slice(&decoded);
    Ok(SigningKey::from_bytes(&seed))
}

/// Offline `O-06` Ed25519 keypair generator. Never requires network access.
pub fn generate_offline_keypair(
    key_id: &str,
    out_dir: &Path,
    seed_hex: Option<&str>,
) -> Result<GeneratedKeypair, Box<dyn std::error::Error>> {
    validate_identifier("key_id", key_id)?;

    let seed: [u8; 32] = match seed_hex {
        Some(raw) => {
            let bytes = hex::decode(raw.trim())?;
            if bytes.len() != 32 {
                return Err("seed_hex must be exactly 64 hex characters (32 bytes)".into());
            }
            let mut arr = [0u8; 32];
            arr.copy_from_slice(&bytes);
            arr
        }
        None => read_os_random_32()?,
    };

    let signing_key = SigningKey::from_bytes(&seed);
    let verifying_key = signing_key.verifying_key();
    let public_key_hex = hex::encode(verifying_key.to_bytes());

    fs::create_dir_all(out_dir)?;
    let private_key_path = out_dir.join(format!("{key_id}.private.hex"));
    let public_key_path = out_dir.join(format!("{key_id}.public.json"));

    fs::write(&private_key_path, format!("{}\n", hex::encode(signing_key.to_bytes())))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&private_key_path, fs::Permissions::from_mode(0o600))?;
    }

    let trust_entry = PublicKeyTrustEntry {
        key_id: key_id.to_string(),
        algorithm: "Ed25519".to_string(),
        public_key_hex: public_key_hex.clone(),
    };
    fs::write(&public_key_path, serde_json::to_string_pretty(&trust_entry)?)?;

    Ok(GeneratedKeypair {
        key_id: key_id.to_string(),
        private_key_path,
        public_key_path,
        public_key_hex,
    })
}

#[cfg(unix)]
fn read_os_random_32() -> Result<[u8; 32], Box<dyn std::error::Error>> {
    use std::io::Read;
    let mut file = fs::File::open("/dev/urandom")?;
    let mut buf = [0u8; 32];
    file.read_exact(&mut buf)?;
    Ok(buf)
}

#[cfg(not(unix))]
fn read_os_random_32() -> Result<[u8; 32], Box<dyn std::error::Error>> {
    Err("On non-Unix hosts, pass --seed-hex (64 hex chars from OS CSPRNG) to keygen".into())
}

/// Ingest an authorized unencrypted JSON book export into edition-scoped `.db.zst`,
/// incrementally upsert into `catalog/catalog.db` + `catalog/catalog.db.zst`,
/// update Tantivy search/dictionary indexes, and emit/sign `manifests/catalog-v1.json`.
pub fn ingest_authorized_export(
    opts: &IngestOptions,
) -> Result<IngestSummary, Box<dyn std::error::Error>> {
    validate_identifier("book_id", &opts.book_id)?;
    validate_identifier("edition_id", &opts.edition_id)?;
    if opts.version < 1 {
        return Err("version must be >= 1".into());
    }

    let raw_input = fs::read_to_string(&opts.input_path)?;
    let export: AuthorizedBookExport = serde_json::from_str(&raw_input)?;

    if !matches!(export.language.as_str(), "ur" | "ar" | "en") {
        return Err(format!(
            "unsupported language '{}'; expected 'ur', 'ar', or 'en'",
            export.language
        )
        .into());
    }
    if !is_public_rights_status(&export.rights_status) {
        return Err(format!(
            "fail-closed rights check rejected rights_status '{}'",
            export.rights_status
        )
        .into());
    }
    if export.passages.is_empty() {
        return Err("authorized export contains zero passages".into());
    }

    let book_format = export
        .book_format
        .as_deref()
        .unwrap_or("unicode")
        .to_string();
    if !matches!(
        book_format.as_str(),
        "unicode" | "pdf_only" | "hybrid_pdf_unicode" | "pdf_with_toc_index"
    ) {
        return Err(format!("unsupported book_format '{book_format}'").into());
    }

    let rtl_script = export
        .rtl_script
        .as_deref()
        .unwrap_or_else(|| default_rtl_script(&export.language))
        .to_string();
    let source_hash = export
        .source_hash
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let parity = resolve_amd02_parity_state(
        export.claimed_print_verified,
        export.edition_label.as_deref(),
        export.publisher_id.as_deref(),
        source_hash.as_deref(),
        export.print_parity_status.as_deref(),
        export.print_parity_evidence_ref.as_deref(),
        export.print_parity_coverage.as_deref(),
        export.print_parity_verified_at_utc.as_deref(),
        export.text_provenance_level.as_deref(),
    );
    let is_print_verified = parity.is_print_verified;
    let stored_source_hash = source_hash
        .clone()
        .unwrap_or_else(|| sha256_hex(raw_input.as_bytes()));
    drop(raw_input);
    let source_library = export
        .source_library
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("authorized_export")
        .to_string();

    let pdf_validated = match &opts.pdf_path {
        Some(path) => Some(read_and_validate_pdf(path)?),
        None => None,
    };
    let cover_validated = match &opts.cover_path {
        Some(path) => Some(read_and_validate_cover(path)?),
        None => None,
    };

    // Refuse an incompatible v1 index before changing book/catalog artifacts.
    let idx_root = opts.output_dir.join("tantivy_index");
    let passage_idx = PassageSearchIndex::open_or_create(&idx_root.join("passages"))?;
    let book_dir = opts
        .output_dir
        .join("books")
        .join(&opts.book_id)
        .join(&opts.edition_id)
        .join(format!("v{}", opts.version));
    fs::create_dir_all(&book_dir)?;

    let db_path = book_dir.join("book.db");
    let zst_path = book_dir.join("book.db.zst");
    if db_path.exists() {
        fs::remove_file(&db_path)?;
    }

    let mut conn = Connection::open(&db_path)?;
    create_canonical_book_schema(&conn)?;

    let mut passage_docs = Vec::with_capacity(export.passages.len());
    let author_name = [export.author_name_ar.as_deref(), export.author_name_ur.as_deref(), export.author_name_en.as_deref()]
        .into_iter().flatten().collect::<Vec<_>>().join(" ");
    let mut footnotes_stored = 0usize;
    let mut max_volume_no: i64 = 1;
    let mut max_page_no: Option<i64> = None;
    let mut dict_docs = Vec::with_capacity(export.dictionary_entries.len());

    {
        let tx = conn.transaction()?;
        tx.execute(
            "INSERT INTO book_meta (
                singleton_id, book_id, edition_id, version, title, language, rtl_script,
                book_format, is_print_verified, is_dictionary, edition_label, publisher_id,
                publisher_name, schema_version, source_library, source_record_id, rights_status,
                source_hash, text_provenance_level, print_parity_status, print_parity_evidence_ref,
                print_parity_coverage, print_parity_verified_at_utc
            ) VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            params![
                opts.book_id,
                opts.edition_id,
                opts.version as i64,
                export.title,
                export.language,
                rtl_script,
                book_format,
                if is_print_verified { 1 } else { 0 },
                if export.is_dictionary { 1 } else { 0 },
                export.edition_label,
                export.publisher_id,
                export.publisher_name,
                source_library,
                export
                    .source_record_id
                    .as_deref()
                    .unwrap_or(&opts.book_id),
                export.rights_status,
                stored_source_hash,
                parity.text_provenance_level,
                parity.print_parity_status,
                parity.print_parity_evidence_ref,
                parity.print_parity_coverage,
                parity.print_parity_verified_at_utc,
            ],
        )?;

        for node in &export.toc_nodes {
            tx.prepare_cached("INSERT INTO toc_nodes (node_id, parent_id, title, start_passage_id, pdf_page_no, sort_order)
                 VALUES (?, ?, ?, ?, ?, ?)")?.execute(params![
                    node.node_id,
                    node.parent_id,
                    node.title,
                    node.start_passage_id,
                    node.pdf_page_no,
                    node.sort_order,
                ],
            )?;
        }

        for p in &export.passages {
            if let Some(v) = p.volume_no {
                if v > max_volume_no {
                    max_volume_no = v;
                }
            }
            if let Some(pg) = p.printed_page_no.or(p.pdf_page_no) {
                if pg >= 1 {
                    max_page_no = Some(max_page_no.map_or(pg, |cur| cur.max(pg)));
                }
            }

            let parsed = parse_content_markup(&p.raw_markup);
            tx.prepare_cached("INSERT INTO passages (passage_id, seq_no, toc_node_id, volume_no, printed_page_no, pdf_page_no, content_json, body_display)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?)")?.execute(params![
                    p.passage_id,
                    p.seq_no,
                    p.toc_node_id,
                    p.volume_no,
                    p.printed_page_no,
                    p.pdf_page_no,
                    parsed.content_json,
                    parsed.body_display,
                ],
            )?;
            for fn_item in &parsed.footnotes {
                tx.prepare_cached("INSERT INTO footnotes (footnote_id, passage_id, marker_index, content_json, body_display)
                     VALUES (?, ?, ?, ?, ?)")?.execute(params![
                        format!("{}-fn-{}", p.passage_id, fn_item.marker_index),
                        p.passage_id,
                        fn_item.marker_index,
                        fn_item.content_json,
                        fn_item.body_display,
                    ],
                )?;
                footnotes_stored += 1;
                passage_docs.push(PassageDoc {
                    book_id: opts.book_id.clone(), edition_id: opts.edition_id.clone(),
                    passage_id: p.passage_id.clone(), volume_no: p.volume_no,
                    printed_page_no: p.printed_page_no, author_id: export.author_id.clone(),
                    category_id: export.category_id.clone(), century_hijri: export.century_hijri,
                    book_format: book_format.clone(), is_print_verified, is_footnote: true,
                    body_display: fn_item.body_display.clone(), book_title: export.title.clone(),
                    author_name: author_name.clone(),
                    footnote_id: Some(format!("{}-fn-{}", p.passage_id, fn_item.marker_index)),
                });
            }
            passage_docs.push(PassageDoc {
                book_id: opts.book_id.clone(),
                edition_id: opts.edition_id.clone(),
                passage_id: p.passage_id.clone(),
                volume_no: p.volume_no,
                printed_page_no: p.printed_page_no,
                author_id: export.author_id.clone(),
                category_id: export.category_id.clone(),
                century_hijri: export.century_hijri,
                book_format: book_format.clone(),
                is_print_verified,
                is_footnote: false,
                body_display: parsed.body_display,
                book_title: export.title.clone(), author_name: author_name.clone(), footnote_id: None,
            });
        }

        for entry in &export.dictionary_entries {
            tx.prepare_cached("INSERT INTO dictionary_entries (entry_id, headword_display, headword_exact, headword_broad, root_ar, passage_id, printed_page_no)
                 VALUES (?, ?, ?, ?, ?, ?, ?)")?.execute(params![
                    entry.entry_id,
                    entry.headword_display,
                    entry.headword_display,
                    entry.headword_display,
                    entry.root_ar,
                    entry.passage_id,
                    entry.printed_page_no,
                ],
            )?;
            dict_docs.push(DictionaryEntryDoc {
                entry_id: entry.entry_id.clone(),
                book_id: opts.book_id.clone(),
                passage_id: entry.passage_id.clone(),
                headword_display: entry.headword_display.clone(),
                root_ar: entry.root_ar.clone(),
            });
        }
        tx.commit()?;
    }
    drop(conn);

    // Copy validated PDF to canonical edition-scoped path if provided.
    let (pdf_artifact, out_pdf_path, out_pdf_sha256, out_pdf_size, out_pdf_pages) =
        match pdf_validated {
            Some((pdf_bytes, pdf_sha, pdf_size, detected_pages)) => {
                let target_pdf = book_dir.join("book.pdf");
                atomic_write(&target_pdf, &pdf_bytes)?;
                let page_count = if detected_pages > 0 {
                    detected_pages
                } else {
                    export
                        .passages
                        .iter()
                        .filter_map(|p| p.pdf_page_no)
                        .filter(|n| *n >= 1)
                        .max()
                        .unwrap_or(0) as u32
                };
                let entry = PdfArtifactEntry {
                    url: format!(
                        "books/{}/{}/v{}/book.pdf",
                        opts.book_id, opts.edition_id, opts.version
                    ),
                    sha256_raw: pdf_sha.clone(),
                    size_bytes: pdf_size,
                    page_count,
                };
                (
                    Some(entry),
                    Some(target_pdf),
                    Some(pdf_sha),
                    Some(pdf_size),
                    Some(page_count),
                )
            }
            None => (None, None, None, None, None),
        };

    // Copy validated cover image to canonical edition-scoped path if provided.
    let (cover_artifact, out_cover_path, out_cover_sha256, out_cover_size) = match cover_validated {
        Some((cover_bytes, ext, cover_sha, cover_size)) => {
            let file_name = format!("cover.{ext}");
            let target_cover = book_dir.join(&file_name);
            atomic_write(&target_cover, &cover_bytes)?;
            let entry = CoverArtifactEntry {
                url: format!(
                    "books/{}/{}/v{}/{}",
                    opts.book_id, opts.edition_id, opts.version, file_name
                ),
                sha256_raw: cover_sha.clone(),
                size_bytes: cover_size,
            };
            (
                Some(entry),
                Some(target_cover),
                Some(cover_sha),
                Some(cover_size),
            )
        }
        None => (None, None, None, None),
    };

    // Pack to deterministic Zstd artifact and verify dual SHA-256 round-trip.
    let packed = pack_book_db(&db_path, &zst_path, None, opts.zstd_level)?;
    verify_packed(&zst_path, &packed)?;

    // Incrementally upsert into authoritative catalog/catalog.db and pack catalog/catalog.db.zst.
    let (title_ar, title_ur, title_en) =
        localize_single_field(&export.language, Some(&export.title));
    let (publisher_name_ar, publisher_name_ur, publisher_name_en) =
        localize_single_field(&export.language, export.publisher_name.as_deref());
    let catalog_input = CatalogBookInput {
        book_id: opts.book_id.clone(),
        edition_id: opts.edition_id.clone(),
        version: opts.version,
        category_id: export.category_id.clone(),
        category_name_ar: export.category_name_ar.clone(),
        category_name_ur: export.category_name_ur.clone(),
        category_name_en: export.category_name_en.clone(),
        author_id: export.author_id.clone(),
        author_name_ar: export.author_name_ar.clone(),
        author_name_ur: export.author_name_ur.clone(),
        author_name_en: export.author_name_en.clone(),
        author_century_hijri: (export.century_hijri > 0).then_some(export.century_hijri),
        publisher_id: export.publisher_id.clone(),
        publisher_name_ar,
        publisher_name_ur,
        publisher_name_en,
        title_ar,
        title_ur,
        title_en,
        language: export.language.clone(),
        rtl_script,
        book_format: book_format.clone(),
        is_dictionary: export.is_dictionary,
        edition_label: export.edition_label.clone(),
        volume_count: max_volume_no,
        page_count: max_page_no,
        db_compressed_bytes: packed.compressed_bytes,
        db_uncompressed_bytes: packed.uncompressed_bytes,
        db_zst_sha256: packed.zst_sha256.clone(),
        db_sha256: packed.db_sha256.clone(),
        source_library,
        source_hash,
        rights_status: export.rights_status.clone(),
        parity,
    };
    let (
        catalog_db_path,
        catalog_zst_path,
        catalog_db_sha256,
        catalog_zst_sha256,
        catalog_manifest_entry,
    ) = if opts.skip_catalog_pack {
        let cat_db = upsert_catalog_db_deferred(&opts.output_dir, &[catalog_input])?;
        let cat_zst = opts.output_dir.join("catalog").join("catalog.db.zst");
        let placeholder = DbArtifactEntry {
            url: CATALOG_DB_ZST_URL.to_string(),
            sha256_zst: String::new(),
            sha256_raw: String::new(),
            compressed_bytes: 0,
            uncompressed_bytes: 0,
        };
        (cat_db, cat_zst, String::new(), String::new(), Some(placeholder))
    } else {
        let artifacts =
            upsert_and_pack_catalog_db(&opts.output_dir, &[catalog_input], opts.zstd_level)?;
        (
            artifacts.db_path,
            artifacts.zst_path,
            artifacts.packed.db_sha256,
            artifacts.packed.zst_sha256,
            Some(artifacts.manifest_entry),
        )
    };

    // Index passages & optional dictionary entries into Rust Tantivy (zero SQLite FTS5).
    passage_idx.replace_edition(&opts.book_id, &opts.edition_id, &passage_docs)?;

    if !dict_docs.is_empty() || idx_root.join("dict").exists() {
        let dict_idx = DictionaryIndex::open_or_create(&idx_root.join("dict"))?;
        dict_idx.replace_book(&opts.book_id, &dict_docs)?;
    }

    // Upsert catalog manifest entry and monotonically advance manifest_version.
    let manifests_dir = opts.output_dir.join("manifests");
    fs::create_dir_all(&manifests_dir)?;
    let manifest_json_path = manifests_dir.join("catalog-v1.json");
    let manifest_sig_path = manifests_dir.join("catalog-v1.sig");

    let db_entry = DbArtifactEntry {
        url: format!(
            "books/{}/{}/v{}/book.db.zst",
            opts.book_id, opts.edition_id, opts.version
        ),
        sha256_zst: packed.zst_sha256.clone(),
        sha256_raw: packed.db_sha256.clone(),
        compressed_bytes: packed.compressed_bytes,
        uncompressed_bytes: packed.uncompressed_bytes,
    };

    let book_entry = BookManifestEntry {
        book_id: opts.book_id.clone(),
        edition_id: opts.edition_id.clone(),
        version: opts.version,
        book_format,
        is_print_verified,
        db_artifact: Some(db_entry),
        pdf_artifact,
        cover_artifact,
    };

    let mut payload = if manifest_json_path.exists() {
        let existing_raw = fs::read_to_string(&manifest_json_path)?;
        let mut existing: CatalogManifestPayload = serde_json::from_str(&existing_raw)?;
        existing.manifest_version = existing.manifest_version.saturating_add(1);
        if !opts.skip_catalog_pack {
            if let Some(entry) = catalog_manifest_entry.clone() {
                existing.catalog_db = entry;
            }
        }
        existing
            .books
            .retain(|b| !(b.book_id == opts.book_id && b.edition_id == opts.edition_id));
        existing.books.push(book_entry);
        existing
            .books
            .sort_by(|a, b| (&a.book_id, &a.edition_id).cmp(&(&b.book_id, &b.edition_id)));
        existing
    } else {
        CatalogManifestPayload {
            manifest_version: 1,
            catalog_db: catalog_manifest_entry.expect("catalog entry initialized"),
            books: vec![book_entry],
        }
    };

    let manifest_signed = match (&opts.signing_key_file, &opts.key_id) {
        (Some(key_file), Some(kid)) => {
            validate_identifier("key_id", kid)?;
            let sk = load_signing_key_from_hex_file(key_file)?;
            let now = current_unix_seconds();
            let valid_secs = (opts.valid_days.max(1) as i64) * 86_400;
            let (canonical_json, env) =
                build_and_sign_manifest(&sk, kid, now, now + valid_secs, &payload)?;
            atomic_write(&manifest_json_path, &canonical_json)?;
            atomic_write(&manifest_sig_path, serde_json::to_string_pretty(&env)?)?;

            // Self-verify immediately after writing.
            let mut trust = HashMap::new();
            trust.insert(kid.clone(), sk.verifying_key());
            let val: serde_json::Value = serde_json::from_str(&canonical_json)?;
            verify_manifest(
                &val,
                &env,
                &trust,
                &HashSet::new(),
                now,
                payload.manifest_version.saturating_sub(1),
            )?;
            true
        }
        (None, None) => {
            // Write unsigned draft payload deterministically when no offline signing key is supplied.
            payload.books.sort_by(|a, b| {
                (&a.book_id, &a.edition_id).cmp(&(&b.book_id, &b.edition_id))
            });
            atomic_write(&manifest_json_path, serde_json::to_string_pretty(&payload)?)?;
            if manifest_sig_path.exists() { fs::remove_file(&manifest_sig_path)?; }
            false
        }
        _ => {
            return Err(
                "both --signing-key-file and --key-id must be provided together to sign the manifest"
                    .into(),
            );
        }
    };

    Ok(IngestSummary {
        book_id: opts.book_id.clone(),
        edition_id: opts.edition_id.clone(),
        version: opts.version,
        db_path,
        zst_path,
        db_sha256: packed.db_sha256,
        zst_sha256: packed.zst_sha256,
        catalog_db_path,
        catalog_zst_path,
        catalog_db_sha256,
        catalog_zst_sha256,
        pdf_path: out_pdf_path,
        pdf_sha256: out_pdf_sha256,
        pdf_size_bytes: out_pdf_size,
        pdf_page_count: out_pdf_pages,
        cover_path: out_cover_path,
        cover_sha256: out_cover_sha256,
        cover_size_bytes: out_cover_size,
        // Footnotes are indexed separately and reported via footnotes_stored.
        passages_indexed: passage_docs.iter().filter(|doc| !doc.is_footnote).count(),
        footnotes_stored,
        dictionary_entries_indexed: dict_docs.len(),
        is_print_verified,
        manifest_version: payload.manifest_version,
        manifest_signed,
    })
}

/// Pack `<output_dir>/catalog/catalog.db` once at the end of a batch, update
/// `manifests/catalog-v1.json`'s `catalog_db` metadata, and optionally sign it.
pub fn finalize_catalog_bundle(
    output_dir: &Path,
    zstd_level: i32,
    signing_key_file: Option<&Path>,
    key_id: Option<&str>,
    valid_days: u64,
) -> Result<IngestSummary, Box<dyn std::error::Error>> {
    let index_dir = output_dir.join("tantivy_index/passages");
    if index_dir.join("meta.json").is_file() {
        let index = PassageSearchIndex::open_existing(&index_dir)?;
        let (before, after) = index.compact_segments()?;
        eprintln!("[TANTIVY] passage segments: {before} -> {after}");
    }
    let artifacts = pack_catalog_db(output_dir, zstd_level)?;
    let manifests_dir = output_dir.join("manifests");
    fs::create_dir_all(&manifests_dir)?;
    let manifest_json_path = manifests_dir.join("catalog-v1.json");
    let manifest_sig_path = manifests_dir.join("catalog-v1.sig");

    let mut payload = if manifest_json_path.exists() {
        let raw = fs::read_to_string(&manifest_json_path)?;
        let mut existing: CatalogManifestPayload = serde_json::from_str(&raw)?;
        existing.manifest_version = existing.manifest_version.saturating_add(1);
        existing.catalog_db = artifacts.manifest_entry.clone();
        existing
    } else {
        CatalogManifestPayload {
            manifest_version: 1,
            catalog_db: artifacts.manifest_entry.clone(),
            books: Vec::new(),
        }
    };

    payload
        .books
        .sort_by(|a, b| (&a.book_id, &a.edition_id).cmp(&(&b.book_id, &b.edition_id)));

    let manifest_signed = match (signing_key_file, key_id) {
        (Some(key_file), Some(kid)) => {
            validate_identifier("key_id", kid)?;
            let sk = load_signing_key_from_hex_file(key_file)?;
            let now = current_unix_seconds();
            let valid_secs = (valid_days.max(1) as i64) * 86_400;
            let (canonical_json, env) =
                build_and_sign_manifest(&sk, kid, now, now + valid_secs, &payload)?;
            atomic_write(&manifest_json_path, &canonical_json)?;
            atomic_write(&manifest_sig_path, serde_json::to_string_pretty(&env)?)?;
            true
        }
        (None, None) => {
            atomic_write(&manifest_json_path, serde_json::to_string_pretty(&payload)?)?;
            if manifest_sig_path.exists() { fs::remove_file(&manifest_sig_path)?; }
            false
        }
        _ => {
            return Err(
                "both --signing-key-file and --key-id must be provided together to sign the manifest"
                    .into(),
            );
        }
    };

    Ok(IngestSummary {
        book_id: String::new(),
        edition_id: String::new(),
        version: 0,
        db_path: PathBuf::new(),
        zst_path: PathBuf::new(),
        db_sha256: String::new(),
        zst_sha256: String::new(),
        catalog_db_path: artifacts.db_path,
        catalog_zst_path: artifacts.zst_path,
        catalog_db_sha256: artifacts.packed.db_sha256,
        catalog_zst_sha256: artifacts.packed.zst_sha256,
        pdf_path: None,
        pdf_sha256: None,
        pdf_size_bytes: None,
        pdf_page_count: None,
        cover_path: None,
        cover_sha256: None,
        cover_size_bytes: None,
        passages_indexed: 0,
        footnotes_stored: 0,
        dictionary_entries_indexed: 0,
        is_print_verified: false,
        manifest_version: payload.manifest_version,
        manifest_signed,
    })
}

/// Verify a signed `catalog-v1.json` + `catalog-v1.sig` pair against a public-key trust file
/// before promoting artifacts to R2 / production (`O-06`).
pub fn verify_signed_manifest_files(
    manifest_path: &Path,
    sig_path: &Path,
    pubkey_json_path: &Path,
    now_unix: i64,
    highest_verified_version: u64,
    revoked_key_ids: &[String],
) -> Result<VerifiedManifestSummary, Box<dyn std::error::Error>> {
    let manifest_raw = fs::read_to_string(manifest_path)?;
    let sig_raw = fs::read_to_string(sig_path)?;
    let pubkey_raw = fs::read_to_string(pubkey_json_path)?;

    let manifest_val: serde_json::Value = serde_json::from_str(&manifest_raw)?;
    let payload: CatalogManifestPayload = serde_json::from_str(&manifest_raw)?;
    let env: SignatureEnvelope = serde_json::from_str(&sig_raw)?;
    let trust_entry: PublicKeyTrustEntry = serde_json::from_str(&pubkey_raw)?;

    let pub_bytes = hex::decode(trust_entry.public_key_hex.trim())?;
    if pub_bytes.len() != 32 {
        return Err("public_key_hex must decode to 32 bytes".into());
    }
    let mut pk_arr = [0u8; 32];
    pk_arr.copy_from_slice(&pub_bytes);
    let vk = VerifyingKey::from_bytes(&pk_arr)?;

    let mut trust = HashMap::new();
    trust.insert(trust_entry.key_id, vk);
    let revoked: HashSet<String> = revoked_key_ids.iter().cloned().collect();

    verify_manifest(
        &manifest_val,
        &env,
        &trust,
        &revoked,
        now_unix,
        highest_verified_version,
    )?;

    Ok(VerifiedManifestSummary {
        key_id: env.key_id,
        manifest_version: env.manifest_version,
        book_count: payload.books.len(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{validate_catalog_db, CATALOG_DB_ZST_URL};
    use tantivy_index::normalizer::SearchMode;
    use tantivy_index::SearchQueryRequest;

    fn unique_temp_dir(prefix: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("mk_{prefix}_{}_{nanos}", std::process::id()))
    }

    #[test]
    fn step4_c05_amd02_requires_all_provenance_fields() {
        assert!(!resolve_amd02_print_verified(
            false,
            Some("Ed 1"),
            Some("pub-1"),
            Some("abc123"),
            Some("ev-1"),
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
        ));
        assert!(!resolve_amd02_print_verified(
            true,
            None,
            Some("pub-1"),
            Some("abc123"),
            Some("ev-1"),
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
        ));
        assert!(!resolve_amd02_print_verified(
            true,
            Some("Ed 1"),
            Some("   "),
            Some("abc123"),
            Some("ev-1"),
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
        ));
        assert!(!resolve_amd02_print_verified(
            true,
            Some("Ed 1"),
            Some("pub-1"),
            None,
            Some("ev-1"),
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
        ));
        // Missing parity evidence fails closed under tightened AMD-02
        assert!(!resolve_amd02_print_verified(
            true,
            Some("Ed 1"),
            Some("pub-1"),
            Some("deadbeef01234567"),
            None,
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
        ));
        assert!(resolve_amd02_print_verified(
            true,
            Some("دار الاشاعت ۱۴۰۴ھ"),
            Some("pub-darul-ishaat"),
            Some("deadbeef01234567"),
            Some("ev-parity-001"),
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
        ));
    }

    #[test]
    fn step4_c05_ingest_builds_verified_db_zst_tantivy_and_signed_manifest() {
        let root = unique_temp_dir("ingest_e2e");
        let keys_dir = root.join("keys");
        let out_dir = root.join("data");
        fs::create_dir_all(&root).unwrap();

        let seed_hex = "11223344556677889900aabbccddeeff11223344556677889900aabbccddeeff";
        let kp = generate_offline_keypair("prod-2026-01", &keys_dir, Some(seed_hex)).unwrap();
        assert!(kp.private_key_path.exists());
        assert!(kp.public_key_path.exists());

        let export_path = root.join("book_export.json");
        let export = AuthorizedBookExport {
            title: "تفسیر نمونہ اردو".to_string(),
            language: "ur".to_string(),
            rtl_script: Some("arab-ur".to_string()),
            author_id: "auth-ur-1".to_string(),
            author_name_ar: None,
            author_name_ur: Some("مولانا نمونہ".to_string()),
            author_name_en: None,
            category_id: "cat-tafsir".to_string(),
            category_name_ar: Some("التفسير".to_string()),
            category_name_ur: Some("تفسیر".to_string()),
            category_name_en: Some("Tafsir".to_string()),
            century_hijri: 14,
            book_format: Some("unicode".to_string()),
            is_dictionary: false,
            rights_status: "authorized_partner".to_string(),
            claimed_print_verified: true,
            text_provenance_level: Some("LEVEL_1_PRINT_VERIFIED_PROOFREAD".to_string()),
            print_parity_status: Some("VERIFIED".to_string()),
            print_parity_evidence_ref: Some("ev-parity-tafsir-001".to_string()),
            print_parity_coverage: Some("FULL_EDITION".to_string()),
            print_parity_verified_at_utc: Some("2026-01-15T12:00:00Z".to_string()),
            edition_label: Some("طبع اول ۱۴۴۶ھ".to_string()),
            publisher_id: Some("pub-kabeer".to_string()),
            publisher_name: Some("مکتبۃ الکبیر".to_string()),
            source_library: Some("authorized_export".to_string()),
            source_record_id: Some("rec-101".to_string()),
            source_hash: Some(
                "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef".to_string(),
            ),
            toc_nodes: vec![ExportTocNode {
                node_id: "toc-1".to_string(),
                parent_id: None,
                title: "مقدمہ".to_string(),
                start_passage_id: Some("p-1".to_string()),
                pdf_page_no: None,
                sort_order: 1,
            }],
            passages: vec![
                ExportPassage {
                    passage_id: "p-1".to_string(),
                    seq_no: 1,
                    toc_node_id: Some("toc-1".to_string()),
                    volume_no: Some(1),
                    printed_page_no: Some(15),
                    pdf_page_no: None,
                    raw_markup: "گھر میں علم کی روشنی <urref>حوالہ ص ۱۵</urref>".to_string(),
                },
                ExportPassage {
                    passage_id: "p-2".to_string(),
                    seq_no: 2,
                    toc_node_id: Some("toc-1".to_string()),
                    volume_no: Some(1),
                    printed_page_no: Some(16),
                    pdf_page_no: None,
                    raw_markup: "گر اور گھر دونوں الگ الفاظ ہیں".to_string(),
                },
            ],
            dictionary_entries: vec![],
        };
        fs::write(&export_path, serde_json::to_string_pretty(&export).unwrap()).unwrap();

        let summary = ingest_authorized_export(&IngestOptions {
            input_path: export_path,
            book_id: "tafsir-ur-001".to_string(),
            edition_id: "ed-print-1".to_string(),
            version: 1,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path.clone()),
            key_id: Some("prod-2026-01".to_string()),
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();

        assert!(summary.is_print_verified);
        assert!(summary.manifest_signed);
        assert_eq!(summary.manifest_version, 1);
        assert_eq!(summary.passages_indexed, 2);
        assert_eq!(summary.footnotes_stored, 1);
        assert!(summary
            .zst_path
            .ends_with(Path::new("books/tafsir-ur-001/ed-print-1/v1/book.db.zst")));
        assert!(summary.catalog_db_path.ends_with(Path::new("catalog/catalog.db")));
        assert!(summary
            .catalog_zst_path
            .ends_with(Path::new("catalog/catalog.db.zst")));
        assert!(summary.catalog_db_path.exists());
        assert!(summary.catalog_zst_path.exists());

        // Verify catalog.db schema, FKs, and populated rows.
        let cat_conn = Connection::open(&summary.catalog_db_path).unwrap();
        validate_catalog_db(&cat_conn).unwrap();
        let (author_ur, cat_ur, parity_status, verified_flag): (
            Option<String>,
            Option<String>,
            String,
            i64,
        ) = cat_conn
            .query_row(
                "SELECT a.name_ur, c.name_ur, b.print_parity_status, b.is_print_verified
                 FROM books b
                 JOIN categories c ON c.category_id = b.category_id
                 JOIN book_authors ba ON ba.book_id = b.book_id AND ba.edition_id = b.edition_id
                 JOIN authors a ON a.author_id = ba.author_id
                 WHERE b.book_id = 'tafsir-ur-001' AND b.edition_id = 'ed-print-1'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .unwrap();
        assert_eq!(author_ur.as_deref(), Some("مولانا نمونہ"));
        assert_eq!(cat_ur.as_deref(), Some("تفسیر"));
        assert_eq!(parity_status, "VERIFIED");
        assert_eq!(verified_flag, 1);

        // Verify manifest catalog_db descriptor points to catalog/catalog.db.zst with exact hashes.
        let manifest_raw = fs::read_to_string(out_dir.join("manifests/catalog-v1.json")).unwrap();
        let manifest_payload: CatalogManifestPayload = serde_json::from_str(&manifest_raw).unwrap();
        assert_eq!(manifest_payload.catalog_db.url, CATALOG_DB_ZST_URL);
        assert_eq!(
            manifest_payload.catalog_db.sha256_raw,
            summary.catalog_db_sha256
        );
        assert_eq!(
            manifest_payload.catalog_db.sha256_zst,
            summary.catalog_zst_sha256
        );

        // Verify Tantivy index honors Urdu ہ vs ھ distinction.
        let idx = PassageSearchIndex::open_existing(&out_dir.join("tantivy_index/passages"))
            .unwrap();
        let broad_gar = idx
            .search(&SearchQueryRequest {
                query: "گر".to_string(),
                mode: SearchMode::Broad,
                book_ids_filter: vec![],
                print_verified_only: true,
                limit: 10,
                ..SearchQueryRequest::default()
            })
            .unwrap();
        assert_eq!(broad_gar.len(), 1);
        assert_eq!(broad_gar[0].passage_id, "p-2");
        let notes = idx.search_with_total(&SearchQueryRequest {
            query: "حوالہ".into(), mode: SearchMode::Broad,
            text_scope: tantivy_index::TextScope::Footnotes,
            ..SearchQueryRequest::default()
        }).unwrap();
        assert_eq!(notes.total_hits, 1);
        assert_eq!(notes.hits[0].passage_id, "p-1");
        assert_eq!(notes.hits[0].footnote_id.as_deref(), Some("p-1-fn-1"));
        assert!(notes.hits[0].is_footnote);
        // Footnote text is searchable in All, but never in Main.
        let all_notes = idx.search_with_total(&SearchQueryRequest {
            query: "حوالہ".into(), mode: SearchMode::Broad,
            text_scope: tantivy_index::TextScope::All,
            ..SearchQueryRequest::default()
        }).unwrap();
        assert_eq!(all_notes.total_hits, 1);
        assert!(all_notes.hits[0].is_footnote);
        let main_only = idx.search_with_total(&SearchQueryRequest {
            query: "حوالہ".into(), mode: SearchMode::Broad,
            text_scope: tantivy_index::TextScope::Main,
            ..SearchQueryRequest::default()
        }).unwrap();
        assert_eq!(main_only.total_hits, 0);
        assert!(main_only.hits.is_empty());


        // Verify signed manifest via verify_signed_manifest_files.
        let verified = verify_signed_manifest_files(
            &out_dir.join("manifests/catalog-v1.json"),
            &out_dir.join("manifests/catalog-v1.sig"),
            &kp.public_key_path,
            current_unix_seconds(),
            0,
            &[],
        )
        .unwrap();
        assert_eq!(verified.key_id, "prod-2026-01");
        assert_eq!(verified.manifest_version, 1);
        assert_eq!(verified.book_count, 1);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn mkb102_incremental_ingest_preserves_prior_books_and_fails_closed() {
        let root = unique_temp_dir("mkb102_incremental");
        let keys_dir = root.join("keys");
        let out_dir = root.join("data");
        fs::create_dir_all(&root).unwrap();

        let seed_hex = "22334455667788990011aabbccddeeff22334455667788990011aabbccddeeff";
        let kp = generate_offline_keypair("prod-inc-01", &keys_dir, Some(seed_hex)).unwrap();

        // Book 1: verified parity + localized names
        let export1_path = root.join("book1.json");
        let export1 = AuthorizedBookExport {
            title: "کتاب اول".to_string(),
            language: "ur".to_string(),
            rtl_script: None,
            author_id: "auth-1".to_string(),
            author_name_ar: None,
            author_name_ur: Some("مصنف اول".to_string()),
            author_name_en: None,
            category_id: "cat-fiqh".to_string(),
            category_name_ar: None,
            category_name_ur: Some("فقہ".to_string()),
            category_name_en: None,
            century_hijri: 13,
            book_format: None,
            is_dictionary: false,
            rights_status: "public_domain".to_string(),
            claimed_print_verified: true,
            text_provenance_level: Some("LEVEL_1_PRINT_VERIFIED_PROOFREAD".to_string()),
            print_parity_status: Some("VERIFIED".to_string()),
            print_parity_evidence_ref: Some("ev-parity-book1".to_string()),
            print_parity_coverage: Some("FULL_EDITION".to_string()),
            print_parity_verified_at_utc: Some("2026-02-01T10:00:00Z".to_string()),
            edition_label: Some("طبع اول".to_string()),
            publisher_id: Some("pub-1".to_string()),
            publisher_name: Some("ناشر اول".to_string()),
            source_library: Some("authorized_export".to_string()),
            source_record_id: Some("rec-1".to_string()),
            source_hash: Some(
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa".to_string(),
            ),
            toc_nodes: vec![],
            passages: vec![ExportPassage {
                passage_id: "b1-p1".to_string(),
                seq_no: 1,
                toc_node_id: None,
                volume_no: Some(2),
                printed_page_no: Some(42),
                pdf_page_no: None,
                raw_markup: "متن اول".to_string(),
            }],
            dictionary_entries: vec![],
        };
        fs::write(&export1_path, serde_json::to_string(&export1).unwrap()).unwrap();

        let s1 = ingest_authorized_export(&IngestOptions {
            input_path: export1_path,
            book_id: "book-one".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path.clone()),
            key_id: Some("prod-inc-01".to_string()),
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();
        assert!(s1.is_print_verified);

        // Book 2: minimal metadata + claimed_print_verified=true WITHOUT parity evidence -> must fail closed, no fabricated names
        let export2_path = root.join("book2.json");
        let export2 = AuthorizedBookExport {
            title: "كتاب ثان".to_string(),
            language: "ar".to_string(),
            rtl_script: None,
            author_id: "auth-2".to_string(),
            author_name_ar: None,
            author_name_ur: None,
            author_name_en: None,
            category_id: "cat-unlabeled".to_string(),
            category_name_ar: None,
            category_name_ur: None,
            category_name_en: None,
            century_hijri: 0,
            book_format: None,
            is_dictionary: false,
            rights_status: "open_license".to_string(),
            claimed_print_verified: true,
            text_provenance_level: None,
            print_parity_status: None,
            print_parity_evidence_ref: None,
            print_parity_coverage: None,
            print_parity_verified_at_utc: None,
            edition_label: Some("الطبعة الثانية".to_string()),
            publisher_id: Some("pub-2".to_string()),
            publisher_name: None,
            source_library: None,
            source_record_id: None,
            source_hash: None,
            toc_nodes: vec![],
            passages: vec![ExportPassage {
                passage_id: "b2-p1".to_string(),
                seq_no: 1,
                toc_node_id: None,
                volume_no: Some(1),
                printed_page_no: Some(10),
                pdf_page_no: None,
                raw_markup: "متن ثان".to_string(),
            }],
            dictionary_entries: vec![],
        };
        fs::write(&export2_path, serde_json::to_string(&export2).unwrap()).unwrap();

        let s2 = ingest_authorized_export(&IngestOptions {
            input_path: export2_path,
            book_id: "book-two".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path.clone()),
            key_id: Some("prod-inc-01".to_string()),
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();
        assert!(!s2.is_print_verified);
        assert_eq!(s2.manifest_version, 2);
        assert_ne!(s1.catalog_db_sha256, s2.catalog_db_sha256);

        // Both books must exist in catalog/catalog.db with zero fabricated fields on Book 2.
        let conn = Connection::open(out_dir.join("catalog/catalog.db")).unwrap();
        validate_catalog_db(&conn).unwrap();
        let total_books: i64 = conn
            .query_row("SELECT COUNT(*) FROM books", [], |r| r.get(0))
            .unwrap();
        assert_eq!(total_books, 2);

        let (b2_author_ar, b2_cat_ar, b2_source_hash, b2_parity, b2_verified): (
            Option<String>,
            Option<String>,
            Option<String>,
            String,
            i64,
        ) = conn
            .query_row(
                "SELECT a.name_ar, c.name_ar, b.source_hash, b.print_parity_status, b.is_print_verified
                 FROM books b
                 JOIN categories c ON c.category_id = b.category_id
                 JOIN book_authors ba ON ba.book_id = b.book_id AND ba.edition_id = b.edition_id
                 JOIN authors a ON a.author_id = ba.author_id
                 WHERE b.book_id = 'book-two' AND b.edition_id = 'ed-1'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
            )
            .unwrap();
        assert!(b2_author_ar.is_none());
        assert!(b2_cat_ar.is_none());
        assert!(b2_source_hash.is_none());
        assert_eq!(b2_parity, "NOT_VERIFIED");
        assert_eq!(b2_verified, 0);

        // Manifest v2 catalog_db must reflect updated catalog.db.zst hashes & pass Ed25519 check.
        let manifest_raw = fs::read_to_string(out_dir.join("manifests/catalog-v1.json")).unwrap();
        let manifest: CatalogManifestPayload = serde_json::from_str(&manifest_raw).unwrap();
        assert_eq!(manifest.catalog_db.url, CATALOG_DB_ZST_URL);
        assert_eq!(manifest.catalog_db.sha256_raw, s2.catalog_db_sha256);
        assert_eq!(manifest.catalog_db.sha256_zst, s2.catalog_zst_sha256);
        assert_eq!(manifest.books.len(), 2);

        let verified = verify_signed_manifest_files(
            &out_dir.join("manifests/catalog-v1.json"),
            &out_dir.join("manifests/catalog-v1.sig"),
            &kp.public_key_path,
            current_unix_seconds(),
            1,
            &[],
        )
        .unwrap();
        assert_eq!(verified.manifest_version, 2);
        assert_eq!(verified.book_count, 2);

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn mkb102_reingest_author_change_and_unclaimed_parity_fail_closed() {
        let root = unique_temp_dir("mkb102_reingest_hardening");
        let keys_dir = root.join("keys");
        let out_dir = root.join("data");
        fs::create_dir_all(&root).unwrap();

        let seed_hex = "33445566778899001122aabbccddeeff33445566778899001122aabbccddeeff";
        let kp = generate_offline_keypair("prod-hard-01", &keys_dir, Some(seed_hex)).unwrap();

        // 1. Ingest book-1 with claimed_print_verified=false BUT full VERIFIED parity provenance -> MUST fail closed.
        let b1_v1_path = root.join("b1_v1.json");
        let b1_v1 = AuthorizedBookExport {
            title: "کتابِ تصحیح".to_string(),
            language: "ur".to_string(),
            rtl_script: None,
            author_id: "auth-initial".to_string(),
            author_name_ar: None,
            author_name_ur: Some("ابتدائی مصنف".to_string()),
            author_name_en: None,
            category_id: "cat-hadith".to_string(),
            category_name_ar: None,
            category_name_ur: Some("حدیث".to_string()),
            category_name_en: None,
            century_hijri: 14,
            book_format: None,
            is_dictionary: false,
            rights_status: "public_domain".to_string(),
            claimed_print_verified: false,
            text_provenance_level: Some("LEVEL_1_PRINT_VERIFIED_PROOFREAD".to_string()),
            print_parity_status: Some("VERIFIED".to_string()),
            print_parity_evidence_ref: Some("ev-unclaimed-01".to_string()),
            print_parity_coverage: Some("FULL_EDITION".to_string()),
            print_parity_verified_at_utc: Some("2026-04-01T12:00:00Z".to_string()),
            edition_label: Some("طبع اول".to_string()),
            publisher_id: Some("pub-1".to_string()),
            publisher_name: Some("ناشر".to_string()),
            source_library: Some("authorized_export".to_string()),
            source_record_id: Some("rec-h1".to_string()),
            source_hash: Some("11".repeat(32)),
            toc_nodes: vec![],
            passages: vec![ExportPassage {
                passage_id: "h1-p1".to_string(),
                seq_no: 1,
                toc_node_id: None,
                volume_no: Some(1),
                printed_page_no: Some(1),
                pdf_page_no: None,
                raw_markup: "متن".to_string(),
            }],
            dictionary_entries: vec![],
        };
        fs::write(&b1_v1_path, serde_json::to_string(&b1_v1).unwrap()).unwrap();

        let s1 = ingest_authorized_export(&IngestOptions {
            input_path: b1_v1_path,
            book_id: "book-hard-1".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path.clone()),
            key_id: Some("prod-hard-01".to_string()),
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();
        assert!(!s1.is_print_verified);

        // 2. Ingest an independent second book to verify multi-book preservation.
        let b2_path = root.join("b2.json");
        let mut b2 = b1_v1.clone();
        b2.title = "دوسری کتاب".to_string();
        b2.author_id = "auth-keep".to_string();
        b2.author_name_ur = Some("محفوظ مصنف".to_string());
        fs::write(&b2_path, serde_json::to_string(&b2).unwrap()).unwrap();

        ingest_authorized_export(&IngestOptions {
            input_path: b2_path,
            book_id: "book-hard-2".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path.clone()),
            key_id: Some("prod-hard-01".to_string()),
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();

        // 3. Re-ingest book-hard-1/ed-1 with corrected author_id = "auth-corrected".
        let b1_v2_path = root.join("b1_v2.json");
        let mut b1_v2 = b1_v1;
        b1_v2.author_id = "auth-corrected".to_string();
        b1_v2.author_name_ur = Some("درست مصنف".to_string());
        fs::write(&b1_v2_path, serde_json::to_string(&b1_v2).unwrap()).unwrap();

        let s3 = ingest_authorized_export(&IngestOptions {
            input_path: b1_v2_path,
            book_id: "book-hard-1".to_string(),
            edition_id: "ed-1".to_string(),
            version: 2,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path.clone()),
            key_id: Some("prod-hard-01".to_string()),
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();
        assert!(!s3.is_print_verified);
        assert_eq!(s3.manifest_version, 3);

        // Verify catalog.db: book-hard-1 has ONLY auth-corrected, is_print_verified=0, NOT_VERIFIED; book-hard-2 untouched.
        let conn = Connection::open(out_dir.join("catalog/catalog.db")).unwrap();
        validate_catalog_db(&conn).unwrap();

        let (verified_flag, parity_status): (i64, String) = conn
            .query_row(
                "SELECT is_print_verified, print_parity_status FROM books WHERE book_id = 'book-hard-1' AND edition_id = 'ed-1'",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(verified_flag, 0);
        assert_eq!(parity_status, "NOT_VERIFIED");

        let mut stmt = conn
            .prepare(
                "SELECT author_id FROM book_authors WHERE book_id = 'book-hard-1' AND edition_id = 'ed-1' AND role = 'author'",
            )
            .unwrap();
        let authors: Vec<String> = stmt
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<Result<Vec<_>, _>>()
            .unwrap();
        assert_eq!(authors, vec!["auth-corrected".to_string()]);

        let b2_author: String = conn
            .query_row(
                "SELECT author_id FROM book_authors WHERE book_id = 'book-hard-2' AND edition_id = 'ed-1' AND role = 'author'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(b2_author, "auth-keep");

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn step4_c05_ingest_rejects_restricted_rights_and_invalid_ids() {
        let root = unique_temp_dir("ingest_reject");
        fs::create_dir_all(&root).unwrap();
        let export_path = root.join("restricted.json");
        let export = AuthorizedBookExport {
            title: "Restricted Book".to_string(),
            language: "ur".to_string(),
            rtl_script: None,
            author_id: "a1".to_string(),
            author_name_ar: None,
            author_name_ur: None,
            author_name_en: None,
            category_id: "c1".to_string(),
            category_name_ar: None,
            category_name_ur: None,
            category_name_en: None,
            century_hijri: 14,
            book_format: None,
            is_dictionary: false,
            rights_status: "restricted_hidden".to_string(),
            claimed_print_verified: false,
            text_provenance_level: None,
            print_parity_status: None,
            print_parity_evidence_ref: None,
            print_parity_coverage: None,
            print_parity_verified_at_utc: None,
            edition_label: None,
            publisher_id: None,
            publisher_name: None,
            source_library: None,
            source_record_id: None,
            source_hash: None,
            toc_nodes: vec![],
            passages: vec![ExportPassage {
                passage_id: "p1".to_string(),
                seq_no: 1,
                toc_node_id: None,
                volume_no: Some(1),
                printed_page_no: Some(1),
                pdf_page_no: None,
                raw_markup: "متن".to_string(),
            }],
            dictionary_entries: vec![],
        };
        fs::write(&export_path, serde_json::to_string(&export).unwrap()).unwrap();

        let err = ingest_authorized_export(&IngestOptions {
            input_path: export_path.clone(),
            book_id: "valid-book".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: root.join("out"),
            pdf_path: None,
            cover_path: None,
            signing_key_file: None,
            key_id: None,
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap_err();
        assert!(err.to_string().contains("rights_status"));

        let bad_id_err = ingest_authorized_export(&IngestOptions {
            input_path: export_path,
            book_id: "../escape".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: root.join("out"),
            pdf_path: None,
            cover_path: None,
            signing_key_file: None,
            key_id: None,
            valid_days: 30,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap_err();
        assert!(bad_id_err.to_string().contains("invalid characters"));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn step4_o06_verify_manifest_enforces_anti_rollback_and_revocation() {
        let root = unique_temp_dir("verify_o06");
        let keys_dir = root.join("keys");
        let out_dir = root.join("data");
        fs::create_dir_all(&root).unwrap();

        let seed_hex = "aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899";
        let kp = generate_offline_keypair("prod-rot-01", &keys_dir, Some(seed_hex)).unwrap();

        let export_path = root.join("book.json");
        let export = AuthorizedBookExport {
            title: "کتابِ علم".to_string(),
            language: "ur".to_string(),
            rtl_script: None,
            author_id: "a1".to_string(),
            author_name_ar: None,
            author_name_ur: None,
            author_name_en: None,
            category_id: "c1".to_string(),
            category_name_ar: None,
            category_name_ur: None,
            category_name_en: None,
            century_hijri: 14,
            book_format: None,
            is_dictionary: false,
            rights_status: "public_domain".to_string(),
            claimed_print_verified: false,
            text_provenance_level: None,
            print_parity_status: None,
            print_parity_evidence_ref: None,
            print_parity_coverage: None,
            print_parity_verified_at_utc: None,
            edition_label: None,
            publisher_id: None,
            publisher_name: None,
            source_library: None,
            source_record_id: None,
            source_hash: None,
            toc_nodes: vec![],
            passages: vec![ExportPassage {
                passage_id: "p1".to_string(),
                seq_no: 1,
                toc_node_id: None,
                volume_no: Some(1),
                printed_page_no: Some(1),
                pdf_page_no: None,
                raw_markup: "علم نور ہے".to_string(),
            }],
            dictionary_entries: vec![],
        };
        fs::write(&export_path, serde_json::to_string(&export).unwrap()).unwrap();

        ingest_authorized_export(&IngestOptions {
            input_path: export_path,
            book_id: "ilm-001".to_string(),
            edition_id: "ed-1".to_string(),
            version: 1,
            output_dir: out_dir.clone(),
            pdf_path: None,
            cover_path: None,
            signing_key_file: Some(kp.private_key_path),
            key_id: Some("prod-rot-01".to_string()),
            valid_days: 7,
            zstd_level: 3,
            skip_catalog_pack: false,
        })
        .unwrap();

        let manifest_path = out_dir.join("manifests/catalog-v1.json");
        let sig_path = out_dir.join("manifests/catalog-v1.sig");
        let now = current_unix_seconds();

        // Equal version must fail strict monotonic anti-rollback.
        assert!(verify_signed_manifest_files(
            &manifest_path,
            &sig_path,
            &kp.public_key_path,
            now,
            1,
            &[],
        )
        .is_err());

        // Revoked key_id must fail closed.
        assert!(verify_signed_manifest_files(
            &manifest_path,
            &sig_path,
            &kp.public_key_path,
            now,
            0,
            &["prod-rot-01".to_string()],
        )
        .is_err());

        // Expired timestamp (after 7 days) must fail closed.
        assert!(verify_signed_manifest_files(
            &manifest_path,
            &sig_path,
            &kp.public_key_path,
            now + 8 * 86_400,
            0,
            &[],
        )
        .is_err());

        let _ = fs::remove_dir_all(&root);
    }
}
