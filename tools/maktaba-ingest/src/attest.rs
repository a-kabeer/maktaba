use ed25519_dalek::{Signer, SigningKey};
use rusqlite::{Connection, OpenFlags};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::Read;
use std::path::Path;
use std::time::{SystemTime, UNIX_EPOCH};
use tantivy_index::PassageSearchIndex;

#[derive(Debug, Serialize, Deserialize)]
pub struct IndexAttestationPayload {
    pub schema_version: String,
    pub public_only: bool,
    pub generation: u64,
    pub manifest_version: u64,
    pub catalog_db_sha256: String,
    pub meta_json_sha256: String,
    pub segment_hashes: BTreeMap<String, String>,
    pub book_count: usize,
    pub doc_count: usize,
    pub opstamp: u64,
    pub built_at_utc: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct IndexAttestationSignature {
    pub key_id: String,
    pub algorithm: String,
    pub payload_sha256: String,
    pub signature_b64: String,
}

#[derive(Debug)]
pub struct AttestationSummary {
    pub attestation_path: std::path::PathBuf,
    pub signature_path: std::path::PathBuf,
    pub manifest_version: u64,
    pub book_count: usize,
    pub doc_count: usize,
    pub segment_count: usize,
    pub opstamp: u64,
}

fn is_public_rights(status: &str) -> bool {
    matches!(
        status.trim().to_ascii_lowercase().as_str(),
        "public_domain" | "authorized_partner" | "open_license"
    )
}

fn sha256_file_hex(path: &Path) -> Result<String, Box<dyn std::error::Error>> {
    let mut f = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

fn load_signing_key_hex(path: &Path) -> Result<SigningKey, Box<dyn std::error::Error>> {
    let raw = fs::read_to_string(path)?;
    let decoded = hex::decode(raw.trim())?;
    if decoded.len() != 32 {
        return Err("Ed25519 private key must be exactly 32 bytes (64 hex chars)".into());
    }
    let mut seed = [0u8; 32];
    seed.copy_from_slice(&decoded);
    Ok(SigningKey::from_bytes(&seed))
}

fn atomic_write_bytes(target: &Path, bytes: &[u8]) -> Result<(), Box<dyn std::error::Error>> {
    let parent = target.parent().ok_or("target path has no parent directory")?;
    let fname = target
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("attestation");
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_nanos();
    let tmp = parent.join(format!(".{fname}.tmp.{}.{}", std::process::id(), nanos));
    fs::write(&tmp, bytes)?;
    if let Err(e) = fs::rename(&tmp, target) {
        let _ = fs::remove_file(target);
        if let Err(e2) = fs::rename(&tmp, target) {
            let _ = fs::remove_file(&tmp);
            return Err(format!("atomic rename failed: {e}; retry failed: {e2}").into());
        }
    }
    Ok(())
}

fn base64_encode_standard(input: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(((input.len() + 2) / 3) * 4);
    for chunk in input.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((n >> 18) & 63) as usize] as char);
        out.push(TABLE[((n >> 12) & 63) as usize] as char);
        out.push(if chunk.len() > 1 { TABLE[((n >> 6) & 63) as usize] as char } else { '=' });
        out.push(if chunk.len() > 2 { TABLE[(n & 63) as usize] as char } else { '=' });
    }
    out
}

fn utc_iso8601_now() -> String {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    format!("{secs}")
}

/// Audits every live document in the Tantivy passage index against the authoritative
/// `catalog/catalog.db` + `manifests/catalog-v1.json`, hashes `catalog.db`, `meta.json`,
/// and every immutable segment file, then atomically writes a signed Ed25519
/// `index-attestation.json` + `index-attestation.sig` pair compatible with the Go API verifier.
pub fn attest_public_index(
    output_dir: &Path,
    index_dir_override: Option<&Path>,
    signing_key_file: &Path,
    key_id: &str,
) -> Result<AttestationSummary, Box<dyn std::error::Error>> {
    if key_id.trim().is_empty() {
        return Err("key_id must not be empty".into());
    }
    let manifest_path = output_dir.join("manifests").join("catalog-v1.json");
    let catalog_path = output_dir.join("catalog").join("catalog.db");
    let index_dir = index_dir_override
        .map(Path::to_path_buf)
        .unwrap_or_else(|| output_dir.join("tantivy_index").join("passages"));

    if !manifest_path.is_file() {
        return Err(format!("manifest not found: {}", manifest_path.display()).into());
    }
    if !catalog_path.is_file() {
        return Err(format!("catalog.db not found: {}", catalog_path.display()).into());
    }
    let meta_path = index_dir.join("meta.json");
    if !meta_path.is_file() {
        return Err(format!("Tantivy meta.json not found: {}", meta_path.display()).into());
    }

    // 1. Load manifest version + expected edition versions.
    let manifest_raw = fs::read_to_string(&manifest_path)?;
    let manifest_val: serde_json::Value = serde_json::from_str(&manifest_raw)?;
    let manifest_version = manifest_val
        .get("manifest_version")
        .and_then(|v| v.as_u64())
        .ok_or("manifest missing valid manifest_version")?;
    let mut manifest_versions: HashMap<(String, String), i64> = HashMap::new();
    if let Some(books) = manifest_val.get("books").and_then(|v| v.as_array()) {
        for b in books {
            if let (Some(bid), Some(eid), Some(ver)) = (
                b.get("book_id").and_then(|v| v.as_str()),
                b.get("edition_id").and_then(|v| v.as_str()),
                b.get("version").and_then(|v| v.as_i64()),
            ) {
                manifest_versions.insert((bid.to_owned(), eid.to_owned()), ver);
            }
        }
    }

    // 2. Load authoritative catalog.db (read-only).
    let conn = Connection::open_with_flags(&catalog_path, OpenFlags::SQLITE_OPEN_READ_ONLY)?;
    let mut stmt = conn.prepare(
        "SELECT book_id, edition_id, version, is_hidden, rights_status FROM books",
    )?;
    let mut public_editions: HashSet<(String, String)> = HashSet::new();
    let mut public_book_ids: HashSet<String> = HashSet::new();
    let rows = stmt.query_map([], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, String>(1)?,
            r.get::<_, i64>(2)?,
            r.get::<_, i64>(3)?,
            r.get::<_, String>(4)?,
        ))
    })?;
    for row in rows {
        let (bid, eid, ver, is_hidden, rights) = row?;
        if is_hidden == 0 && is_public_rights(&rights) {
            if let Some(&mver) = manifest_versions.get(&(bid.clone(), eid.clone())) {
                if mver == ver {
                    public_book_ids.insert(bid.clone());
                    public_editions.insert((bid, eid));
                }
            }
        }
    }
    if public_editions.is_empty() {
        return Err("refusing to attest index: zero public verified editions in catalog".into());
    }

    // 3. Audit EVERY live document in the Tantivy index against exact (book_id, edition_id).
    let index = PassageSearchIndex::open_existing(&index_dir)?;
    let (doc_count, opstamp, indexed_editions) = index.audit_indexed_editions()?;
    if doc_count == 0 {
        return Err("refusing to attest empty Tantivy index".into());
    }
    for (bid, eid) in &indexed_editions {
        if !public_editions.contains(&(bid.clone(), eid.clone())) {
            return Err(format!(
                "refusing to attest index: non-public, hidden, or version-mismatched edition found in index: {bid}/{eid}"
            )
            .into());
        }
    }

    // 4. Hash catalog.db, meta.json, and EVERY immutable segment file.
    let catalog_db_sha256 = sha256_file_hex(&catalog_path)?;
    let meta_json_sha256 = sha256_file_hex(&meta_path)?;
    let mut segment_hashes: BTreeMap<String, String> = BTreeMap::new();
    for entry in fs::read_dir(&index_dir)? {
        let entry = entry?;
        if !entry.file_type()?.is_file() {
            continue;
        }
        let name = entry.file_name().to_string_lossy().into_owned();
        if name == "meta.json"
            || name == "index-attestation.json"
            || name == "index-attestation.sig"
            || name.starts_with(".tantivy-")
        {
            continue;
        }
        let digest = sha256_file_hex(&entry.path())?;
        segment_hashes.insert(name, digest);
    }
    if segment_hashes.is_empty() {
        return Err("refusing to attest index: no immutable segment files found".into());
    }

    // 5. Serialize canonical JSON and sign with Ed25519 (private key NEVER logged).
    let payload = IndexAttestationPayload {
        schema_version: "index-attestation-v1".to_owned(),
        public_only: true,
        generation: manifest_version,
        manifest_version,
        catalog_db_sha256,
        meta_json_sha256,
        segment_hashes,
        book_count: public_book_ids.len(),
        doc_count,
        opstamp,
        built_at_utc: format!("unix:{}", utc_iso8601_now()),
    };
    let payload_value = serde_json::to_value(&payload)?;
    let canonical = crypto_jcs::canonicalize_jcs(&payload_value)?;
    let payload_bytes = canonical.as_bytes();
    let payload_sha256 = hex::encode(Sha256::digest(payload_bytes));

    let signing_key = load_signing_key_hex(signing_key_file)?;
    let sig = signing_key.sign(payload_bytes);
    let env = IndexAttestationSignature {
        key_id: key_id.trim().to_owned(),
        algorithm: "Ed25519".to_owned(),
        payload_sha256,
        signature_b64: base64_encode_standard(&sig.to_bytes()),
    };
    let sig_bytes = serde_json::to_vec_pretty(&env)?;

    let attestation_path = index_dir.join("index-attestation.json");
    let signature_path = index_dir.join("index-attestation.sig");
    atomic_write_bytes(&attestation_path, payload_bytes)?;
    atomic_write_bytes(&signature_path, &sig_bytes)?;

    Ok(AttestationSummary {
        attestation_path,
        signature_path,
        manifest_version,
        book_count: payload.book_count,
        doc_count,
        segment_count: payload.segment_hashes.len(),
        opstamp,
    })
}
