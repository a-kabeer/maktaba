use crypto_jcs::sha256_hex;
use rusqlite::Connection;
use std::fs;
use std::path::Path;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum PackError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("PRAGMA quick_check failed: {0}")]
    QuickCheck(String),
}

#[derive(Debug, Clone)]
pub struct PackedArtifact {
    pub db_sha256: String,
    pub zst_sha256: String,
    pub uncompressed_bytes: u64,
    pub compressed_bytes: u64,
}

/// Build an immutable SQLite book.db, validate with PRAGMA quick_check, and compress with Zstd.
pub fn pack_book_db(
    db_path: &Path,
    zst_path: &Path,
    dict_bytes: Option<&[u8]>,
    zstd_level: i32,
) -> Result<PackedArtifact, PackError> {
    let conn = Connection::open(db_path)?;
    conn.execute_batch("PRAGMA page_size = 4096; PRAGMA journal_mode = DELETE; VACUUM;")?;
    let check: String = conn.query_row("PRAGMA quick_check;", [], |r| r.get(0))?;
    if check != "ok" {
        return Err(PackError::QuickCheck(check));
    }
    drop(conn);

    let raw_bytes = fs::read(db_path)?;
    let db_sha256 = sha256_hex(&raw_bytes);
    let uncompressed_bytes = raw_bytes.len() as u64;

    let compressed = match dict_bytes {
        Some(dict) => {
            let mut encoder = zstd::stream::Encoder::with_dictionary(Vec::new(), zstd_level, dict)?;
            std::io::copy(&mut raw_bytes.as_slice(), &mut encoder)?;
            encoder.finish()?
        }
        None => zstd::bulk::compress(&raw_bytes, zstd_level)?,
    };

    let zst_sha256 = sha256_hex(&compressed);
    let compressed_bytes = compressed.len() as u64;
    if let Some(parent) = zst_path.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(zst_path, &compressed)?;

    Ok(PackedArtifact {
        db_sha256,
        zst_sha256,
        uncompressed_bytes,
        compressed_bytes,
    })
}

/// Train a Zstd compression dictionary from representative SQLite book chunks (`T-007`).
pub fn train_zstd_dictionary(
    samples: &[Vec<u8>],
    max_dict_size: usize,
) -> Result<Vec<u8>, PackError> {
    Ok(zstd::dict::from_samples(samples, max_dict_size)?)
}
