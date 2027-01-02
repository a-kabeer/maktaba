mod catalog;
mod attest;
mod ingest;
mod manifest;
mod packer;
mod parser;
mod vertical_slice;

use clap::{Parser, Subcommand};
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

#[derive(Parser)]
#[command(
    name = "maktaba-ingest",
    about = "Offline publisher CLI for Maktabatul Kabeer"
)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    /// Validate and inspect an authorized read-only source directory (never modifies source).
    Inspect {
        #[arg(long)]
        source_dir: PathBuf,
    },
    /// Execute Step 2 synthetic end-to-end vertical slice (never touches E:\جبرئیل).
    VerticalSlice {
        #[arg(long)]
        out_dir: PathBuf,
    },
    /// Ingest an authorized unencrypted JSON book export into edition-scoped .db.zst,
    /// catalog/catalog.db, Tantivy index, and signed catalog manifest (Step 4 / C-05).
    Ingest {
        #[arg(long)]
        input: PathBuf,
        #[arg(long)]
        book_id: String,
        #[arg(long)]
        edition_id: String,
        #[arg(long, default_value_t = 1)]
        version: u32,
        #[arg(long)]
        output: PathBuf,
        /// Optional companion or primary PDF copied to books/{book_id}/{edition_id}/v{version}/book.pdf
        #[arg(long)]
        pdf: Option<PathBuf>,
        /// Optional cover image (jpg/png/webp) copied to books/{book_id}/{edition_id}/v{version}/cover.<ext>
        #[arg(long)]
        cover: Option<PathBuf>,
        #[arg(long)]
        signing_key_file: Option<PathBuf>,
        #[arg(long)]
        key_id: Option<String>,
        #[arg(long, default_value_t = 90)]
        valid_days: u64,
        #[arg(long, default_value_t = 6)]
        zstd_level: i32,
        /// Skip VACUUM + Zstd packing of catalog/catalog.db (use with `finalize-catalog` at end of batch).
        #[arg(long, default_value_t = false)]
        skip_catalog_pack: bool,
    },
    /// Pack catalog/catalog.db -> catalog/catalog.db.zst once at the end of a batch and update catalog-v1.json.
    FinalizeCatalog {
        #[arg(long)]
        output: PathBuf,
        #[arg(long, default_value_t = 6)]
        zstd_level: i32,
        #[arg(long)]
        signing_key_file: Option<PathBuf>,
        #[arg(long)]
        key_id: Option<String>,
        #[arg(long, default_value_t = 90)]
        valid_days: u64,
    },
    /// Generate an offline Ed25519 manifest signing keypair for production trust bundles (O-06).
    Keygen {
        #[arg(long)]
        key_id: String,
        #[arg(long)]
        out_dir: PathBuf,
        #[arg(long)]
        seed_hex: Option<String>,
    },
    /// Idempotently insert author and/or category rows into catalog.db (INSERT OR IGNORE).
    CatalogUpsert {
        #[arg(long)]
        catalog_db: PathBuf,
        #[arg(long)]
        author_id: Option<String>,
        #[arg(long)]
        author_name_ur: Option<String>,
        #[arg(long)]
        author_name_ar: Option<String>,
        #[arg(long)]
        author_name_en: Option<String>,
        #[arg(long)]
        category_id: Option<String>,
        #[arg(long)]
        category_name_ur: Option<String>,
        #[arg(long)]
        category_name_ar: Option<String>,
        #[arg(long)]
        category_name_en: Option<String>,
        #[arg(long)]
        category_parent_id: Option<String>,
    },
    /// Audit every indexed document against catalog.db and atomically emit a signed
    /// segment-hashed index-attestation.json + index-attestation.sig for the fast path.
    AttestIndex {
        #[arg(long)]
        output: PathBuf,
        #[arg(long)]
        index_dir: Option<PathBuf>,
        #[arg(long)]
        signing_key_file: PathBuf,
        #[arg(long)]
        key_id: String,
    },
    /// Decompress a Zstd file to an output path (used by local tooling/API when system zstd CLI is absent).
    Decompress {
        #[arg(long)]
        input: PathBuf,
        #[arg(long)]
        output: PathBuf,
    },
    /// Verify a signed catalog manifest against a trust-bundle public key before promotion (O-06).
    VerifyManifest {
        #[arg(long)]
        manifest: PathBuf,
        #[arg(long)]
        signature: PathBuf,
        #[arg(long)]
        pubkey_file: PathBuf,
        #[arg(long, default_value_t = 0)]
        min_version: u64,
        #[arg(long = "revoked-key-id")]
        revoked_key_ids: Vec<String>,
        #[arg(long)]
        now_unix: Option<i64>,
    },
}

fn main() {
    let cli = Cli::parse();
    match cli.command {
        Commands::Inspect { source_dir } => {
            println!(
                "Offline publisher CLI ready (read-only source: {})",
                source_dir.display()
            );
        }
        Commands::VerticalSlice { out_dir } => {
            if let Err(e) = vertical_slice::run_vertical_slice(&out_dir) {
                eprintln!("Vertical slice failed: {e}");
                std::process::exit(1);
            }
        }
        Commands::Ingest {
            input,
            book_id,
            edition_id,
            version,
            output,
            pdf,
            cover,
            signing_key_file,
            key_id,
            valid_days,
            zstd_level,
            skip_catalog_pack,
        } => {
            let opts = ingest::IngestOptions {
                input_path: input,
                book_id,
                edition_id,
                version,
                output_dir: output,
                pdf_path: pdf,
                cover_path: cover,
                signing_key_file,
                key_id,
                valid_days,
                zstd_level,
                skip_catalog_pack,
            };
            match ingest::ingest_authorized_export(&opts) {
                Ok(summary) => {
                    println!(
                        "OK: ingested {}/{} v{} ({} passages, {} footnotes, print_verified={}, manifest_v{}, signed={})",
                        summary.book_id,
                        summary.edition_id,
                        summary.version,
                        summary.passages_indexed,
                        summary.footnotes_stored,
                        summary.is_print_verified,
                        summary.manifest_version,
                        summary.manifest_signed
                    );
                    println!("  zst:             {}", summary.zst_path.display());
                    println!("  db_sha256:       {}", summary.db_sha256);
                    println!("  zst_sha256:      {}", summary.zst_sha256);
                    println!("  catalog_db:      {}", summary.catalog_db_path.display());
                    println!("  catalog_zst:     {}", summary.catalog_zst_path.display());
                    println!("  catalog_db_sha:  {}", summary.catalog_db_sha256);
                    println!("  catalog_zst_sha: {}", summary.catalog_zst_sha256);
                    if let (Some(p), Some(sha), Some(sz), Some(pg)) = (
                        summary.pdf_path,
                        summary.pdf_sha256,
                        summary.pdf_size_bytes,
                        summary.pdf_page_count,
                    ) {
                        println!("  pdf:             {}", p.display());
                        println!("  pdf_sha256:      {sha}");
                        println!("  pdf_size_bytes:  {sz}");
                        println!("  pdf_page_count:  {pg}");
                    }
                    if let (Some(cp), Some(csha), Some(csz)) = (
                        summary.cover_path,
                        summary.cover_sha256,
                        summary.cover_size_bytes,
                    ) {
                        println!("  cover: {}", cp.display());
                        println!("  cover_sha256: {csha}");
                        println!("  cover_size_bytes: {csz}");
                    }
                }
                Err(e) => {
                    eprintln!("Ingest failed: {e}");
                    std::process::exit(1);
                }
            }
        }
        Commands::FinalizeCatalog {
            output,
            zstd_level,
            signing_key_file,
            key_id,
            valid_days,
        } => {
            match ingest::finalize_catalog_bundle(
                &output,
                zstd_level,
                signing_key_file.as_deref(),
                key_id.as_deref(),
                valid_days,
            ) {
                Ok(summary) => {
                    println!(
                        "OK: finalized catalog (manifest_v{}, signed={})",
                        summary.manifest_version, summary.manifest_signed
                    );
                    println!("  catalog_db:      {}", summary.catalog_db_path.display());
                    println!("  catalog_zst:     {}", summary.catalog_zst_path.display());
                    println!("  catalog_db_sha:  {}", summary.catalog_db_sha256);
                    println!("  catalog_zst_sha: {}", summary.catalog_zst_sha256);
                    if let (Some(sk), Some(kid)) = (signing_key_file.as_deref(), key_id.as_deref()) {
                        match attest::attest_public_index(&output, None, sk, kid) {
                            Ok(att) => println!(
                                "  attestation:     OK (v{}, {} books, {} docs, {} segments)",
                                att.manifest_version, att.book_count, att.doc_count, att.segment_count
                            ),
                            Err(e) => {
                                eprintln!("Index attestation failed: {e}");
                                std::process::exit(1);
                            }
                        }
                    }
                }
                Err(e) => {
                    eprintln!("Finalize catalog failed: {e}");
                    std::process::exit(1);
                }
            }
        }
        Commands::CatalogUpsert {
            catalog_db,
            author_id,
            author_name_ur,
            author_name_ar,
            author_name_en,
            category_id,
            category_name_ur,
            category_name_ar,
            category_name_en,
            category_parent_id,
        } => {
            let opts = ingest::CatalogTaxonomyUpsert {
                catalog_db_path: catalog_db.clone(),
                author_id: author_id.clone(),
                author_name_ur,
                author_name_ar,
                author_name_en,
                category_id: category_id.clone(),
                category_name_ur,
                category_name_ar,
                category_name_en,
                category_parent_id,
            };
            match ingest::upsert_catalog_taxonomy(&opts) {
                Ok(res) => {
                    println!(
                        "OK: catalog-upsert {} (authors={}, categories={})",
                        catalog_db.display(),
                        res.author_count,
                        res.category_count
                    );
                    if let Some(ins) = res.category_inserted {
                        println!(
                            "  category {}: {}",
                            category_id.unwrap_or_default(),
                            if ins { "inserted" } else { "already_exists" }
                        );
                    }
                    if let Some(ins) = res.author_inserted {
                        println!(
                            "  author {}: {}",
                            author_id.unwrap_or_default(),
                            if ins { "inserted" } else { "already_exists" }
                        );
                    }
                }
                Err(e) => {
                    eprintln!("Catalog upsert failed: {e}");
                    std::process::exit(1);
                }
            }
        }
        Commands::Keygen {
            key_id,
            out_dir,
            seed_hex,
        } => match ingest::generate_offline_keypair(&key_id, &out_dir, seed_hex.as_deref()) {
            Ok(kp) => {
                println!("OK: generated offline Ed25519 keypair '{}'", kp.key_id);
                println!("  private: {}", kp.private_key_path.display());
                println!("  public:  {}", kp.public_key_path.display());
            }
            Err(e) => {
                eprintln!("Keygen failed: {e}");
                std::process::exit(1);
            }
        },
        Commands::AttestIndex {
            output,
            index_dir,
            signing_key_file,
            key_id,
        } => match attest::attest_public_index(&output, index_dir.as_deref(), &signing_key_file, &key_id) {
            Ok(summary) => {
                println!(
                    "OK: attested public-only index (manifest_v{}, books={}, docs={}, segments={}, opstamp={})",
                    summary.manifest_version,
                    summary.book_count,
                    summary.doc_count,
                    summary.segment_count,
                    summary.opstamp
                );
                println!("  attestation: {}", summary.attestation_path.display());
                println!("  signature:   {}", summary.signature_path.display());
            }
            Err(e) => {
                eprintln!("Attest index failed: {e}");
                std::process::exit(1);
            }
        },
        Commands::Decompress { input, output } => {
            let res = (|| -> Result<(), Box<dyn std::error::Error>> {
                let mut src = std::fs::File::open(&input)?;
                let mut dst = std::fs::File::create(&output)?;
                zstd::stream::copy_decode(&mut src, &mut dst)?;
                Ok(())
            })();
            if let Err(e) = res {
                eprintln!("Decompress failed: {e}");
                std::process::exit(1);
            }
        }
        Commands::VerifyManifest {
            manifest,
            signature,
            pubkey_file,
            min_version,
            revoked_key_ids,
            now_unix,
        } => {
            let now = now_unix.unwrap_or_else(|| {
                SystemTime::now()
                    .duration_since(UNIX_EPOCH)
                    .map(|d| d.as_secs() as i64)
                    .unwrap_or(0)
            });
            match ingest::verify_signed_manifest_files(
                &manifest,
                &signature,
                &pubkey_file,
                now,
                min_version,
                &revoked_key_ids,
            ) {
                Ok(summary) => {
                    println!(
                        "OK: manifest v{} verified (key_id={}, books={})",
                        summary.manifest_version, summary.key_id, summary.book_count
                    );
                }
                Err(e) => {
                    eprintln!("Manifest verification failed: {e}");
                    std::process::exit(1);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::catalog::CATALOG_DB_ZST_URL;
    use super::manifest::{
        build_and_sign_manifest, BookManifestEntry, CatalogManifestPayload, DbArtifactEntry,
    };
    use super::packer::{pack_book_db, train_zstd_dictionary};
    use super::parser::{
        map_book_format, parse_content_markup, resolve_print_verified, BookFormat,
    };
    use crypto_jcs::verify_manifest;
    use ed25519_dalek::SigningKey;
    use rusqlite::Connection;
    use std::collections::{HashMap, HashSet};

    #[test]
    fn t006_markup_separates_footnotes_and_enforces_print_verified() {
        let parsed = parse_content_markup("<qr>بِسْمِ اللَّهِ</qr> متن <urref>حوالہ ۱</urref>");
        assert!(parsed.body_display.contains("(¬1)"));
        assert_eq!(parsed.footnotes.len(), 1);
        assert_eq!(parsed.footnotes[0].body_display, "حوالہ ۱");
        assert_eq!(map_book_format(3), BookFormat::HybridPdfUnicode);
        assert!(!resolve_print_verified(true, None, Some("pub_1")));
        assert!(resolve_print_verified(true, Some("Ed. 1"), Some("pub_1")));
    }

    #[test]
    fn t007_t008_pack_zstd_and_sign_jcs_manifest() {
        let tmp = std::env::temp_dir();
        let db_path = tmp.join("mk_test_book.db");
        let zst_path = tmp.join("mk_test_book.db.zst");
        let _ = std::fs::remove_file(&db_path);
        let _ = std::fs::remove_file(&zst_path);

        let conn = Connection::open(&db_path).unwrap();
        conn.execute_batch("CREATE TABLE t(id INTEGER PRIMARY KEY); INSERT INTO t VALUES (1);")
            .unwrap();
        drop(conn);

        let packed = pack_book_db(&db_path, &zst_path, None, 3).unwrap();
        assert!(packed.compressed_bytes > 0);

        let sk = SigningKey::from_bytes(&[9u8; 32]);
        let mut trust = HashMap::new();
        trust.insert("pub-2026-01".to_string(), sk.verifying_key());

        let payload = CatalogManifestPayload {
            manifest_version: 1,
            catalog_db: DbArtifactEntry {
                url: CATALOG_DB_ZST_URL.to_string(),
                sha256_zst: packed.zst_sha256.clone(),
                sha256_raw: packed.db_sha256.clone(),
                compressed_bytes: packed.compressed_bytes,
                uncompressed_bytes: packed.uncompressed_bytes,
            },
            books: vec![BookManifestEntry {
                book_id: "b1".to_string(),
                edition_id: "e1".to_string(),
                version: 1,
                book_format: "unicode".to_string(),
                is_print_verified: false,
                db_artifact: None,
                pdf_artifact: None,
                cover_artifact: None,
            }],
        };

        let (canonical, env) =
            build_and_sign_manifest(&sk, "pub-2026-01", 100, 200, &payload).unwrap();
        let val: serde_json::Value = serde_json::from_str(&canonical).unwrap();
        assert!(verify_manifest(&val, &env, &trust, &HashSet::new(), 150, 0).is_ok());
        assert!(verify_manifest(&val, &env, &trust, &HashSet::new(), 150, 1).is_err());

        let _ = std::fs::remove_file(&db_path);
        let _ = std::fs::remove_file(&zst_path);
    }

    #[test]
    fn t007_train_zstd_dictionary_builds_dict_from_samples() {
        let samples: Vec<Vec<u8>> = (0..16)
            .map(|i| {
                format!("حدثنا عبد الله بن عمر رقم {i} في كتاب العلم والإيمان ")
                    .repeat(16)
                    .into_bytes()
            })
            .collect();
        let dict = train_zstd_dictionary(&samples, 1024).unwrap();
        assert!(!dict.is_empty());
    }
}
