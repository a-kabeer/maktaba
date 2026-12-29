# Import & Redaction Note — Maktaba Shamila AI Knowledge Base

This reference package (`docs/reference/shamila-kb/`) was imported from `Maktaba-Shamila-AI-Knowledge-Base.zip` (`131/131` files verified against upstream `metadata/SHA256SUMS.txt` with `0` mismatches) as a design and behavioral reference for **Maktabatul Kabeer** (tracked in Itsaplan project `MKB`).

## Adjustments Applied Before Commit
1. **PII & Local Path Redaction:**
   - Replaced personal email address with `[REDACTED_EMAIL]` in `FEATURE-CATALOG.md` and `LIMITATIONS-AND-UNKNOWN.md`.
   - Replaced local Windows installation paths with `[LOCAL_SHAMELA_EXE]` / `[LOCAL_SHAMELA_BIN]` in `APPLICATION-OVERVIEW.md` and `AUDIT-PROGRESS.md`.
2. **Binary Screenshot Exclusion:**
   - The `100` PNG screenshots (`19.34 MB` uncompressed) were intentionally omitted from git to avoid bloating repository history. Their complete index remains available in `metadata/screenshot-manifest.csv`, and `metadata/SHA256SUMS.txt` is preserved verbatim from the original archive for provenance.
