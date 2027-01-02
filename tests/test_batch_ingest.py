"""Wrapper and schema tests; no compiled Rust binary required."""
import contextlib
import importlib.util
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('batch_ingest', ROOT / 'tools/batch_ingest.py')
batch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(batch)

class Tests(unittest.TestCase):
    def test_schemas(self):
        for name in ('001_catalog.sql', '002_book.sql'):
            with contextlib.closing(sqlite3.connect(':memory:')) as db:
                db.executescript((ROOT / 'schemas/sqlite' / name).read_text(encoding='utf-8'))
                self.assertEqual(db.execute('PRAGMA quick_check').fetchone(), ('ok',))
                if name == '002_book.sql':
                    cols = {r[1] for r in db.execute('PRAGMA table_info(book_meta)')}
                    self.assertIn('print_parity_status', cols)
                    self.assertIn('rights_id', cols)
                    self.assertEqual(len(db.execute("SELECT name FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%'").fetchall()), 8)

    def test_resume_checks_catalog_and_size(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            book = root / 'books/b/ed/v1'; book.mkdir(parents=True)
            (book/'book.db.zst').write_bytes(b'abc')
            idx = root/'tantivy_index/passages'; idx.mkdir(parents=True)
            (idx/'meta.json').write_text('{}', encoding='utf-8')
            cat = root/'catalog'; cat.mkdir()
            entries = {('b','ed',1): {'db_artifact': {'compressed_bytes':3,'sha256_zst':'hash'}}}
            self.assertFalse(batch.is_already_ingested(root, entries, 'b','ed',1,False))
            with contextlib.closing(sqlite3.connect(cat/'catalog.db')) as db:
                db.execute('CREATE TABLE books(book_id,edition_id,version,db_zst_sha256)')
                db.execute("INSERT INTO books VALUES('b','ed',1,'hash')")
                db.commit()
            self.assertTrue(batch.is_already_ingested(root, entries, 'b','ed',1,False))
            (book/'book.db.zst').write_bytes(b'a')
            self.assertFalse(batch.is_already_ingested(root, entries, 'b','ed',1,False))

    def test_failed_book_retries_and_blocks_finalize(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); src = root/'input/123'; src.mkdir(parents=True)
            (src/'metadata.json').write_text('{}', encoding='utf-8')
            (src/'authorized-export.json').write_text(json.dumps({'rights_status':'public_domain'}), encoding='utf-8')
            output=root/'out'; log=root/'calls'; fail=root/'fail'; fail.touch()
            helper = root/'mock_ingest.py'
            helper.write_text(
                f"import sys\nfrom pathlib import Path\n"
                f"with Path({str(log)!r}).open('a', encoding='utf-8') as f: f.write(sys.argv[1]+'\\n')\n"
                f"if sys.argv[1]=='ingest' and Path({str(fail)!r}).exists(): sys.exit(1)\n",
                encoding='utf-8',
            )
            if os.name == 'nt':
                exe = root/'mock-ingest.cmd'
                exe.write_text(f'@"{sys.executable}" "{helper}" %*\r\n', encoding='utf-8')
            else:
                exe = root/'mock-ingest'
                exe.write_text(f'#!{sys.executable}\n' + helper.read_text(encoding='utf-8'), encoding='utf-8')
                exe.chmod(0o755)
            cmd=[sys.executable,str(ROOT/'tools/batch_ingest.py'),'--input',str(src.parent),'--output',str(output),'--ingest-bin',str(exe)]
            result=subprocess.run(cmd,capture_output=True,text=True)
            self.assertEqual(result.returncode,1,result.stdout+result.stderr)
            self.assertEqual(log.read_text(encoding='utf-8').splitlines(),['ingest'])
            self.assertTrue((output/'.ingest-state/needs-finalize').exists())
            self.assertEqual(len(list((output/'.ingest-state/pending').glob('*.json'))),1)
            fail.unlink()
            result=subprocess.run(cmd,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stdout+result.stderr)
            self.assertEqual(log.read_text(encoding='utf-8').splitlines(),['ingest','ingest','finalize-catalog'])
            self.assertFalse((output/'.ingest-state/needs-finalize').exists())
            self.assertEqual(list((output/'.ingest-state/pending').glob('*.json')),[])

if __name__ == '__main__': unittest.main()
