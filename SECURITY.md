# Security Policy

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report security issues privately via GitHub Security Advisories (if enabled on the repository) or directly to the repository maintainer (`@a-kabeer`) with:
- Affected component (`services/api`, `apps/mobile`, `apps/desktop`, `apps/web`, `crates/*`, or `tools/maktaba-ingest`)
- Reproduction steps or proof of concept
- Potential impact and any suggested remediation

We aim to acknowledge reports promptly and coordinate a fix before public disclosure.

## Non-Negotiable Security Guardrails

1. **Zero Secrets in Git**
   - Never commit `.env` files, database passwords, `SERVER_OTP_PEPPER`, Ed25519 private keys, Android upload keystores, Desktop code-signing certificates, or SMTP credentials.
   - Automated CI (`compliance-gates` in `.github/workflows/ci.yml`) rejects tracked `.env` files.

2. **Cryptographic Signing & Key Rotation**
   - Catalog manifests are canonicalized with RFC 8785 JCS and signed with Ed25519 (`crates/crypto-jcs`).
   - Production Ed25519 signing keys must be stored offline/in a vault separate from the API host and rotated using versioned `kid` identifiers.
   - Access tokens use short-lived Ed25519 JWTs (10–15 min); refresh tokens are 256-bit CSPRNG opaque tokens stored as SHA-256 hashes with atomic rotation and `family_id` replay revocation.

3. **Account Deletion & Privacy Boundaries**
   - Deleted accounts are tracked in an off-database keyed HMAC tombstone ledger (`BACKUP_TOMBSTONE_PEPPER`, `REFRESH_TOMBSTONE_PEPPER`) so PostgreSQL backup restores never resurrect deleted accounts.
   - Never log OTP codes, refresh tokens, SMTP passwords, or raw secrets.

4. **Print Verification (`AMD-02`) & Corpus Rights**
   - Print-verified badges (`موافق للمطبوع`) fail closed unless all six provenance and signature checks pass.
   - Encrypted legacy sources are never bypassed; only authorized, unencrypted exports may be ingested offline.

## Operational References

- Environment inventory, backup encryption, and key rotation: [`docs/03_deployment_and_ops_runbook.md`](docs/03_deployment_and_ops_runbook.md)
- Release signing and CI security gates: [`docs/05_ci_cd_and_release_signing.md`](docs/05_ci_cd_and_release_signing.md)
