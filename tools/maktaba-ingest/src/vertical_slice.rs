use crate::catalog::{
    localize_single_field, resolve_amd02_parity_state, upsert_and_pack_catalog_db, CatalogBookInput,
};
use crate::manifest::{
    build_and_sign_manifest, BookManifestEntry, CatalogManifestPayload, DbArtifactEntry,
};
use crate::packer::pack_book_db;
use crate::parser::parse_content_markup;
use crypto_jcs::{sha256_hex, verify_manifest};
use ed25519_dalek::SigningKey;
use rusqlite::{params, Connection};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::Path;
use std::time::Instant;
use tantivy_index::dictionary::{DictionaryEntryDoc, DictionaryIndex};
use tantivy_index::normalizer::SearchMode;
use tantivy_index::{PassageDoc, PassageSearchIndex, SearchQueryRequest};

struct SamplePassage {
    id: &'static str,
    seq: i64,
    vol: i64,
    page: i64,
    raw_markup: &'static str,
}

/// SYNTHETIC TEST FIXTURE — NOT A LEGAL RIGHTS DETERMINATION.
struct SampleBook {
    book_id: &'static str,
    edition_id: &'static str,
    title: &'static str,
    language: &'static str,
    rtl_script: &'static str,
    author_id: &'static str,
    author_name_ar: Option<&'static str>,
    author_name_ur: Option<&'static str>,
    category_id: &'static str,
    category_name_ar: Option<&'static str>,
    category_name_ur: Option<&'static str>,
    century_hijri: i64,
    is_dictionary: bool,
    passages: Vec<SamplePassage>,
    dict_headword: Option<(&'static str, &'static str)>,
}

fn create_book_schema(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch(
        r#"
        PRAGMA foreign_keys = ON;
        CREATE TABLE book_meta (
          singleton_id      INTEGER PRIMARY KEY CHECK (singleton_id = 1),
          book_id           TEXT NOT NULL,
          edition_id        TEXT NOT NULL,
          version           INTEGER NOT NULL,
          title             TEXT NOT NULL,
          language          TEXT NOT NULL,
          rtl_script        TEXT NOT NULL,
          book_format       TEXT NOT NULL,
          is_print_verified INTEGER NOT NULL DEFAULT 0,
          is_dictionary     INTEGER NOT NULL DEFAULT 0,
          edition_label     TEXT NULL,
          publisher_id      TEXT NULL,
          publisher_name    TEXT NULL,
          schema_version    INTEGER NOT NULL,
          source_library    TEXT NOT NULL,
          source_record_id  TEXT NOT NULL,
          rights_status     TEXT NOT NULL,
          source_hash       TEXT NOT NULL
        );
        CREATE TABLE toc_nodes (
          node_id          TEXT PRIMARY KEY,
          parent_id        TEXT NULL,
          title            TEXT NOT NULL,
          start_passage_id TEXT NULL,
          pdf_page_no      INTEGER NULL,
          sort_order       INTEGER NOT NULL
        );
        CREATE TABLE passages (
          passage_id      TEXT PRIMARY KEY,
          seq_no          INTEGER NOT NULL UNIQUE,
          toc_node_id     TEXT NULL,
          volume_no       INTEGER NULL,
          printed_page_no INTEGER NULL,
          pdf_page_no     INTEGER NULL,
          content_json    TEXT NOT NULL,
          body_display    TEXT NOT NULL
        );
        CREATE TABLE footnotes (
          footnote_id   TEXT PRIMARY KEY,
          passage_id    TEXT NOT NULL REFERENCES passages(passage_id),
          marker_index  INTEGER NOT NULL,
          content_json  TEXT NOT NULL,
          body_display  TEXT NOT NULL
        );
        CREATE TABLE page_mappings (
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
        CREATE TABLE dictionary_entries (
          entry_id         TEXT PRIMARY KEY,
          headword_display TEXT NOT NULL,
          headword_exact   TEXT NOT NULL,
          headword_broad   TEXT NOT NULL,
          root_ar          TEXT NULL,
          passage_id       TEXT NOT NULL,
          printed_page_no  INTEGER NULL
        );
        CREATE TABLE passage_anchors (
          anchor_id   TEXT PRIMARY KEY,
          ref_uri     TEXT NOT NULL,
          passage_id  TEXT NOT NULL,
          char_offset INTEGER NOT NULL DEFAULT 0
        );
        "#,
    )
}

pub fn run_vertical_slice(out_dir: &Path) -> Result<(), Box<dyn std::error::Error>> {
    println!("=== Step 2: Real Vertical Slice End-to-End Pipeline ===");
    println!("Output directory: {}", out_dir.display());
    println!("(Note: E:\\جبرئیل is strictly untouched; using 2 synthetic sample books.)");

    if out_dir.exists() {
        let _ = fs::remove_dir_all(out_dir);
    }
    fs::create_dir_all(out_dir)?;

    let books = vec![
        SampleBook {
            book_id: "sample-ar-001",
            edition_id: "ed-synth-1",
            title: "مختصر الحديث التجريبي",
            language: "ar",
            rtl_script: "arab",
            author_id: "auth-1",
            author_name_ar: Some("مؤلف تجريبي (عربي)"),
            author_name_ur: None,
            category_id: "cat-hadith",
            category_name_ar: Some("الحديث"),
            category_name_ur: Some("حدیث"),
            century_hijri: 3,
            is_dictionary: false,
            passages: vec![
                SamplePassage {
                    id: "ar-p1",
                    seq: 1,
                    vol: 1,
                    page: 3,
                    raw_markup: "<hd>إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ</hd> وله سنة حسنة <arref>أخرجه البخاري، رقم الحديث ١</arref>",
                },
                SamplePassage {
                    id: "ar-p2",
                    seq: 2,
                    vol: 1,
                    page: 4,
                    raw_markup: "<qr>وَقُل رَّبِّ زِدْنِي عِلْمًا</qr> في باب طلب العلم وفضل الكتابة.",
                },
            ],
            dict_headword: None,
        },
        SampleBook {
            book_id: "sample-ur-002",
            edition_id: "ed-synth-1",
            title: "نمونہ اردو شرح و لغت",
            language: "ur",
            rtl_script: "arab-ur",
            author_id: "auth-2",
            author_name_ar: None,
            author_name_ur: Some("مصنف نمونہ (اردو)"),
            category_id: "cat-lughat",
            category_name_ar: Some("المعاجم واللغة"),
            category_name_ur: Some("لغات"),
            century_hijri: 14,
            is_dictionary: true,
            passages: vec![
                SamplePassage {
                    id: "ur-p1",
                    seq: 1,
                    vol: 1,
                    page: 12,
                    raw_markup: "گھر میں علم اور کتاب کی روشنی ہر ہفتہ بڑھتی ہے۔ <urref>حوالہ حاشیہ: شرح حدیث النیات، ص ۱۲</urref>",
                },
                SamplePassage {
                    id: "ur-p2",
                    seq: 2,
                    vol: 1,
                    page: 13,
                    raw_markup: "اگرچہ گر اور گھر دونوں الگ حروف (ہ اور ھ) سے بنتے ہیں، ان کا فرق محفوظ رہتا ہے۔",
                },
            ],
            dict_headword: Some(("کتاب", "كتب")),
        },
    ];

    let mut manifest_books = Vec::new();
    let mut catalog_inputs = Vec::new();
    let mut passage_docs_for_tantivy = Vec::new();
    let mut dict_docs_for_tantivy = Vec::new();
    let mut total_footnotes_verified = 0usize;

    for book in &books {
        let book_dir = out_dir.join("books").join(book.book_id).join("v1");
        fs::create_dir_all(&book_dir)?;
        let db_path = book_dir.join("book.db");
        let zst_path = book_dir.join("book.db.zst");

        let conn = Connection::open(&db_path)?;
        create_book_schema(&conn)?;
        conn.execute(
            "INSERT INTO book_meta (singleton_id, book_id, edition_id, version, title, language, rtl_script, book_format, is_print_verified, is_dictionary, edition_label, publisher_id, publisher_name, schema_version, source_library, source_record_id, rights_status, source_hash) VALUES (1, ?, ?, 1, ?, ?, ?, 'unicode', 0, ?, NULL, NULL, NULL, 1, 'synthetic_sample', ?, 'public_domain', ?)",
            params![
                book.book_id,
                book.edition_id,
                book.title,
                book.language,
                book.rtl_script,
                if book.is_dictionary { 1 } else { 0 },
                book.book_id,
                sha256_hex(book.title.as_bytes()),
            ],
        )?;

        for p in &book.passages {
            let parsed = parse_content_markup(p.raw_markup);
            conn.execute(
                "INSERT INTO passages(passage_id, seq_no, volume_no, printed_page_no, content_json, body_display) VALUES (?, ?, ?, ?, ?, ?)",
                params![p.id, p.seq, p.vol, p.page, parsed.content_json, parsed.body_display],
            )?;
            for fn_item in &parsed.footnotes {
                conn.execute(
                    "INSERT INTO footnotes(footnote_id, passage_id, marker_index, content_json, body_display) VALUES (?, ?, ?, ?, ?)",
                    params![
                        format!("{}-fn-{}", p.id, fn_item.marker_index),
                        p.id,
                        fn_item.marker_index,
                        fn_item.content_json,
                        fn_item.body_display,
                    ],
                )?;
            }
        }

        if let Some((headword, root_ar)) = book.dict_headword {
            conn.execute(
                "INSERT INTO dictionary_entries VALUES ('dict-1', ?, ?, ?, ?, 'ur-p1', 12)",
                params![headword, headword, headword, root_ar],
            )?;
        }
        drop(conn);

        // 1. Pack to Zstd + dual SHA-256
        let packed = pack_book_db(&db_path, &zst_path, None, 19)?;
        let ratio = (packed.uncompressed_bytes as f64) / (packed.compressed_bytes as f64);
        println!(
            "[PACK] {} -> raw={} bytes, zst={} bytes, ratio={:.2}x, db_sha256={}..., zst_sha256={}...",
            book.book_id,
            packed.uncompressed_bytes,
            packed.compressed_bytes,
            ratio,
            &packed.db_sha256[..12],
            &packed.zst_sha256[..12]
        );

        // 2. Simulate client unpack + dual SHA-256 verification + PRAGMA quick_check
        let zst_bytes = fs::read(&zst_path)?;
        assert_eq!(
            sha256_hex(&zst_bytes),
            packed.zst_sha256,
            "zst_sha256 mismatch!"
        );
        let unpacked_bytes = zstd::stream::decode_all(zst_bytes.as_slice())?;
        assert_eq!(
            sha256_hex(&unpacked_bytes),
            packed.db_sha256,
            "db_sha256 mismatch!"
        );
        let unpacked_path = book_dir.join("book.unpacked.db");
        fs::write(&unpacked_path, &unpacked_bytes)?;

        let rconn = Connection::open(&unpacked_path)?;
        let qc: String = rconn.query_row("PRAGMA quick_check;", [], |r| r.get(0))?;
        assert_eq!(qc, "ok", "PRAGMA quick_check failed after unpack!");

        // Read back passages + separated footnotes from unpacked DB
        let mut stmt = rconn.prepare("SELECT passage_id, volume_no, printed_page_no, body_display FROM passages ORDER BY seq_no")?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, Option<i64>>(1)?,
                r.get::<_, Option<i64>>(2)?,
                r.get::<_, String>(3)?,
            ))
        })?;
        for row in rows {
            let (pid, volume_no, printed_page_no, body) = row?;
            passage_docs_for_tantivy.push(PassageDoc {
                book_id: book.book_id.to_string(),
                edition_id: book.edition_id.to_string(),
                passage_id: pid,
                volume_no,
                printed_page_no,
                author_id: book.author_id.to_string(),
                category_id: book.category_id.to_string(),
                century_hijri: book.century_hijri,
                book_format: "unicode".to_string(),
                is_print_verified: false,
                is_footnote: false,
                body_display: body,
                book_title: book.title.to_string(),
                author_name: [book.author_name_ar, book.author_name_ur].into_iter().flatten().collect::<Vec<_>>().join(" "),
                footnote_id: None,
            });
        }

        let fn_count: i64 = rconn.query_row("SELECT COUNT(*) FROM footnotes", [], |r| r.get(0))?;
        total_footnotes_verified += fn_count as usize;
        let mut foot_stmt = rconn.prepare("SELECT f.footnote_id, f.passage_id, p.volume_no, p.printed_page_no, f.body_display FROM footnotes f JOIN passages p ON p.passage_id=f.passage_id")?;
        let rows = foot_stmt.query_map([], |row| Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?, row.get::<_, Option<i64>>(2)?, row.get::<_, Option<i64>>(3)?, row.get::<_, String>(4)?)))?;
        for row in rows {
            let (fid, pid, volume_no, printed_page_no, body_display) = row?;
            passage_docs_for_tantivy.push(PassageDoc {
                book_id: book.book_id.to_string(), edition_id: book.edition_id.to_string(),
                passage_id: pid, volume_no, printed_page_no, author_id: book.author_id.to_string(),
                category_id: book.category_id.to_string(), century_hijri: book.century_hijri,
                book_format: "unicode".into(), is_print_verified: false, is_footnote: true,
                body_display, book_title: book.title.to_string(),
                author_name: [book.author_name_ar, book.author_name_ur].into_iter().flatten().collect::<Vec<_>>().join(" "),
                footnote_id: Some(fid),
            });
        }

        let mut dstmt = rconn.prepare(
            "SELECT entry_id, passage_id, headword_display, root_ar FROM dictionary_entries",
        )?;
        let drows = dstmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, String>(1)?,
                r.get::<_, String>(2)?,
                r.get::<_, Option<String>>(3)?,
            ))
        })?;
        for dr in drows {
            let (entry_id, passage_id, headword_display, root_ar) = dr?;
            dict_docs_for_tantivy.push(DictionaryEntryDoc {
                entry_id,
                book_id: book.book_id.to_string(),
                passage_id,
                headword_display,
                root_ar,
            });
        }
        drop(dstmt);
        drop(foot_stmt);
        drop(stmt);
        drop(rconn);
        let _ = fs::remove_file(&unpacked_path);

        let (title_ar, title_ur, title_en) =
            localize_single_field(book.language, Some(book.title));
        let max_vol = book.passages.iter().map(|p| p.vol).max().unwrap_or(1);
        let max_page = book.passages.iter().map(|p| p.page).max();
        let parity = resolve_amd02_parity_state(
            false,
            None,
            None,
            None,
            None,
            None,
            None,
            None,
            None,
        );

        catalog_inputs.push(CatalogBookInput {
            book_id: book.book_id.to_string(),
            edition_id: book.edition_id.to_string(),
            version: 1,
            category_id: book.category_id.to_string(),
            category_name_ar: book.category_name_ar.map(str::to_string),
            category_name_ur: book.category_name_ur.map(str::to_string),
            category_name_en: None,
            author_id: book.author_id.to_string(),
            author_name_ar: book.author_name_ar.map(str::to_string),
            author_name_ur: book.author_name_ur.map(str::to_string),
            author_name_en: None,
            author_century_hijri: (book.century_hijri > 0).then_some(book.century_hijri),
            publisher_id: None,
            publisher_name_ar: None,
            publisher_name_ur: None,
            publisher_name_en: None,
            title_ar,
            title_ur,
            title_en,
            language: book.language.to_string(),
            rtl_script: book.rtl_script.to_string(),
            book_format: "unicode".to_string(),
            is_dictionary: book.is_dictionary,
            edition_label: None,
            volume_count: max_vol,
            page_count: max_page,
            db_compressed_bytes: packed.compressed_bytes,
            db_uncompressed_bytes: packed.uncompressed_bytes,
            db_zst_sha256: packed.zst_sha256.clone(),
            db_sha256: packed.db_sha256.clone(),
            source_library: "synthetic_sample".to_string(),
            source_hash: None,
            rights_status: "public_domain".to_string(),
            parity,
        });

        manifest_books.push(BookManifestEntry {
            book_id: book.book_id.to_string(),
            edition_id: book.edition_id.to_string(),
            version: 1,
            book_format: "unicode".to_string(),
            is_print_verified: false,
            db_artifact: Some(DbArtifactEntry {
                url: format!("books/{}/v1/book.db.zst", book.book_id),
                sha256_zst: packed.zst_sha256,
                sha256_raw: packed.db_sha256,
                compressed_bytes: packed.compressed_bytes,
                uncompressed_bytes: packed.uncompressed_bytes,
            }),
            pdf_artifact: None,
            cover_artifact: None,
        });
    }

    // 2b. Generate, validate, and pack authoritative catalog/catalog.db + catalog/catalog.db.zst
    let catalog_artifacts = upsert_and_pack_catalog_db(out_dir, &catalog_inputs, 19)?;
    println!(
        "[CATALOG] {} -> raw={} bytes, zst={} bytes, db_sha256={}..., zst_sha256={}...",
        catalog_artifacts.db_path.display(),
        catalog_artifacts.packed.uncompressed_bytes,
        catalog_artifacts.packed.compressed_bytes,
        &catalog_artifacts.packed.db_sha256[..12],
        &catalog_artifacts.packed.zst_sha256[..12]
    );

    // 3. Sign & verify RFC 8785 (JCS) + Ed25519 manifest (ephemeral dev test key, never stored)
    let sk = SigningKey::from_bytes(&[42u8; 32]);
    let mut trust = HashMap::new();
    trust.insert("dev-slice-key".to_string(), sk.verifying_key());

    let payload = CatalogManifestPayload {
        manifest_version: 1,
        catalog_db: catalog_artifacts.manifest_entry,
        books: manifest_books,
    };
    let (canonical_json, env) =
        build_and_sign_manifest(&sk, "dev-slice-key", 1_700_000_000, 1_900_000_000, &payload)?;
    let manifests_dir = out_dir.join("manifests");
    fs::create_dir_all(&manifests_dir)?;
    fs::write(manifests_dir.join("catalog-v1.json"), &canonical_json)?;
    fs::write(
        manifests_dir.join("catalog-v1.sig"),
        serde_json::to_string_pretty(&env)?,
    )?;
    let val: serde_json::Value = serde_json::from_str(&canonical_json)?;
    verify_manifest(&val, &env, &trust, &HashSet::new(), 1_750_000_000, 0)?;
    println!("[MANIFEST] RFC 8785 JCS + Ed25519 signature generated & VERIFIED.");

    // 4. Index unpacked passages & dictionary headwords into real local Rust Tantivy
    let idx_dir = out_dir.join("tantivy_index");
    let passage_idx = PassageSearchIndex::open_or_create(&idx_dir.join("passages"))?;
    let t_idx = Instant::now();
    passage_idx.index_passages(&passage_docs_for_tantivy)?;
    println!(
        "[TANTIVY] Indexed {} passages in {:?}",
        passage_docs_for_tantivy.len(),
        t_idx.elapsed()
    );

    let dict_idx = DictionaryIndex::open_or_create(&idx_dir.join("dict"))?;
    dict_idx.index_entries(&dict_docs_for_tantivy)?;
    println!(
        "[TANTIVY] Indexed {} dictionary headwords",
        dict_docs_for_tantivy.len()
    );

    // 5. Verify Exact/Broad search (keeping ہ, ھ, ة distinct), Dictionary Lookup, & Latency
    let t_exact = Instant::now();
    let exact_hits = passage_idx.search(&SearchQueryRequest {
        query: "گھر".to_string(),
        mode: SearchMode::Exact,
        book_ids_filter: vec![],
        print_verified_only: false,
        limit: 10,
                ..SearchQueryRequest::default()
    })?;
    let exact_us = t_exact.elapsed().as_micros();
    assert!(!exact_hits.is_empty(), "Expected exact hit for گھر");

    let t_distinct = Instant::now();
    let broad_gar = passage_idx.search(&SearchQueryRequest {
        query: "گر".to_string(),
        mode: SearchMode::Broad,
        book_ids_filter: vec![],
        print_verified_only: false,
        limit: 10,
                ..SearchQueryRequest::default()
    })?;
    let broad_us = t_distinct.elapsed().as_micros();
    assert_eq!(
        broad_gar.len(),
        1,
        "گر must match ONLY the passage containing گر (not fold گھر into گر)"
    );

    let t_te = Instant::now();
    let te_hits = passage_idx.search(&SearchQueryRequest {
        query: "سنة".to_string(),
        mode: SearchMode::Exact,
        book_ids_filter: vec![],
        print_verified_only: false,
        limit: 10,
                ..SearchQueryRequest::default()
    })?;
    let te_us = t_te.elapsed().as_micros();
    assert_eq!(te_hits.len(), 1, "سنة with ة must match exact passage");

    let t_dict = Instant::now();
    let dict_hits = dict_idx.lookup("کتاب", SearchMode::Exact, 5)?;
    let dict_us = t_dict.elapsed().as_micros();
    assert_eq!(
        dict_hits.len(),
        1,
        "Expected dictionary headword hit for کتاب"
    );

    println!(
        "[SEARCH] Exact 'گھر': {} hits in {} µs",
        exact_hits.len(),
        exact_us
    );
    println!(
        "[SEARCH] Broad 'گر' (distinct from گھر/ھ): {} hit in {} µs",
        broad_gar.len(),
        broad_us
    );
    println!(
        "[SEARCH] Exact 'سنة' (ة preserved): {} hit in {} µs",
        te_hits.len(),
        te_us
    );
    println!(
        "[DICT]   Exact 'کتاب': {} hit (root={:?}) in {} µs",
        dict_hits.len(),
        dict_hits[0].root_ar,
        dict_us
    );
    println!(
        "[FOOTNOTES] Separated footnotes verified in unpacked SQLite DBs: {}",
        total_footnotes_verified
    );
    println!("=== VERTICAL SLICE PASSED ===");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{validate_catalog_db, CATALOG_DB_ZST_URL};
    use std::path::PathBuf;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn unique_temp_dir(prefix: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("mk_vs_{prefix}_{}_{nanos}", std::process::id()))
    }

    #[test]
    fn mkb102_vertical_slice_emits_authoritative_catalog_db_and_manifest() {
        let out_dir = unique_temp_dir("catalog");
        run_vertical_slice(&out_dir).unwrap();

        let catalog_db = out_dir.join("catalog/catalog.db");
        let catalog_zst = out_dir.join("catalog/catalog.db.zst");
        assert!(catalog_db.exists());
        assert!(catalog_zst.exists());

        let conn = Connection::open(&catalog_db).unwrap();
        validate_catalog_db(&conn).unwrap();
        let book_count: i64 = conn
            .query_row("SELECT COUNT(*) FROM books", [], |r| r.get(0))
            .unwrap();
        assert_eq!(book_count, 2);

        let manifest_raw = fs::read_to_string(out_dir.join("manifests/catalog-v1.json")).unwrap();
        let payload: CatalogManifestPayload = serde_json::from_str(&manifest_raw).unwrap();
        assert_eq!(payload.catalog_db.url, CATALOG_DB_ZST_URL);
        assert_eq!(
            payload.catalog_db.sha256_zst,
            sha256_hex(&fs::read(&catalog_zst).unwrap())
        );
        assert_eq!(
            payload.catalog_db.sha256_raw,
            sha256_hex(&fs::read(&catalog_db).unwrap())
        );

        let _ = fs::remove_dir_all(&out_dir);
    }
}
