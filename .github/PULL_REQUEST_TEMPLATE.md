## Summary

<!-- Briefly describe what this PR changes and why. -->

## Linked Docs / Milestones

- Tracker item(s) in `docs/PROGRESS_TRACKER.md`: <!-- e.g. M-06, TB-1, or N/A -->

## Verification

- [ ] `go vet ./... && go test ./...` (`services/api`) — or N/A
- [ ] `cargo test --workspace` (repo root) — or N/A
- [ ] `npm run build` (`apps/desktop` and/or `apps/web`) — or N/A
- [ ] `flutter analyze --no-pub && flutter test --no-pub` (`apps/mobile`) — or N/A
- [ ] All 8 GitHub Actions CI jobs pass (`api-contract`, `go-api`, `desktop`, `web`, `mobile`, `rust-workspace`, `postgres-schema`, `compliance-gates`)

## Project Guardrails

- [ ] No secrets, `.env` files, private keys, or corpus binaries committed
- [ ] No SQLite `FTS5` added to `schemas/` or active code (Tantivy-only search)
- [ ] No forbidden fonts (`Noto Nastaliq Urdu`, `Jameel Noori`) added to `config/` or `apps/`
- [ ] User-facing copy follows Urdu-first zero-jargon rules (`docs/00_product_workflow_and_copy_guide.md`)
- [ ] `docs/PROGRESS_TRACKER.md` updated if milestone status changed
