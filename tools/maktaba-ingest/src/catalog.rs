use crate::manifest::DbArtifactEntry;
use crate::packer::{pack_book_db, PackedArtifact};
use crypto_jcs::sha256_hex;
use rusqlite::{params, Connection};
use std::fs;
use std::path::{Path, PathBuf};

/// Authoritative catalog schema DDL embedded directly from `schemas/sqlite/001_catalog.sql`.
pub const CATALOG_SCHEMA_SQL: &str = include_str!("../../../schemas/sqlite/001_catalog.sql");

/// Canonical compressed catalog artifact object key referenced by `manifests/catalog-v1.json`.
pub const CATALOG_DB_ZST_URL: &str = "catalog/catalog.db.zst";

/// Resolved, fail-closed AMD-02 / MKB-83 print-parity state for a single edition.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ResolvedParityState {
    pub is_print_verified: bool,
    pub text_provenance_level: String,
    pub print_parity_status: String,
    pub print_parity_evidence_ref: Option<String>,
    pub print_parity_coverage: String,
    pub print_parity_verified_at_utc: Option<String>,
}

/// Verified metadata payload for upserting one book edition into `catalog/catalog.db`.
#[derive(Debug, Clone)]
pub struct CatalogBookInput {
    pub book_id: String,
    pub edition_id: String,
    pub version: u32,
    pub category_id: String,
    pub category_name_ar: Option<String>,
    pub category_name_ur: Option<String>,
    pub category_name_en: Option<String>,
    pub author_id: String,
    pub author_name_ar: Option<String>,
    pub author_name_ur: Option<String>,
    pub author_name_en: Option<String>,
    pub author_century_hijri: Option<i64>,
    pub publisher_id: Option<String>,
    pub publisher_name_ar: Option<String>,
    pub publisher_name_ur: Option<String>,
    pub publisher_name_en: Option<String>,
    pub title_ar: Option<String>,
    pub title_ur: Option<String>,
    pub title_en: Option<String>,
    pub language: String,
    pub rtl_script: String,
    pub book_format: String,
    pub is_dictionary: bool,
    pub edition_label: Option<String>,
    pub volume_count: i64,
    pub page_count: Option<i64>,
    pub db_compressed_bytes: u64,
    pub db_uncompressed_bytes: u64,
    pub db_zst_sha256: String,
    pub db_sha256: String,
    pub source_library: String,
    pub source_hash: Option<String>,
    pub rights_status: String,
    pub parity: ResolvedParityState,
}

#[derive(Debug, Clone)]
pub struct BuiltCatalogArtifacts {
    pub db_path: PathBuf,
    pub zst_path: PathBuf,
    pub packed: PackedArtifact,
    pub manifest_entry: DbArtifactEntry,
}

fn non_empty_trimmed(opt: Option<&str>) -> Option<String> {
    opt.map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
}

/// Validates strict UTC timestamp grammar required by `001_catalog.sql`:
/// `YYYY-MM-DDTHH:MM:SSZ`.
pub fn is_valid_utc_timestamp(value: &str) -> bool {
    let bytes = value.as_bytes();
    if bytes.len() != 20 {
        return false;
    }
    let digit_positions = [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18];
    digit_positions.iter().all(|&i| bytes[i].is_ascii_digit())
        && bytes[4] == b'-'
        && bytes[7] == b'-'
        && bytes[10] == b'T'
        && bytes[13] == b':'
        && bytes[16] == b':'
        && bytes[19] == b'Z'
}

/// Strict AMD-02 + MKB-83 fail-closed parity resolver.
///
/// `is_print_verified = true` and `print_parity_status = "VERIFIED"` are emitted
/// ONLY when ALL of the following verified provenance fields are present and valid:
/// - `claimed_verified` is true (or `requested_parity_status == Some("VERIFIED")`)
/// - non-empty `edition_label`, `publisher_id`, `source_hash`
/// - non-empty `print_parity_evidence_ref`
/// - valid UTC `print_parity_verified_at_utc` (`YYYY-MM-DDTHH:MM:SSZ`)
/// - `print_parity_coverage` equals `"FULL_EDITION"` or starts with `"FULL_EDITION:"`
#[allow(clippy::too_many_arguments)]
pub fn resolve_amd02_parity_state(
    claimed_verified: bool,
    edition_label: Option<&str>,
    publisher_id: Option<&str>,
    source_hash: Option<&str>,
    requested_parity_status: Option<&str>,
    requested_evidence_ref: Option<&str>,
    requested_coverage: Option<&str>,
    requested_verified_at_utc: Option<&str>,
    requested_provenance_level: Option<&str>,
) -> ResolvedParityState {
    let edition_ok = non_empty_trimmed(edition_label).is_some();
    let publisher_ok = non_empty_trimmed(publisher_id).is_some();
    let source_hash_ok = non_empty_trimmed(source_hash).is_some();
    let evidence_ref = non_empty_trimmed(requested_evidence_ref);
    let coverage = non_empty_trimmed(requested_coverage);
    let verified_at = non_empty_trimmed(requested_verified_at_utc)
        .filter(|ts| is_valid_utc_timestamp(ts));

    let base_provenance = match requested_provenance_level.map(str::trim) {
        Some("LEVEL_3_MACHINE_OCR") => "LEVEL_3_MACHINE_OCR",
        _ => "LEVEL_2_DIGITIZED_UNICODE",
    };

    let status_req = requested_parity_status.map(str::trim);

    // Check full VERIFIED parity path.
    let wants_verified = claimed_verified || status_req == Some("VERIFIED");
    let coverage_is_full = coverage.as_deref().is_some_and(|c| {
        c == "FULL_EDITION" || (c.starts_with("FULL_EDITION:") && !c[13..].trim().is_empty())
    });

    if wants_verified
        && edition_ok
        && publisher_ok
        && source_hash_ok
        && evidence_ref.is_some()
        && verified_at.is_some()
        && coverage_is_full
    {
        let prov = match requested_provenance_level.map(str::trim) {
            Some("LEVEL_1_PRINT_VERIFIED_PROOFREAD") | None => "LEVEL_1_PRINT_VERIFIED_PROOFREAD",
            Some("LEVEL_3_MACHINE_OCR") => "LEVEL_3_MACHINE_OCR",
            _ => "LEVEL_2_DIGITIZED_UNICODE",
        };
        return ResolvedParityState {
            is_print_verified: true,
            text_provenance_level: prov.to_string(),
            print_parity_status: "VERIFIED".to_string(),
            print_parity_evidence_ref: evidence_ref,
            print_parity_coverage: coverage.unwrap_or_else(|| "FULL_EDITION".to_string()),
            print_parity_verified_at_utc: verified_at,
        };
    }

    // Check non-VERIFIED audited states (PARTIAL / MISMATCH) if complete evidence + grammar exist.
    if let (Some(req_status), Some(ev_ref), Some(ts), Some(cov)) =
        (status_req, evidence_ref, verified_at, coverage)
    {
        let valid_partial = req_status == "PARTIAL"
            && cov.starts_with("PARTIAL:")
            && !cov[8..].trim().is_empty();
        let valid_mismatch = req_status == "MISMATCH"
            && cov.starts_with("MISMATCH:")
            && !cov[9..].trim().is_empty();

        if valid_partial || valid_mismatch {
            return ResolvedParityState {
                is_print_verified: false,
                text_provenance_level: base_provenance.to_string(),
                print_parity_status: req_status.to_string(),
                print_parity_evidence_ref: Some(ev_ref),
                print_parity_coverage: cov,
                print_parity_verified_at_utc: Some(ts),
            };
        }
    }

    // Strict fail-closed default.
    ResolvedParityState {
        is_print_verified: false,
        text_provenance_level: base_provenance.to_string(),
        print_parity_status: "NOT_VERIFIED".to_string(),
        print_parity_evidence_ref: None,
        print_parity_coverage: "NONE".to_string(),
        print_parity_verified_at_utc: None,
    }
}

/// Open or initialize `catalog/catalog.db` strictly from `schemas/sqlite/001_catalog.sql`.
pub fn open_or_init_catalog_db(catalog_db_path: &Path) -> Result<Connection, Box<dyn std::error::Error>> {
    if let Some(parent) = catalog_db_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let conn = Connection::open(catalog_db_path)?;
    conn.execute_batch("PRAGMA foreign_keys = ON;")?;
    conn.execute_batch(CATALOG_SCHEMA_SQL)?;
    conn.execute_batch("PRAGMA foreign_keys = ON;")?;
    Ok(conn)
}

/// Incrementally upsert a verified book edition and its normalized entities into `catalog.db`.
/// Uses `ON CONFLICT ... DO UPDATE` exclusively (never `INSERT OR REPLACE`) to preserve
/// previously ingested records and avoid triggering `DELETE` / FK cascades.
pub fn upsert_catalog_book(
    conn: &mut Connection,
    input: &CatalogBookInput,
) -> Result<(), Box<dyn std::error::Error>> {
    conn.execute_batch("PRAGMA foreign_keys = ON;")?;
    let tx = conn.transaction()?;

    // 1. Category (required FK parent for books.category_id)
    tx.execute(
        "INSERT INTO categories (category_id, parent_id, name_ar, name_ur, name_en, sort_order)
         VALUES (?1, NULL, ?2, ?3, ?4, 0)
         ON CONFLICT(category_id) DO UPDATE SET
           name_ar = COALESCE(excluded.name_ar, categories.name_ar),
           name_ur = COALESCE(excluded.name_ur, categories.name_ur),
           name_en = COALESCE(excluded.name_en, categories.name_en)",
        params![
            input.category_id,
            input.category_name_ar,
            input.category_name_ur,
            input.category_name_en,
        ],
    )?;

    // 2. Author (required FK parent for book_authors.author_id)
    let century = input.author_century_hijri.filter(|&c| c > 0);
    tx.execute(
        "INSERT INTO authors (author_id, name_ar, name_ur, name_en, century_hijri)
         VALUES (?1, ?2, ?3, ?4, ?5)
         ON CONFLICT(author_id) DO UPDATE SET
           name_ar       = COALESCE(excluded.name_ar, authors.name_ar),
           name_ur       = COALESCE(excluded.name_ur, authors.name_ur),
           name_en       = COALESCE(excluded.name_en, authors.name_en),
           century_hijri = COALESCE(excluded.century_hijri, authors.century_hijri)",
        params![
            input.author_id,
            input.author_name_ar,
            input.author_name_ur,
            input.author_name_en,
            century,
        ],
    )?;

    // 3. Publisher (optional FK parent for books.publisher_id)
    let publisher_id = non_empty_trimmed(input.publisher_id.as_deref());
    if let Some(ref pub_id) = publisher_id {
        tx.execute(
            "INSERT INTO publishers (publisher_id, name_ar, name_ur, name_en)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT(publisher_id) DO UPDATE SET
               name_ar = COALESCE(excluded.name_ar, publishers.name_ar),
               name_ur = COALESCE(excluded.name_ur, publishers.name_ur),
               name_en = COALESCE(excluded.name_en, publishers.name_en)",
            params![
                pub_id,
                input.publisher_name_ar,
                input.publisher_name_ur,
                input.publisher_name_en,
            ],
        )?;
    }

    // 4. Book edition (composite PK: book_id, edition_id)
    let volume_count = input.volume_count.max(1);
    let page_count = input.page_count.filter(|&p| p >= 1);
    tx.execute(
        "INSERT INTO books (
            book_id, edition_id, version, category_id, publisher_id,
            title_ar, title_ur, title_en, language, rtl_script,
            book_format, has_companion_pdf, is_print_verified,
            text_provenance_level, print_parity_status, print_parity_evidence_ref,
            print_parity_coverage, print_parity_verified_at_utc,
            is_dictionary, edition_label, volume_count, page_count,
            db_compressed_bytes, db_uncompressed_bytes, db_zst_sha256, db_sha256,
            source_library, source_hash, rights_status
         ) VALUES (
            ?1, ?2, ?3, ?4, ?5,
            ?6, ?7, ?8, ?9, ?10,
            ?11, 0, ?12,
            ?13, ?14, ?15,
            ?16, ?17,
            ?18, ?19, ?20, ?21,
            ?22, ?23, ?24, ?25,
            ?26, ?27, ?28
         )
         ON CONFLICT(book_id, edition_id) DO UPDATE SET
            version                      = excluded.version,
            category_id                  = excluded.category_id,
            publisher_id                 = excluded.publisher_id,
            title_ar                     = COALESCE(excluded.title_ar, books.title_ar),
            title_ur                     = COALESCE(excluded.title_ur, books.title_ur),
            title_en                     = COALESCE(excluded.title_en, books.title_en),
            language                     = excluded.language,
            rtl_script                   = excluded.rtl_script,
            book_format                  = excluded.book_format,
            is_print_verified            = excluded.is_print_verified,
            text_provenance_level        = excluded.text_provenance_level,
            print_parity_status          = excluded.print_parity_status,
            print_parity_evidence_ref    = excluded.print_parity_evidence_ref,
            print_parity_coverage        = excluded.print_parity_coverage,
            print_parity_verified_at_utc = excluded.print_parity_verified_at_utc,
            is_dictionary                = excluded.is_dictionary,
            edition_label                = excluded.edition_label,
            volume_count                 = excluded.volume_count,
            page_count                   = excluded.page_count,
            db_compressed_bytes          = excluded.db_compressed_bytes,
            db_uncompressed_bytes        = excluded.db_uncompressed_bytes,
            db_zst_sha256                = excluded.db_zst_sha256,
            db_sha256                    = excluded.db_sha256,
            source_library               = excluded.source_library,
            source_hash                  = excluded.source_hash,
            rights_status                = excluded.rights_status",
        params![
            input.book_id,
            input.edition_id,
            input.version as i64,
            input.category_id,
            publisher_id,
            input.title_ar,
            input.title_ur,
            input.title_en,
            input.language,
            input.rtl_script,
            input.book_format,
            if input.parity.is_print_verified { 1 } else { 0 },
            input.parity.text_provenance_level,
            input.parity.print_parity_status,
            input.parity.print_parity_evidence_ref,
            input.parity.print_parity_coverage,
            input.parity.print_parity_verified_at_utc,
            if input.is_dictionary { 1 } else { 0 },
            input.edition_label,
            volume_count,
            page_count,
            input.db_compressed_bytes as i64,
            input.db_uncompressed_bytes as i64,
            input.db_zst_sha256,
            input.db_sha256,
            input.source_library,
            input.source_hash,
            input.rights_status,
        ],
    )?;

    // 5. Book-Author junction row (composite PK: book_id, edition_id, author_id, role)
    tx.execute(
        "INSERT INTO book_authors (book_id, edition_id, author_id, role, sort_order)
         VALUES (?1, ?2, ?3, 'author', 0)
         ON CONFLICT(book_id, edition_id, author_id, role) DO UPDATE SET
           sort_order = excluded.sort_order",
        params![input.book_id, input.edition_id, input.author_id],
    )?;

    tx.commit()?;
    Ok(())
}

/// Validate `catalog.db` against `001_catalog.sql` invariants:
/// - `PRAGMA foreign_keys` enabled
/// - `PRAGMA foreign_key_check` returns zero violations
/// - `PRAGMA quick_check` returns `"ok"`
/// - Zero SQLite FTS5 virtual tables or triggers
/// - Required tables (`categories`, `authors`, `publishers`, `books`, `book_authors`) exist
pub fn validate_catalog_db(conn: &Connection) -> Result<(), Box<dyn std::error::Error>> {
    conn.execute_batch("PRAGMA foreign_keys = ON;")?;

    let fk_enabled: i64 = conn.query_row("PRAGMA foreign_keys;", [], |r| r.get(0))?;
    if fk_enabled != 1 {
        return Err("catalog.db validation failed: PRAGMA foreign_keys is not enabled".into());
    }

    let quick_check: String = conn.query_row("PRAGMA quick_check;", [], |r| r.get(0))?;
    if quick_check != "ok" {
        return Err(format!("catalog.db PRAGMA quick_check failed: {quick_check}").into());
    }

    let mut fk_stmt = conn.prepare("PRAGMA foreign_key_check;")?;
    let mut fk_rows = fk_stmt.query([])?;
    if let Some(row) = fk_rows.next()? {
        let table: String = row.get(0)?;
        let rowid: i64 = row.get(1)?;
        let parent: String = row.get(2)?;
        return Err(format!(
            "catalog.db foreign key violation on table '{table}' (rowid={rowid}, parent='{parent}')"
        )
        .into());
    }

    let fts5_count: i64 = conn.query_row(
        "SELECT COUNT(*) FROM sqlite_master WHERE lower(coalesce(sql, '')) LIKE '%fts5%'",
        [],
        |r| r.get(0),
    )?;
    if fts5_count != 0 {
        return Err(format!(
            "catalog.db compliance violation: found {fts5_count} forbidden FTS5 objects"
        )
        .into());
    }

    for required_table in ["categories", "authors", "publishers", "books", "book_authors"] {
        let exists: i64 = conn.query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1",
            params![required_table],
            |r| r.get(0),
        )?;
        if exists != 1 {
            return Err(format!(
                "catalog.db schema violation: missing required table '{required_table}'"
            )
            .into());
        }
    }

    Ok(())
}

/// Upsert one or more book editions into `<output_dir>/catalog/catalog.db`, validate
/// schema/FK/compliance invariants, compress to `<output_dir>/catalog/catalog.db.zst`,
/// and verify dual SHA-256 round-trip integrity.
pub fn upsert_and_pack_catalog_db(
    output_dir: &Path,
    books: &[CatalogBookInput],
    zstd_level: i32,
) -> Result<BuiltCatalogArtifacts, Box<dyn std::error::Error>> {
    let catalog_dir = output_dir.join("catalog");
    fs::create_dir_all(&catalog_dir)?;
    let db_path = catalog_dir.join("catalog.db");
    let zst_path = catalog_dir.join("catalog.db.zst");

    {
        let mut conn = open_or_init_catalog_db(&db_path)?;
        for book in books {
            upsert_catalog_book(&mut conn, book)?;
        }
        validate_catalog_db(&conn)?;
    }

    let packed = pack_book_db(&db_path, &zst_path, None, zstd_level)?;

    // Verify dual SHA-256 round-trip on the emitted catalog.db.zst artifact.
    let zst_bytes = fs::read(&zst_path)?;
    if sha256_hex(&zst_bytes) != packed.zst_sha256 {
        return Err("catalog.db.zst sha256 verification failed after pack".into());
    }
    let unpacked_bytes = zstd::stream::decode_all(zst_bytes.as_slice())?;
    if sha256_hex(&unpacked_bytes) != packed.db_sha256 {
        return Err("catalog.db raw sha256 verification failed after zstd round-trip".into());
    }

    // Re-validate final vacuumed catalog.db.
    {
        let conn = Connection::open(&db_path)?;
        validate_catalog_db(&conn)?;
    }

    let manifest_entry = DbArtifactEntry {
        url: CATALOG_DB_ZST_URL.to_string(),
        sha256_zst: packed.zst_sha256.clone(),
        sha256_raw: packed.db_sha256.clone(),
        compressed_bytes: packed.compressed_bytes,
        uncompressed_bytes: packed.uncompressed_bytes,
    };

    Ok(BuiltCatalogArtifacts {
        db_path,
        zst_path,
        packed,
        manifest_entry,
    })
}

/// Helper to assign a single localized text string into `(ar, ur, en)` columns by language
/// without fabricating translations for other languages.
pub fn localize_single_field(
    language: &str,
    value: Option<&str>,
) -> (Option<String>, Option<String>, Option<String>) {
    let cleaned = non_empty_trimmed(value);
    match language {
        "ar" => (cleaned, None, None),
        "ur" => (None, cleaned, None),
        "en" => (None, None, cleaned),
        _ => (None, None, None),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn unique_temp_dir(prefix: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("mk_cat_{prefix}_{}_{nanos}", std::process::id()))
    }

    #[test]
    fn amd02_parity_fails_closed_without_complete_provenance() {
        // Missing parity evidence -> fails closed even if edition, publisher, source_hash exist
        let missing_ev = resolve_amd02_parity_state(
            true,
            Some("Ed 1"),
            Some("pub-1"),
            Some("deadbeef"),
            None,
            None,
            None,
            None,
            None,
        );
        assert!(!missing_ev.is_print_verified);
        assert_eq!(missing_ev.print_parity_status, "NOT_VERIFIED");
        assert_eq!(missing_ev.print_parity_coverage, "NONE");
        assert_eq!(missing_ev.text_provenance_level, "LEVEL_2_DIGITIZED_UNICODE");

        // Invalid timestamp format -> fails closed
        let bad_ts = resolve_amd02_parity_state(
            true,
            Some("Ed 1"),
            Some("pub-1"),
            Some("deadbeef"),
            Some("VERIFIED"),
            Some("ev-001"),
            Some("FULL_EDITION"),
            Some("2026-01-01"),
            None,
        );
        assert!(!bad_ts.is_print_verified);
        assert_eq!(bad_ts.print_parity_status, "NOT_VERIFIED");

        // Complete verified provenance -> VERIFIED + is_print_verified = true
        let verified = resolve_amd02_parity_state(
            true,
            Some("طبع اول ۱۴۴۶ھ"),
            Some("pub-kabeer"),
            Some("0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"),
            Some("VERIFIED"),
            Some("ev-parity-001"),
            Some("FULL_EDITION"),
            Some("2026-01-01T00:00:00Z"),
            None,
        );
        assert!(verified.is_print_verified);
        assert_eq!(verified.print_parity_status, "VERIFIED");
        assert_eq!(verified.print_parity_coverage, "FULL_EDITION");
        assert_eq!(
            verified.text_provenance_level,
            "LEVEL_1_PRINT_VERIFIED_PROOFREAD"
        );
    }

    #[test]
    fn schema_check_and_fk_constraints_reject_invalid_rows() {
        let root = unique_temp_dir("constraints");
        let db_path = root.join("catalog/catalog.db");
        let conn = open_or_init_catalog_db(&db_path).unwrap();

        // Missing category FK must fail
        let fk_err = conn.execute(
            "INSERT INTO books (book_id, edition_id, version, category_id, language, rtl_script, book_format, source_library, rights_status)
             VALUES ('b1', 'e1', 1, 'nonexistent-cat', 'ur', 'arab-ur', 'unicode', 'test', 'public_domain')",
            [],
        );
        assert!(fk_err.is_err(), "FK constraint must reject missing category");

        // Valid category, but VERIFIED parity without evidence_ref must fail CHECK
        conn.execute(
            "INSERT INTO categories (category_id, name_ur) VALUES ('cat-1', 'تفسیر')",
            [],
        )
        .unwrap();
        let chk_err = conn.execute(
            "INSERT INTO books (
                book_id, edition_id, version, category_id, language, rtl_script,
                book_format, is_print_verified, print_parity_status, print_parity_coverage,
                source_library, rights_status
             ) VALUES (
                'b1', 'e1', 1, 'cat-1', 'ur', 'arab-ur',
                'unicode', 1, 'VERIFIED', 'FULL_EDITION',
                'test', 'public_domain'
             )",
            [],
        );
        assert!(
            chk_err.is_err(),
            "CHECK constraint must reject VERIFIED without evidence/provenance"
        );

        let _ = fs::remove_dir_all(&root);
    }
}
