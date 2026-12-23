use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
use thiserror::Error;

#[derive(Debug, Error, PartialEq, Eq)]
pub enum CryptoJcsError {
    #[error("RFC 8785 canonicalization failed: {0}")]
    Canonicalization(String),
    #[error("key id '{0}' is revoked")]
    KeyRevoked(String),
    #[error("unknown key id '{0}'")]
    UnknownKey(String),
    #[error("manifest expired (now={now_unix}, expires={expires_unix})")]
    ManifestExpired { now_unix: i64, expires_unix: i64 },
    #[error("manifest rollback detected: version {incoming} <= highest verified {highest}")]
    RollbackDetected { incoming: u64, highest: u64 },
    #[error("payload SHA-256 mismatch")]
    PayloadDigestMismatch,
    #[error("invalid Ed25519 signature")]
    InvalidSignature,
    #[error("db_identity mismatch: expected {expected:?}, found {found:?}")]
    DbIdentityMismatch { expected: String, found: String },
}

/// Canonicalize any JSON value strictly per RFC 8785 (JCS).
pub fn canonicalize_jcs(value: &serde_json::Value) -> Result<String, CryptoJcsError> {
    serde_json_canonicalizer::to_string(value)
        .map_err(|e| CryptoJcsError::Canonicalization(e.to_string()))
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex::encode(hasher.finalize())
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SignatureEnvelope {
    pub key_id: String,
    pub algorithm: String,
    pub manifest_version: u64,
    pub published_at_unix: i64,
    pub expires_at_unix: i64,
    pub payload_sha256: String,
    pub signature_b64: String,
}

/// Sign a canonicalized RFC 8785 JSON manifest payload using Ed25519.
pub fn sign_manifest(
    signing_key: &SigningKey,
    key_id: &str,
    manifest_version: u64,
    published_at_unix: i64,
    expires_at_unix: i64,
    payload: &serde_json::Value,
) -> Result<(String, SignatureEnvelope), CryptoJcsError> {
    let canonical = canonicalize_jcs(payload)?;
    let digest = sha256_hex(canonical.as_bytes());
    let sig: Signature = signing_key.sign(digest.as_bytes());
    let envelope = SignatureEnvelope {
        key_id: key_id.to_string(),
        algorithm: "Ed25519".to_string(),
        manifest_version,
        published_at_unix,
        expires_at_unix,
        payload_sha256: digest,
        signature_b64: B64.encode(sig.to_bytes()),
    };
    Ok((canonical, envelope))
}

/// Verify manifest against trust bundle, revocation list, freshness window, and anti-rollback state.
pub fn verify_manifest(
    payload: &serde_json::Value,
    envelope: &SignatureEnvelope,
    trusted_keys: &HashMap<String, VerifyingKey>,
    revoked_key_ids: &HashSet<String>,
    now_unix: i64,
    highest_verified_version: u64,
) -> Result<(), CryptoJcsError> {
    if revoked_key_ids.contains(&envelope.key_id) {
        return Err(CryptoJcsError::KeyRevoked(envelope.key_id.clone()));
    }
    let vk = trusted_keys
        .get(&envelope.key_id)
        .ok_or_else(|| CryptoJcsError::UnknownKey(envelope.key_id.clone()))?;

    // expires_at is exclusive: the manifest is invalid at the exact expiry second.
    if now_unix >= envelope.expires_at_unix {
        return Err(CryptoJcsError::ManifestExpired {
            now_unix,
            expires_unix: envelope.expires_at_unix,
        });
    }
    // A refresh must strictly advance the monotonic manifest version.
    if envelope.manifest_version <= highest_verified_version {
        return Err(CryptoJcsError::RollbackDetected {
            incoming: envelope.manifest_version,
            highest: highest_verified_version,
        });
    }

    let canonical = canonicalize_jcs(payload)?;
    let actual_digest = sha256_hex(canonical.as_bytes());
    if actual_digest != envelope.payload_sha256 {
        return Err(CryptoJcsError::PayloadDigestMismatch);
    }

    let sig_bytes = B64
        .decode(&envelope.signature_b64)
        .map_err(|_| CryptoJcsError::InvalidSignature)?;
    let sig = Signature::from_slice(&sig_bytes).map_err(|_| CryptoJcsError::InvalidSignature)?;
    vk.verify(actual_digest.as_bytes(), &sig)
        .map_err(|_| CryptoJcsError::InvalidSignature)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SessionContext {
    Guest,
    Authenticated { user_id: String },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DbIdentity {
    pub db_kind: String,
    pub owner_user_id: Option<String>,
}

/// Enforce strict Account A vs Account B vs Guest isolation on every SQLite DB open.
pub fn validate_db_identity(ctx: &SessionContext, id: &DbIdentity) -> Result<(), CryptoJcsError> {
    match (ctx, id.db_kind.as_str(), id.owner_user_id.as_deref()) {
        (SessionContext::Guest, "guest", None) => Ok(()),
        (SessionContext::Authenticated { user_id }, "user", Some(owner)) if owner == user_id => {
            Ok(())
        }
        _ => Err(CryptoJcsError::DbIdentityMismatch {
            expected: format!("{ctx:?}"),
            found: format!("{id:?}"),
        }),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::SigningKey;
    use serde_json::json;

    #[test]
    fn jcs_is_key_order_invariant_and_verifies_ed25519() {
        let sk = SigningKey::from_bytes(&[7u8; 32]);
        let vk = sk.verifying_key();
        let mut trust = HashMap::new();
        trust.insert("pub-2026-01".to_string(), vk);

        let p1 = json!({"b": 2, "a": 1});
        let p2 = json!({"a": 1, "b": 2});
        let (_, env) = sign_manifest(&sk, "pub-2026-01", 10, 1000, 2000, &p1).unwrap();

        assert!(verify_manifest(&p2, &env, &trust, &HashSet::new(), 1500, 9).is_ok());
        assert_eq!(
            verify_manifest(&p2, &env, &trust, &HashSet::new(), 1500, 11),
            Err(CryptoJcsError::RollbackDetected {
                incoming: 10,
                highest: 11
            })
        );
        assert_eq!(
            verify_manifest(&p2, &env, &trust, &HashSet::new(), 1500, 10),
            Err(CryptoJcsError::RollbackDetected {
                incoming: 10,
                highest: 10
            })
        );
        assert_eq!(
            verify_manifest(&p2, &env, &trust, &HashSet::new(), 2000, 9),
            Err(CryptoJcsError::ManifestExpired {
                now_unix: 2000,
                expires_unix: 2000
            })
        );
    }

    #[test]
    fn db_identity_blocks_cross_account_open() {
        let guest_ctx = SessionContext::Guest;
        let user_a_db = DbIdentity {
            db_kind: "user".to_string(),
            owner_user_id: Some("user-a".to_string()),
        };
        assert!(validate_db_identity(&guest_ctx, &user_a_db).is_err());
    }
}
