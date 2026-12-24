import assert from 'node:assert/strict';
import test from 'node:test';
import { DesktopLocalRepository } from '../src/lib/localPersistence.ts';

function createMemoryStorage() {
  const map = new Map();
  return {
    getItem(key) {
      return map.has(key) ? map.get(key) : null;
    },
    setItem(key, value) {
      map.set(key, String(value));
    },
  };
}

test('DesktopLocalRepository routes bookmarks, notes, progress, and sessions through Tauri 2 IPC', async () => {
  const calls = [];
  const bookmarks = [];
  const notes = [];
  let autosave = null;

  const mockWindow = {
    __TAURI_INTERNALS__: {
      async invoke(cmd, args) {
        calls.push({ cmd, args });
        if (cmd === 'upsert_bookmark') {
          bookmarks.push(args.record);
          return null;
        }
        if (cmd === 'list_bookmarks') {
          return bookmarks.filter((b) => b.deleted_at === null);
        }
        if (cmd === 'soft_delete_bookmark') {
          const item = bookmarks.find((b) => b.id === args.id);
          if (item) item.deleted_at = args.deletedAt;
          return Boolean(item);
        }
        if (cmd === 'upsert_note') {
          notes.push(args.record);
          return null;
        }
        if (cmd === 'list_notes') {
          return notes.filter((n) => n.deleted_at === null);
        }
        if (cmd === 'soft_delete_note') {
          const item = notes.find((n) => n.id === args.id);
          if (item) item.deleted_at = args.deletedAt;
          return Boolean(item);
        }
        if (cmd === 'save_reading_session') {
          autosave = args.record;
          return null;
        }
        if (cmd === 'get_latest_autosave_session') {
          return autosave;
        }
        return null;
      },
    },
  };

  const repo = new DesktopLocalRepository({
    win: mockWindow,
    storage: null,
    nowIso: () => '2026-12-24T11:00:00Z',
  });

  assert.equal(repo.isNativeMode(), true);
  const bm = await repo.saveBookmark({
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    passageId: 'p-1',
    label: 'اہم حوالہ',
  });
  assert.equal((await repo.listBookmarks('sample-ur-002')).length, 1);
  assert.equal(await repo.deleteBookmark(bm.id), true);
  assert.equal((await repo.listBookmarks('sample-ur-002')).length, 0);

  const note = await repo.saveNote({
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    bodyMarkdown: 'تحقیقی نوٹ',
  });
  assert.equal((await repo.listNotes('sample-ur-002')).length, 1);
  assert.equal(await repo.deleteNote(note.id), true);

  await repo.saveAutosaveSession([{ book_id: 'sample-ur-002', edition_id: 'ed-1' }], 0);
  const restored = await repo.getLatestAutosaveSession();
  assert.equal(restored?.tabs[0]?.book_id, 'sample-ur-002');

  // init_user_store is invoked lazily exactly once.
  const initCalls = calls.filter((c) => c.cmd === 'init_user_store');
  assert.equal(initCalls.length, 1);
  assert.equal(initCalls[0].args.dbKind, 'guest');
});

test('DesktopLocalRepository persists bookmarks, notes, progress, sessions, and ignored books in browser fallback', async () => {
  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({
    win: {},
    storage,
    nowIso: () => '2026-12-24T11:05:00Z',
  });

  assert.equal(repo.isNativeMode(), false);

  const bm = await repo.saveBookmark({
    bookId: 'sample-ar-001',
    editionId: 'ed-1',
    pdfPageNo: 12,
    label: 'صفحہ ۱۲',
  });
  assert.equal((await repo.listBookmarks('sample-ar-001')).length, 1);
  assert.equal(await repo.deleteBookmark(bm.id), true);
  assert.equal((await repo.listBookmarks('sample-ar-001')).length, 0);

  const note = await repo.saveNote({
    bookId: 'sample-ar-001',
    editionId: 'ed-1',
    bodyMarkdown: 'پہلا نوٹ',
  });
  await repo.saveNote({
    id: note.id,
    bookId: 'sample-ar-001',
    editionId: 'ed-1',
    bodyMarkdown: 'تبدیل شدہ نوٹ',
  });
  const listedNotes = await repo.listNotes('sample-ar-001');
  assert.equal(listedNotes.length, 1);
  assert.equal(listedNotes[0].body_markdown, 'تبدیل شدہ نوٹ');

  await repo.saveReadingProgress({
    bookId: 'sample-ar-001',
    editionId: 'ed-1',
    passageId: 'p-4',
    pdfPageNo: 18,
    scrollRatio: 0.65,
  });
  const progress = await repo.getReadingProgress('sample-ar-001', 'ed-1');
  assert.equal(progress?.passage_id, 'p-4');
  assert.equal(progress?.scroll_ratio, 0.65);

  await repo.saveAutosaveSession([{ book_id: 'sample-ar-001', edition_id: 'ed-1' }], 0);
  const restored = await repo.getLatestAutosaveSession();
  assert.equal(restored?.tabs[0]?.book_id, 'sample-ar-001');

  await repo.setIgnoredBook('sample-ur-002', 'ed-1', true);
  assert.equal((await repo.listIgnoredBooks()).length, 1);
  await repo.setIgnoredBook('sample-ur-002', 'ed-1', false);
  assert.equal((await repo.listIgnoredBooks()).length, 0);
});
