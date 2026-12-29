# Maktabatul Kabeer — OCR Model, Runtime & Data License Manifest (M1)

- **Date:** 2026-12-26
- **Machine-Readable Companion:** [model-and-data-licenses.json](./model-and-data-licenses.json)
- **Operating Mode:** 100% offline at inference time (outbound network unused; zero cloud OCR APIs).
- **Font Policy Compliance:** Direct-bundled SIL OFL 1.1 only (`Mehr Nastaliq Web`, `Amiri`, `Noto Sans Arabic`, `Inter`). Zero `Noto Nastaliq Urdu`, zero `Jameel Noori Nastaleeq`.

> [!WARNING]
> **AGPL-3.0 Flag (`pymupdf`):** PyMuPDF (`fitz` / `pymupdf 2.3`) is dual-licensed **AGPL-3.0 / Commercial Artifex**. Running it internally on an offline ingestion workstation does not distribute it inside client apps, **but** any server-side redistribution or proprietary bundling requires legal review or substitution with a permissively licensed renderer (e.g., `pypdfium2` Apache-2.0/BSD-3-Clause or `pdftoppm`).
>
> **Accuracy ≠ Approval:** License approval (`approved_prod` / `research_only` / `rejected`) is independent from the M1 accuracy gate (`Nastaliq CER <= 5%`). See [m1-smoke-test-report.md](./m1-smoke-test-report.md) for measured Go/No-Go status.

---

## 1. Provisioned Runtime Binaries, Models & Python Libraries

| Component | Version / Pinned Commit | License (SPDX) | Commercial / Redistribution Notes | Local SHA-256 | Approval State |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Tesseract OCR** (`tesseract.exe`) | `5.5.6.20261219` (`winget: tesseract-ocr.tesseract`) | `Apache-2.0` | Permissive commercial & offline use; retain NOTICE/LICENSE. | `42ed3dd8b7daabf76e08235377090c002b8991a7febe1c4bd894b6cd467d8253` | `approved_prod` *(engine binary only; accuracy gated separately)* |
| **`urd_naw.traineddata`** (`tessdata_contrib`) | Commit `1b7ada6f9ed0e165f06b3212500e1433fdf4dfc7` (`2025-04-18`) | `Apache-2.0` | Permissive weight license; note upstream README links an external 12,748-pair Google Drive dataset whose underlying source/font rights are **not** independently audited. | `1dc7a5eae96b7fc1834332681be8cc3d9cdab4c93a8f03ba9c0837106abbf207` (`7,747,460` B) | `research_only` *(pending M1 accuracy gate & dataset provenance note)* |
| **`urd.traineddata`** (`tessdata_best`) | Commit `e12c65a915945e4c28e237a9b52bc4a8f39a0cec` (`2024-03-09`) | `Apache-2.0` | Official Tesseract LSTM baseline; retain Apache-2.0 NOTICE. | `65af3f6e50a3c3df15d7b405aab5d467e53433207745c8f5be5b8ff1a58a67c8` (`7,994,323` B) | `research_only` *(baseline control)* |
| **`ara.traineddata`** (`tessdata_best`) | Commit `e12c65a915945e4c28e237a9b52bc4a8f39a0cec` (`2024-03-09`) | `Apache-2.0` | Official Tesseract Arabic LSTM baseline; retain Apache-2.0 NOTICE. | `ab9d157d8e38ca00e7e39c7d5363a5239e053f5b0dbdb3167dde9d8124335896` (`12,603,724` B) | `research_only` *(Arabic/negative control for Urdu)* |
| **`jsonschema`** | `4.26.0` | `MIT` | Permissive; Draft 2020-12 schema validation. | *(PyPI wheel)* | `approved_prod` |
| **`pillow`** | `13.0.0` | `MIT-CMU` | Permissive; image utilities (note `raqm` HarfBuzz not bundled in wheel). | *(PyPI wheel)* | `approved_prod` |
| **`psutil`** | `7.2.2` | `BSD-3-Clause` | Permissive; peak RSS/process telemetry. | *(PyPI wheel)* | `approved_prod` |
| **`pymupdf` (`fitz`)** | `2.3` | `AGPL-3.0` / Commercial | **Flag:** Offline internal workstation audit/render only; do not redistribute in proprietary builds without commercial license or swap to `pypdfium2`. | *(pre-installed)* | `research_only` |
| **`MehrNastaliqWeb.ttf`** | Local bundled (`apps/desktop/public/fonts/`) | `SIL OFL 1.1` | Locked Urdu font (used for Issue #18532 synthetic fixture rendering). | *(repo asset)* | `approved_prod` |
| **`Amiri-Regular.ttf`** | Local bundled (`apps/desktop/public/fonts/`) | `SIL OFL 1.1` | Locked Arabic reading font (used for Issue #18532 synthetic fixture rendering). | *(repo asset)* | `approved_prod` |

## 2. Archived / Unprovisioned / Quarantined Candidates

| Component | License | Status | Notes |
| :--- | :--- | :--- | :--- |
| **PaddleOCR PP-OCRv5 / `arabic_PP-OCRv5_mobile_rec`** | `Apache-2.0` | `research_only` *(provision blocked on host)* | Negative control for Issue #18532 (`https://github.com/PaddlePaddle/PaddleOCR/issues/18532`). Isolated Python 3.12 venv install (`paddlepaddle==3.3.1`, `paddleocr==3.8.0`) failed resolving `aiohttp>=3.8.0` via PyPI (transient mirror/network failure). Do not treat as approved production Urdu recognizer. |
| **UTRNet** | `CC BY-NC-SA 4.0` | `rejected` | Non-commercial license — **blocked from production** without written commercial permission. |
| **Surya 2.5** | Modified `OpenRAIL-M` | `research_only` | Layout-only experiment; weight restrictions require explicit legal clearance before any production dependency. |
| **`PuristanLabs1/urdu-ocr-1M`** | Dataset card license *(underlying text/fonts unresolved)* | `research_only` | Image/text dataset only (not ready weights). Must clear C4/MC4 text provenance and `Jameel Noori Nastaleeq` font licensing before any commercial Tier 3 training. |
