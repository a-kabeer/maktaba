use crypto_jcs::{sign_manifest, CryptoJcsError, SignatureEnvelope};
use ed25519_dalek::SigningKey;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DbArtifactEntry {
    pub url: String,
    pub sha256_zst: String,
    pub sha256_raw: String,
    pub compressed_bytes: u64,
    pub uncompressed_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PdfArtifactEntry {
    pub url: String,
    pub sha256_raw: String,
    pub size_bytes: u64,
    pub page_count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CoverArtifactEntry {
    pub url: String,
    pub sha256_raw: String,
    pub size_bytes: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BookManifestEntry {
    pub book_id: String,
    pub edition_id: String,
    pub version: u32,
    pub book_format: String,
    pub is_print_verified: bool,
    pub db_artifact: Option<DbArtifactEntry>,
    pub pdf_artifact: Option<PdfArtifactEntry>,
    #[serde(default)]
    pub cover_artifact: Option<CoverArtifactEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogManifestPayload {
    pub manifest_version: u64,
    pub catalog_db: DbArtifactEntry,
    pub books: Vec<BookManifestEntry>,
}

pub fn build_and_sign_manifest(
    signing_key: &SigningKey,
    key_id: &str,
    published_at_unix: i64,
    expires_at_unix: i64,
    payload: &CatalogManifestPayload,
) -> Result<(String, SignatureEnvelope), CryptoJcsError> {
    let val = serde_json::to_value(payload)
        .map_err(|e| CryptoJcsError::Canonicalization(e.to_string()))?;
    sign_manifest(
        signing_key,
        key_id,
        payload.manifest_version,
        published_at_unix,
        expires_at_unix,
        &val,
    )
}
