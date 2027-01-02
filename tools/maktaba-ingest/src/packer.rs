use sha2::{Digest, Sha256};
use rusqlite::Connection;
use std::fs::{self, File};
use std::io::{self, BufReader, Read, Write};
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

    let (db_sha256, uncompressed_bytes) = hash_reader(BufReader::new(File::open(db_path)?))?;
    if let Some(parent) = zst_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let temp = zst_path.with_extension("zst.tmp");
    let result = (|| -> Result<(String, u64), PackError> {
        let output = File::create(&temp)?;
        let mut encoder = match dict_bytes {
            Some(dict) => zstd::stream::Encoder::with_dictionary(output, zstd_level, dict)?,
            None => zstd::stream::Encoder::new(output, zstd_level)?,
        };
        encoder.set_pledged_src_size(Some(uncompressed_bytes))?;
        io::copy(&mut BufReader::new(File::open(db_path)?), &mut encoder)?;
        encoder.finish()?.sync_all()?;
        let info = hash_reader(BufReader::new(File::open(&temp)?))?;
        fs::rename(&temp, zst_path)?;
        Ok(info)
    })();
    if result.is_err() { let _ = fs::remove_file(&temp); }
    let (zst_sha256, compressed_bytes) = result?;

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

/// Hash a stream using fixed-size memory, returning its length as well.
pub fn hash_reader(mut reader: impl Read) -> io::Result<(String, u64)> {
    let mut hash = Sha256::new();
    let mut bytes = 0u64;
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = reader.read(&mut buf)?;
        if n == 0 { break; }
        hash.update(&buf[..n]);
        bytes += n as u64;
    }
    Ok((hex::encode(hash.finalize()), bytes))
}

/// Verify both hashes and both lengths without allocating whole database buffers.
pub fn verify_packed(path: &Path, packed: &PackedArtifact) -> Result<(), Box<dyn std::error::Error>> {
    if hash_reader(BufReader::new(File::open(path)?))? != (packed.zst_sha256.clone(), packed.compressed_bytes) {
        return Err("compressed artifact hash or size mismatch".into());
    }
    let decoder = zstd::stream::Decoder::new(File::open(path)?)?;
    if hash_reader(decoder)? != (packed.db_sha256.clone(), packed.uncompressed_bytes) {
        return Err("decompressed artifact hash or size mismatch".into());
    }
    Ok(())
}

/// Replace one file atomically on the same filesystem (single writer required).
pub fn atomic_write(path: &Path, bytes: impl AsRef<[u8]>) -> io::Result<()> {
    let temp = path.with_extension(format!("{}.tmp", path.extension().and_then(|s| s.to_str()).unwrap_or("file")));
    let result = (|| {
        let mut file = File::create(&temp)?;
        file.write_all(bytes.as_ref())?;
        file.sync_all()?;
        drop(file);
        fs::rename(&temp, path)
    })();
    if result.is_err() { let _ = fs::remove_file(&temp); }
    result
}
