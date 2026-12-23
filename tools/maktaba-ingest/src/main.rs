mod manifest;
mod packer;
mod parser;
mod vertical_slice;

use clap::{Parser, Subcommand};
use std::path::PathBuf;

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
    }
}

#[cfg(test)]
mod tests {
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
                url: "catalog/v1/catalog.db.zst".to_string(),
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
