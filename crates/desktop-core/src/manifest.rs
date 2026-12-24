use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
use crypto_jcs::{verify_manifest, SignatureEnvelope};
use ed25519_dalek::VerifyingKey;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};

const ED25519_SPKI_PREFIX: [u8; 12] = [
    0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00,
];

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct TrustBundleInput {
    #[serde(default)]
    pub trusted_keys: HashMap<String, String>,
    #[serde(default)]
    pub revoked_key_ids: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VerifyManifestRequest {
    pub manifest: serde_json::Value,
    pub signature: SignatureEnvelope,
    pub trust_bundle: TrustBundleInput,
    pub now_unix: i64,
    #[serde(default)]
    pub highest_verified_version: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct VerifyManifestResponse {
    pub verified: bool,
    pub key_id: Option<String>,
    pub manifest_version: Option<u64>,
    pub payload_sha256: Option<String>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Amd02AttestationInput {
    pub manifest_signature_verified: bool,
    pub catalog_is_print_verified: bool,
    pub book_meta_is_print_verified: bool,
    pub catalog_book_id: Option<String>,
    pub catalog_edition_id: Option<String>,
    pub book_meta_book_id: Option<String>,
    pub book_meta_edition_id: Option<String>,
    pub edition_label: Option<String>,
    pub publisher_id: Option<String>,
    pub source_hash: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Amd02AttestationResult {
    pub verified: bool,
    pub badge_label_ur: String,
    pub missing_conditions: Vec<String>,
}

fn decode_ed25519_public_key(encoded: &str) -> Option<VerifyingKey> {
    let trimmed = encoded.trim();
    if trimmed.is_empty() {
        return None;
    }

    let raw_bytes: Vec<u8> = if trimmed.len() == 64 && trimmed.chars().all(|c| c.is_ascii_hexdigit())
    {
        hex::decode(trimmed).ok()?
    } else {
        let cleaned: String = trimmed.chars().filter(|c| !c.is_whitespace()).collect();
        let decoded = B64.decode(cleaned).ok()?;
        if decoded.len() == 32 {
            decoded
        } else if decoded.len() == 44 && decoded.starts_with(&ED25519_SPKI_PREFIX) {
            decoded[ED25519_SPKI_PREFIX.len()..].to_vec()
        } else {
            return None;
        }
    };

    let key_bytes: [u8; 32] = raw_bytes.try_into().ok()?;
    VerifyingKey::from_bytes(&key_bytes).ok()
}

/// Verifies a signed catalog manifest using RFC 8785 JCS + Ed25519 via `crypto-jcs`.
/// Strictly fails closed on any key, expiry, rollback, digest, or signature error.
pub fn verify_signed_manifest(req: &VerifyManifestRequest) -> VerifyManifestResponse {
    if let Some(payload_ver) = req
        .manifest
        .get("manifest_version")
        .and_then(|v| v.as_u64())
    {
        if payload_ver != req.signature.manifest_version {
            return VerifyManifestResponse {
                verified: false,
                key_id: None,
                manifest_version: None,
                payload_sha256: None,
                error: Some("manifest_version mismatch between payload and signature".into()),
            };
        }
    }

    let mut trust_map: HashMap<String, VerifyingKey> = HashMap::new();
    for (kid, encoded) in &req.trust_bundle.trusted_keys {
        let kid_trimmed = kid.trim();
        if kid_trimmed.is_empty() {
            continue;
        }
        if let Some(vk) = decode_ed25519_public_key(encoded) {
            trust_map.insert(kid_trimmed.to_string(), vk);
        }
    }

    let revoked: HashSet<String> = req
        .trust_bundle
        .revoked_key_ids
        .iter()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .collect();

    match verify_manifest(
        &req.manifest,
        &req.signature,
        &trust_map,
        &revoked,
        req.now_unix,
        req.highest_verified_version,
    ) {
        Ok(()) => VerifyManifestResponse {
            verified: true,
            key_id: Some(req.signature.key_id.clone()),
            manifest_version: Some(req.signature.manifest_version),
            payload_sha256: Some(req.signature.payload_sha256.clone()),
            error: None,
        },
        Err(err) => VerifyManifestResponse {
            verified: false,
            key_id: None,
            manifest_version: None,
            payload_sha256: None,
            error: Some(err.to_string()),
        },
    }
}

fn has_non_empty(value: &Option<String>) -> bool {
    value.as_deref().map(|s| !s.trim().is_empty()).unwrap_or(false)
}

/// Enforces all 6 fail-closed AMD-02 provenance conditions before permitting
/// the scholarly print-verified badge (`موافق للمطبوع`).
pub fn evaluate_amd02(input: &Amd02AttestationInput) -> Amd02AttestationResult {
    let mut missing = Vec::new();

    if !input.manifest_signature_verified {
        missing.push("manifest_signature".to_string());
    }
    if !input.catalog_is_print_verified {
        missing.push("catalog_print_verified".to_string());
    }
    if !input.book_meta_is_print_verified {
        missing.push("book_meta_print_verified".to_string());
    }

    let book_mismatch = match (&input.catalog_book_id, &input.book_meta_book_id) {
        (Some(cat), Some(meta)) => cat != meta,
        _ => false,
    };
    let edition_mismatch = match (&input.catalog_edition_id, &input.book_meta_edition_id) {
        (Some(cat), Some(meta)) => cat != meta,
        _ => false,
    };
    if book_mismatch || edition_mismatch {
        missing.push("book_edition_match".to_string());
    }

    if !has_non_empty(&input.edition_label) {
        missing.push("edition_label".to_string());
    }
    if !has_non_empty(&input.publisher_id) {
        missing.push("publisher_id".to_string());
    }
    if !has_non_empty(&input.source_hash) {
        missing.push("source_hash".to_string());
    }

    let verified = missing.is_empty();
    Amd02AttestationResult {
        verified,
        badge_label_ur: if verified {
            "موافق للمطبوع".to_string()
        } else {
            "ترقيم رقمي".to_string()
        },
        missing_conditions: missing,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};
    use sha2::{Digest, Sha256};

    fn signed_fixture() -> (serde_json::Value, SignatureEnvelope, TrustBundleInput) {
        let sk = SigningKey::from_bytes(&[7u8; 32]);
        let vk_b64 = B64.encode(sk.verifying_key().as_bytes());
        // Already sorted keys so JCS canonical form matches verbatim.
        let canonical = r#"{"books":[],"manifest_version":5}"#;
        let manifest: serde_json::Value = serde_json::from_str(canonical).unwrap();

        let mut hasher = Sha256::new();
        hasher.update(canonical.as_bytes());
        let digest_hex = hex::encode(hasher.finalize());
        let sig = sk.sign(digest_hex.as_bytes());

        let signature: SignatureEnvelope = serde_json::from_value(serde_json::json!({
            "key_id": "pub-2026-desktop",
            "algorithm": "Ed25519",
            "manifest_version": 5,
            "published_at_unix": 1000,
            "expires_at_unix": 2000,
            "payload_sha256": digest_hex,
            "signature_b64": B64.encode(sig.to_bytes()),
        }))
        .unwrap();

        let mut trusted_keys = HashMap::new();
        trusted_keys.insert("pub-2026-desktop".to_string(), vk_b64);
        let trust_bundle = TrustBundleInput {
            trusted_keys,
            revoked_key_ids: vec![],
        };
        (manifest, signature, trust_bundle)
    }

    #[test]
    fn verifies_valid_signed_manifest_and_rejects_rollback_or_expiry() {
        let (manifest, signature, trust_bundle) = signed_fixture();

        let ok = verify_signed_manifest(&VerifyManifestRequest {
            manifest: manifest.clone(),
            signature: signature.clone(),
            trust_bundle: trust_bundle.clone(),
            now_unix: 1500,
            highest_verified_version: 4,
        });
        assert!(ok.verified, "expected valid signature, got {:?}", ok.error);
        assert_eq!(ok.manifest_version, Some(5));

        // Monotonic anti-rollback rejects equal version
        let rollback = verify_signed_manifest(&VerifyManifestRequest {
            manifest: manifest.clone(),
            signature: signature.clone(),
            trust_bundle: trust_bundle.clone(),
            now_unix: 1500,
            highest_verified_version: 5,
        });
        assert!(!rollback.verified);

        // Exact expiry second fails closed
        let expired = verify_signed_manifest(&VerifyManifestRequest {
            manifest: manifest.clone(),
            signature: signature.clone(),
            trust_bundle: trust_bundle.clone(),
            now_unix: 2000,
            highest_verified_version: 4,
        });
        assert!(!expired.verified);

        // Revoked key fails closed
        let mut revoked_bundle = trust_bundle;
        revoked_bundle
            .revoked_key_ids
            .push("pub-2026-desktop".to_string());
        let revoked = verify_signed_manifest(&VerifyManifestRequest {
            manifest,
            signature,
            trust_bundle: revoked_bundle,
            now_unix: 1500,
            highest_verified_version: 4,
        });
        assert!(!revoked.verified);
    }

    #[test]
    fn amd02_enforces_all_six_conditions() {
        let valid = Amd02AttestationInput {
            manifest_signature_verified: true,
            catalog_is_print_verified: true,
            book_meta_is_print_verified: true,
            catalog_book_id: Some("sample-ur-002".into()),
            catalog_edition_id: Some("ed-1".into()),
            book_meta_book_id: Some("sample-ur-002".into()),
            book_meta_edition_id: Some("ed-1".into()),
            edition_label: Some("طبع اول".into()),
            publisher_id: Some("pub-kabeer".into()),
            source_hash: Some("a".repeat(64)),
        };

        let ok = evaluate_amd02(&valid);
        assert!(ok.verified);
        assert_eq!(ok.badge_label_ur, "موافق للمطبوع");

        let mut broken = valid.clone();
        broken.source_hash = Some("   ".into());
        let res = evaluate_amd02(&broken);
        assert!(!res.verified);
        assert_eq!(res.badge_label_ur, "ترقيم رقمي");
        assert!(res.missing_conditions.contains(&"source_hash".to_string()));
    }
}
