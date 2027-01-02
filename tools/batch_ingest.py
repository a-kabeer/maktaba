#!/usr/bin/env python3
"""
Batch ingest wrapper for Maktabatul Kabeer Converter v4 output folders.

Reads every subfolder containing `authorized-export.json` + `metadata.json`
in deterministic sorted order:
  1. Fail-closed rights check (NEVER modifies `rights_status`).
  2. Resolves PDF beside `metadata.json`; skips `pdf_only` books with missing PDF.
  3. Idempotent / resume check against `books/{book_id}/{edition_id}/v{version}/book.db.zst`
     and `manifests/catalog-v1.json`.
  4. Calls `maktaba-ingest catalog-upsert` (idempotent INSERT OR IGNORE).
  5. Calls `maktaba-ingest ingest` (with `--pdf` when a PDF exists in the folder).
  6. Never stops the batch on a single-book failure; records exact error + summary report.
"""

from __future__ import annotations

import argparse
import atexit
import contextlib
import hashlib
import sqlite3
import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

PUBLIC_RIGHTS = {"public_domain", "authorized_partner", "open_license"}
SAFE_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")


def derive_book_id(folder_name: str, metadata: dict) -> str:
    info = metadata.get("information") or {}
    mjbn = info.get("MJBN")
    if mjbn is not None and str(mjbn).strip().isdigit():
        return f"mj-{str(mjbn).strip()}"
    leading = re.match(r"^(\d+)", folder_name)
    if leading:
        return f"mj-{leading.group(1)}"
    slug = re.sub(r"[^A-Za-z0-9_-]+", "-", folder_name).strip("-_")
    if slug and SAFE_ID_RE.match(slug):
        return slug
    raise ValueError(f"cannot derive safe ASCII book_id from folder '{folder_name}'")


def resolve_category_name(metadata: dict) -> str | None:
    info = metadata.get("information") or {}
    mjcn = info.get("MJCN")
    categories = metadata.get("categories") or []
    for cat in categories:
        if mjcn is not None and str(cat.get("MJCN")) == str(mjcn):
            name = (cat.get("Name") or "").strip()
            if name:
                return name
    if categories:
        name = (categories[-1].get("Name") or "").strip()
        if name:
            return name
    return None


def resolve_pdf_path(folder: Path, metadata: dict) -> Path | None:
    pdf_name = metadata.get("pdf_file")
    if isinstance(pdf_name, str) and pdf_name.strip():
        candidate = folder / pdf_name.strip()
        if candidate.is_file():
            return candidate
    pdfs = sorted(p for p in folder.iterdir() if p.is_file() and p.suffix.lower() == ".pdf")
    if len(pdfs) == 1:
        return pdfs[0]
    return None


def resolve_cover_path(folder: Path, metadata: dict) -> Path | None:
    cover_name = metadata.get("cover_file")
    if isinstance(cover_name, str) and cover_name.strip():
        candidate = folder / cover_name.strip()
        if candidate.is_file():
            return candidate
    for ext in (".jpg", ".jpeg", ".png", ".webp"):
        candidate = folder / f"cover{ext}"
        if candidate.is_file():
            return candidate
    return None


def load_manifest_entries(output_dir: Path) -> dict[tuple[str, str, int], dict]:
    manifest_path = output_dir / "manifests" / "catalog-v1.json"
    if not manifest_path.is_file():
        return {}
    try:
        data = json.loads(manifest_path.read_text(encoding="utf-8"))
        entries: dict[tuple[str, str, int], dict] = {}
        for item in data.get("books", []):
            key = (str(item.get("book_id")), str(item.get("edition_id")), int(item.get("version", 0)))
            entries[key] = item
        return entries
    except Exception:
        return {}


def is_already_ingested(
    output_dir: Path,
    manifest_entries: dict[tuple[str, str, int], dict],
    book_id: str,
    edition_id: str,
    version: int,
    expect_pdf: bool,
    expect_cover: bool = False,
) -> bool:
    book_dir = output_dir / "books" / book_id / edition_id / f"v{version}"
    if not (book_dir / "book.db.zst").is_file():
        return False
    entry = manifest_entries.get((book_id, edition_id, version))
    if not entry:
        return False
    artifact = entry.get("db_artifact") or {}
    if artifact.get("compressed_bytes") != (book_dir / "book.db.zst").stat().st_size:
        return False
    catalog = output_dir / "catalog" / "catalog.db"
    if not catalog.is_file() or not (output_dir / "tantivy_index" / "passages" / "meta.json").is_file():
        return False
    try:
        with contextlib.closing(sqlite3.connect(catalog.resolve().as_uri() + "?mode=ro", uri=True)) as db:
            row = db.execute("SELECT version, db_zst_sha256 FROM books WHERE book_id=? AND edition_id=?", (book_id, edition_id)).fetchone()
        if row != (version, artifact.get("sha256_zst")):
            return False
    except sqlite3.Error:
        return False
    if bool(entry.get("pdf_artifact")) != expect_pdf or bool(entry.get("cover_artifact")) != expect_cover:
        return False
    if expect_pdf:
        if not (book_dir / "book.pdf").is_file():
            return False
        if entry["pdf_artifact"].get("size_bytes") != (book_dir / "book.pdf").stat().st_size:
            return False
    if expect_cover:
        cover_art = entry.get("cover_artifact")
        if not cover_art:
            return False
        cover_url = str(cover_art.get("url") or "")
        cover_file = output_dir / Path(cover_url)
        if not cover_url or not cover_file.is_file() or cover_art.get("size_bytes") != cover_file.stat().st_size:
            return False
    return True


def catalog_needs_finalize(output_dir: Path) -> bool:
    try:
        payload = json.loads((output_dir / "manifests" / "catalog-v1.json").read_text(encoding="utf-8"))
        entry = payload["catalog_db"]
        compressed = output_dir / "catalog" / "catalog.db.zst"
        raw = output_dir / "catalog" / "catalog.db"
        return (not entry.get("sha256_zst") or not compressed.is_file()
                or compressed.stat().st_size != entry.get("compressed_bytes")
                or raw.stat().st_mtime_ns > compressed.stat().st_mtime_ns)
    except (OSError, ValueError, KeyError, TypeError):
        return True


def atomic_text(path: Path, value: str) -> None:
    tmp = path.with_name(path.name + ".tmp")
    with tmp.open("w", encoding="utf-8") as handle:
        handle.write(value)
        handle.flush()
        os.fsync(handle.fileno())
    os.replace(tmp, path)


def acquire_batch_lock(path: Path):
    """OS releases the advisory lock after a process crash; no stale PID cleanup."""
    handle = path.open("a+b")
    try:
        if os.name == "nt":
            import msvcrt
            if path.stat().st_size == 0:
                handle.write(b"0")
                handle.flush()
            handle.seek(0)
            msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        return handle
    except BaseException:
        handle.close()
        raise


def run_cmd(cmd: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")


def default_ingest_bin() -> Path:
    repo_root = Path(__file__).resolve().parent.parent
    exe = "maktaba-ingest.exe" if os.name == "nt" else "maktaba-ingest"
    return repo_root / "target" / "release" / exe


def main() -> int:
    parser = argparse.ArgumentParser(description="Idempotent batch ingest wrapper for converter v4 output folders.")
    parser.add_argument("--input", required=True, type=Path, help="Converter output root folder containing book subfolders.")
    parser.add_argument("--output", required=True, type=Path, help="Target data output folder (books/, tantivy_index/, manifests/, catalog/catalog.db).")
    parser.add_argument("--ingest-bin", type=Path, default=default_ingest_bin(), help="Path to maktaba-ingest binary.")
    parser.add_argument("--edition-id", default="ed-1", help="Edition ID applied to ingested books (default: ed-1).")
    parser.add_argument("--version", type=int, default=1, help="Artifact version >= 1 (default: 1).")
    parser.add_argument("--zstd-level", type=int, default=6, help="Zstd compression level (default: 6; use 19 for maximum compression).")
    parser.add_argument("--signing-key-file", type=Path, default=None, help="Optional Ed25519 signing key hex file.")
    parser.add_argument("--key-id", default=None, help="Optional signing key_id.")
    parser.add_argument("--valid-days", type=int, default=90, help="Manifest validity days when signing.")
    parser.add_argument("--report-file", type=Path, default=None, help="Optional JSON report path (default: <output>/batch-ingest-report.json).")
    parser.add_argument("--force", action="store_true", help="Re-ingest even if book.db.zst and manifest entry already exist.")
    args = parser.parse_args()

    input_dir: Path = args.input.resolve()
    output_dir: Path = args.output.resolve()
    ingest_bin: Path = args.ingest_bin.resolve()

    if not input_dir.is_dir():
        print(f"ERROR: input directory not found: {input_dir}", file=sys.stderr)
        return 2
    if not ingest_bin.is_file():
        print(f"ERROR: maktaba-ingest binary not found: {ingest_bin}", file=sys.stderr)
        return 2
    if bool(args.signing_key_file) != bool(args.key_id):
        print("ERROR: --signing-key-file and --key-id must be passed together.", file=sys.stderr)
        return 2

    if not SAFE_ID_RE.fullmatch(args.edition_id) or args.version < 1 or args.version > 2**32-1:
        print("ERROR: invalid edition-id or version", file=sys.stderr)
        return 2
    output_dir.mkdir(parents=True, exist_ok=True)
    state_dir = output_dir / ".ingest-state"
    state_dir.mkdir(exist_ok=True)
    try:
        lock = acquire_batch_lock(state_dir / "batch.lock")
    except OSError as exc:
        print(f"ERROR: output is locked: {exc}", file=sys.stderr)
        return 2
    atexit.register(lock.close)
    pending_dir = state_dir / "pending"
    pending_dir.mkdir(exist_ok=True)
    dirty = state_dir / "needs-finalize"
    catalog_db = output_dir / "catalog" / "catalog.db"
    report_path = args.report_file or (output_dir / "batch-ingest-report.json")
    manifest_entries = load_manifest_entries(output_dir)

    candidates = [
        p for p in sorted(input_dir.iterdir(), key=lambda x: x.name)
        if p.is_dir() and (p / "authorized-export.json").is_file() and (p / "metadata.json").is_file()
    ]

    results: list[dict] = []
    ingested = skipped = failed = 0
    seen = set()

    for folder in candidates:
        export_path = folder / "authorized-export.json"
        meta_path = folder / "metadata.json"
        record = {
            "folder": folder.name,
            "book_id": None,
            "book_format": None,
            "pdf_attached": False,
            "cover_attached": False,
            "status": "unknown",
            "reason": "",
        }
        try:
            metadata = json.loads(meta_path.read_text(encoding="utf-8"))
            export = json.loads(export_path.read_text(encoding="utf-8"))
            book_id = derive_book_id(folder.name, metadata)
            book_format = str(export.get("book_format") or metadata.get("book_format") or "unicode")
            rights_status = str(export.get("rights_status") or "").strip()

            record["book_id"] = book_id
            record["book_format"] = book_format
            if not SAFE_ID_RE.fullmatch(book_id):
                raise ValueError("invalid book ID")
            if book_id in seen:
                raise ValueError("duplicate book ID in input; use one source folder per book")
            seen.add(book_id)
            pending = pending_dir / (hashlib.sha256(json.dumps([book_id, args.edition_id, args.version]).encode()).hexdigest() + ".json")

            # 1) Fail-closed rights check (wrapper NEVER mutates rights_status).
            if rights_status not in PUBLIC_RIGHTS:
                skipped += 1
                record["status"] = "skipped"
                record["reason"] = f"rights_status='{rights_status}' (fail-closed)"
                results.append(record)
                print(f"[SKIP]   {book_id} ({book_format}) :: {record['reason']}")
                continue

            # 2) Resolve PDF if present; skip pdf_only if missing.
            pdf_path = resolve_pdf_path(folder, metadata)
            if book_format == "pdf_only" and pdf_path is None:
                skipped += 1
                record["status"] = "skipped"
                record["reason"] = "missing_pdf for pdf_only book"
                results.append(record)
                print(f"[SKIP]   {book_id} ({book_format}) :: {record['reason']}")
                continue

            expect_pdf = pdf_path is not None
            cover_path = resolve_cover_path(folder, metadata)
            expect_cover = cover_path is not None

            # 3) Idempotent resume check.
            if not args.force and not pending.exists() and is_already_ingested(
                output_dir,
                manifest_entries,
                book_id,
                args.edition_id,
                args.version,
                expect_pdf,
                expect_cover,
            ):
                skipped += 1
                record["status"] = "skipped"
                record["pdf_attached"] = expect_pdf
                record["cover_attached"] = expect_cover
                record["reason"] = "already_ingested"
                results.append(record)
                print(f"[SKIP]   {book_id} ({book_format}) :: already_ingested")
                continue

            # Persist a retry marker BEFORE mutating any shared artifact.
            atomic_text(dirty, "batch not finalized\n")
            atomic_text(pending, json.dumps({"book_id": book_id, "edition_id": args.edition_id, "version": args.version, "folder": folder.name}))

            # 4) Idempotent author/category upsert into canonical catalog.db.
            info = metadata.get("information") or {}
            author_id = (export.get("author_id") or "").strip() or None
            category_id = (export.get("category_id") or "").strip() or None
            author_name_ur = (info.get("ANAME") or "").strip() or None
            category_name_ur = resolve_category_name(metadata)

            if author_id or category_id:
                upsert_cmd = [str(ingest_bin), "catalog-upsert", "--catalog-db", str(catalog_db)]
                if author_id:
                    upsert_cmd += ["--author-id", author_id]
                    if author_name_ur:
                        upsert_cmd += ["--author-name-ur", author_name_ur]
                if category_id:
                    upsert_cmd += ["--category-id", category_id]
                    if category_name_ur:
                        upsert_cmd += ["--category-name-ur", category_name_ur]
                up = run_cmd(upsert_cmd)
                if up.returncode != 0:
                    failed += 1
                    record["status"] = "failed"
                    record["reason"] = f"catalog-upsert failed: {(up.stderr or up.stdout).strip()}"
                    results.append(record)
                    print(f"[FAIL]   {book_id} ({book_format}) :: {record['reason']}")
                    continue

            # 5) Ingest book (with --pdf/--cover when present; defer catalog.db.zst pack to batch end).
            ingest_cmd = [
                str(ingest_bin),
                "ingest",
                "--input", str(export_path),
                "--book-id", book_id,
                "--edition-id", args.edition_id,
                "--version", str(args.version),
                "--output", str(output_dir),
                "--zstd-level", str(args.zstd_level),
                "--skip-catalog-pack",
            ]
            if pdf_path is not None:
                ingest_cmd += ["--pdf", str(pdf_path)]
                record["pdf_attached"] = True
            if cover_path is not None:
                ingest_cmd += ["--cover", str(cover_path)]
                record["cover_attached"] = True
            # Sign only the finalized bundle; intermediate drafts are not publishable.
            del export

            t0 = time.monotonic()
            res = run_cmd(ingest_cmd)
            elapsed = time.monotonic() - t0
            record["elapsed_seconds"] = round(elapsed, 2)
            if res.returncode != 0:
                failed += 1
                record["status"] = "failed"
                record["reason"] = (res.stderr or res.stdout).strip()
                results.append(record)
                print(f"[FAIL]   {book_id} ({book_format}, {elapsed:.2f}s) :: {record['reason']}")
                continue

            pending.unlink()
            ingested += 1
            record["status"] = "ingested"
            record["reason"] = res.stdout.splitlines()[0].strip() if res.stdout else "OK"
            results.append(record)
            print(f"[OK]     {book_id} ({book_format}, pdf={expect_pdf}, cover={expect_cover}, {elapsed:.2f}s) :: {record['reason']}")

        except Exception as exc:
            failed += 1
            record["status"] = "failed"
            record["reason"] = f"{type(exc).__name__}: {exc}"
            results.append(record)
            print(f"[FAIL]   {folder.name} :: {record['reason']}")

    # 6) Pack catalog/catalog.db -> catalog/catalog.db.zst once at the end of the batch.
    pending_count = len(list(pending_dir.glob("*.json")))
    finalization = "not_needed"
    if failed or pending_count:
        finalization = "blocked"
        print(f"[BLOCKED] finalize-catalog: {failed} failures, {pending_count} pending retries; do not publish", file=sys.stderr)
        if not failed:
            failed += 1
    elif dirty.exists() or ingested > 0 or (catalog_db.is_file() and catalog_needs_finalize(output_dir)) or (args.signing_key_file and catalog_db.is_file() and not (output_dir / "manifests" / "catalog-v1.sig").is_file()):
        finalization = "failed"
        atomic_text(dirty, "batch not finalized\n")
        fin_cmd = [
            str(ingest_bin),
            "finalize-catalog",
            "--output", str(output_dir),
            "--zstd-level", str(args.zstd_level),
        ]
        if args.signing_key_file and args.key_id:
            fin_cmd += [
                "--signing-key-file", str(args.signing_key_file),
                "--key-id", args.key_id,
                "--valid-days", str(args.valid_days),
            ]
        t_fin = time.monotonic()
        fin = run_cmd(fin_cmd)
        fin_elapsed = time.monotonic() - t_fin
        if fin.returncode != 0:
            failed += 1
            print(f"[FAIL]   finalize-catalog ({fin_elapsed:.2f}s) :: {(fin.stderr or fin.stdout).strip()}", file=sys.stderr)
        else:
            dirty.unlink(missing_ok=True)
            finalization = "completed"
            print(f"[OK]     finalize-catalog ({fin_elapsed:.2f}s) :: {fin.stdout.splitlines()[0].strip() if fin.stdout else 'OK'}")

    with_cover = sum(1 for r in results if r.get("cover_attached"))
    summary = {
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "input_dir": str(input_dir),
        "output_dir": str(output_dir),
        "edition_id": args.edition_id,
        "version": args.version,
        "total": len(candidates),
        "ingested": ingested,
        "skipped": skipped,
        "failed": failed,
        "with_cover": with_cover,
        "pending_retries": pending_count,
        "finalization": finalization,
        "books": results,
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    atomic_text(report_path, json.dumps(summary, ensure_ascii=False, indent=2))

    print(
        f"\nSUMMARY: total={summary['total']} ingested={ingested} skipped={skipped} failed={failed} with_cover={with_cover}"
    )
    print(f"REPORT:  {report_path}")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
