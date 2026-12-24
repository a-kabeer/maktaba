import assert from 'node:assert/strict';
import test from 'node:test';
import {
  getLatestAutosaveSessionNative,
  initUserStoreNative,
  invokeDesktopCommand,
  isTauriRuntime,
  listBookmarksNative,
  searchPassagesNative,
} from '../src/lib/tauriBridge.ts';

test('tauriBridge detects browser vs native Tauri 2 runtime safely', () => {
  assert.equal(isTauriRuntime({}), false);
  assert.equal(
    isTauriRuntime({
      __TAURI_INTERNALS__: {
        invoke: async () => null,
      },
    }),
    true,
  );
});

test('tauriBridge fails closed when invoked outside Tauri runtime', async () => {
  await assert.rejects(
    () => invokeDesktopCommand('list_bookmarks', {}, {}),
    /native runtime unavailable/i,
  );
});

test('tauriBridge forwards typed search and user-store IPC commands', async () => {
  const calls = [];
  const mockWindow = {
    __TAURI_INTERNALS__: {
      async invoke(cmd, args) {
        calls.push({ cmd, args });
        if (cmd === 'search_passages') {
          return { total_hits: 1, hits: [{ book_id: 'sample-ur-002', passage_id: 'p-1' }] };
        }
        if (cmd === 'list_bookmarks') {
          return [];
        }
        return null;
      },
    },
  };

  await initUserStoreNative('/tmp/user_data_guest.db', 'guest', null, mockWindow);
  const search = await searchPassagesNative({ query: 'علم', limit: 15 }, mockWindow);
  const bookmarks = await listBookmarksNative('sample-ur-002', false, mockWindow);
  const session = await getLatestAutosaveSessionNative(mockWindow);

  assert.equal(search.total_hits, 1);
  assert.deepEqual(bookmarks, []);
  assert.equal(session, null);
  assert.deepEqual(
    calls.map((c) => c.cmd),
    ['init_user_store', 'search_passages', 'list_bookmarks', 'get_latest_autosave_session'],
  );
  assert.equal(calls[1].args.request.broad_mode, false);
  assert.equal(calls[1].args.request.print_verified_only, false);
});
