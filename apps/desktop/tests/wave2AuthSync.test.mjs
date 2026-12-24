import assert from 'node:assert/strict';
import test from 'node:test';
import {
  AuthSyncApiError,
  DesktopAuthSyncClient,
  normalizeSyncEntityType,
} from '../src/lib/authSyncClient.ts';
import { DesktopAccountSyncEngine } from '../src/lib/accountSyncEngine.ts';
import {
  computeRequiredFreeDiskBytes,
  DESKTOP_CONCURRENCY_K,
  DESKTOP_OS_SAFETY_MARGIN_BYTES,
  DesktopCloudShelfRestoreController,
  formatStorageSize,
} from '../src/lib/cloudShelfRestore.ts';
import { getAllCloudShelfUserStrings } from '../src/lib/cloudShelfStrings.ts';
import { DesktopLocalRepository } from '../src/lib/localPersistence.ts';
import { getUiStrings } from '../src/lib/uiLocale.ts';

function createMemoryStorage() {
  const map = new Map();
  return {
    getItem(key) {
      return map.has(key) ? map.get(key) : null;
    },
    setItem(key, value) {
      map.set(key, String(value));
    },
    removeItem(key) {
      map.delete(key);
    },
  };
}

function jsonResponse(status, body) {
  return {
    ok: status >= 200 && status < 300,
    status,
    async json() {
      return body;
    },
  };
}

test('normalizeSyncEntityType maps plural client collections to canonical singular OpenAPI types', () => {
  assert.equal(normalizeSyncEntityType('bookmarks'), 'bookmark');
  assert.equal(normalizeSyncEntityType('notes'), 'note');
  assert.equal(normalizeSyncEntityType('highlights'), 'highlight');
  assert.equal(normalizeSyncEntityType('reading_sessions'), 'reading_session');
  assert.equal(normalizeSyncEntityType('ignored_books'), 'ignored_book');
  assert.equal(normalizeSyncEntityType('reading_progress'), 'reading_progress');
  assert.equal(normalizeSyncEntityType('library_item'), 'library_item');
  assert.equal(normalizeSyncEntityType('library_items'), 'library_item');
  assert.throws(() => normalizeSyncEntityType('unknown_entity'));
});

test('DesktopAuthSyncClient completes OTP flow and auto-refreshes once on 401 TOKEN_EXPIRED', async () => {
  const calls = [];
  let pushAttempt = 0;

  const fetchFn = async (url, init = {}) => {
    const parsedBody = init.body ? JSON.parse(init.body) : null;
    calls.push({ url, method: init.method, headers: init.headers, body: parsedBody });

    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse(202, { accepted: true, cooldown_seconds: 45 });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-1',
        device_id: 'dev-desktop-1',
        access_token: 'tok-initial',
        refresh_token: 'ref-initial',
        expires_in_sec: 900,
      });
    }
    if (url.endsWith('/api/v1/sync/push')) {
      pushAttempt += 1;
      if (pushAttempt === 1) {
        return jsonResponse(401, { code: 'TOKEN_EXPIRED', message: 'access token expired' });
      }
      return jsonResponse(200, {
        accepted_ids: ['op-1'],
        conflicts: [],
        new_cursor: 'cur-2',
        server_time_utc: '2026-12-24T14:00:00Z',
      });
    }
    if (url.endsWith('/api/v1/auth/token/refresh')) {
      return jsonResponse(200, {
        user_id: 'usr-1',
        device_id: 'dev-desktop-1',
        access_token: 'tok-refreshed',
        refresh_token: 'ref-rotated',
        expires_in_sec: 900,
      });
    }
    return jsonResponse(404, { error: 'not found' });
  };

  const storage = createMemoryStorage();
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });

  const otpRes = await client.requestOtp('Reader@Example.com');
  assert.equal(otpRes.accepted, true);
  assert.equal(otpRes.cooldownSeconds, 45);

  const session = await client.verifyOtp('Reader@Example.com', '123456');
  assert.equal(session.userId, 'usr-1');
  assert.equal(session.deviceId, 'dev-desktop-1');

  const verifyCall = calls.find((c) => c.url.endsWith('/api/v1/auth/otp/verify'));
  assert.equal(verifyCall.body.platform, 'desktop');

  const pushRes = await client.pushSync([
    {
      op_id: 'op-1',
      entity_type: 'bookmarks',
      entity_id: 'bm-1',
      op_type: 'upsert',
      payload: { book_id: 'sample-ur-002', edition_id: 'ed-1' },
      client_updated_at: '2026-12-24T13:55:00Z',
    },
  ]);

  assert.equal(pushAttempt, 2);
  assert.deepEqual(pushRes.acceptedIds, ['op-1']);
  assert.equal(pushRes.newCursor, 'cur-2');
  assert.equal(client.getSession()?.accessToken, 'tok-refreshed');

  const secondPush = calls.filter((c) => c.url.endsWith('/api/v1/sync/push'))[1];
  assert.equal(secondPush.headers.Authorization, 'Bearer tok-refreshed');
  assert.equal(secondPush.body.operations[0].entity_type, 'bookmark');
});

test('Gate 1 enforces non-silent guest migration, supports keep-separate, and resumes interrupted chunked migration', async () => {
  const pushedEntityIds = [];
  let failSecondChunk = true;

  const fetchFn = async (url, init = {}) => {
    const body = init.body ? JSON.parse(init.body) : null;
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-gate1',
        device_id: 'dev-1',
        access_token: 'tok-1',
        refresh_token: 'ref-1',
        expires_in_sec: 900,
      });
    }
    if (url.endsWith('/api/v1/sync/push')) {
      if (pushedEntityIds.length === 1 && failSecondChunk) {
        failSecondChunk = false;
        return jsonResponse(503, { code: 'API_ERROR', message: 'temporary outage' });
      }
      for (const op of body.operations) {
        pushedEntityIds.push(op.entity_id);
      }
      return jsonResponse(200, {
        accepted_ids: body.operations.map((o) => o.op_id),
        conflicts: [],
        new_cursor: `cur-${pushedEntityIds.length}`,
        server_time_utc: '2026-12-24T14:05:00Z',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      return jsonResponse(200, {
        operations: [],
        next_cursor: 'cur-final',
        has_more: false,
        server_time_utc: '2026-12-24T14:05:01Z',
      });
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({
    win: {},
    storage,
    nowIso: () => '2026-12-24T14:00:00Z',
  });
  await repo.saveBookmark({
    id: 'guest-bm-1',
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    label: 'پہلا بک مارک',
  });
  await repo.saveNote({
    id: 'guest-note-1',
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    bodyMarkdown: 'مہمان نوٹ',
  });

  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  const engine = new DesktopAccountSyncEngine({
    client,
    repo,
    storage,
    chunkSize: 1,
    nowIso: () => '2026-12-24T14:05:00Z',
  });

  const verified = await engine.verifyOtp('user@example.com', '654321');
  assert.equal(verified, true);
  // Strict Gate 1: must NOT silently upload guest data on sign-in.
  assert.equal(engine.getState().mode, 'authenticatedLocalOnly');
  assert.equal(engine.getState().migrationStatus, 'pendingChoice');
  assert.equal(engine.getState().pendingGuestItemCount, 2);
  assert.equal(pushedEntityIds.length, 0);

  // Keeping separate keeps mode local-only and blocks syncNow().
  engine.keepGuestDataSeparate();
  assert.equal(await engine.syncNow(), false);
  assert.equal(pushedEntityIds.length, 0);

  // First migration attempt uploads chunk 1 and fails on chunk 2.
  const firstTry = await engine.migrateGuestData();
  assert.equal(firstTry, false);
  assert.equal(pushedEntityIds.length, 1);

  // Re-initializing engine detects interrupted in-progress journal for resume.
  const resumedEngine = new DesktopAccountSyncEngine({
    client,
    repo,
    storage,
    chunkSize: 1,
    nowIso: () => '2026-12-24T14:06:00Z',
  });
  await resumedEngine.initialize();
  assert.equal(resumedEngine.getState().mode, 'authenticatedLocalOnly');
  assert.equal(resumedEngine.getState().migrationStatus, 'inProgress');
  assert.equal(resumedEngine.getState().migratedCount, 1);

  // Resuming migration finishes chunk 2 without re-uploading chunk 1 during migration, then syncs.
  const resumedOk = await resumedEngine.migrateGuestData();
  assert.equal(resumedOk, true);
  assert.equal(resumedEngine.getState().mode, 'authenticatedSynced');
  assert.equal(resumedEngine.getState().migrationStatus, 'completed');
  assert.equal(resumedEngine.getState().pendingGuestItemCount, 0);
});

test('syncNow handles non-destructive note conflicts and 410 RESYNC_REQUIRED snapshot recovery', async () => {
  let pullCalled = false;
  let snapshotPagesRequested = 0;

  const fetchFn = async (url, init = {}) => {
    const body = init.body ? JSON.parse(init.body) : null;
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-sync',
        device_id: 'dev-sync',
        access_token: 'tok-sync',
        refresh_token: 'ref-sync',
        expires_in_sec: 900,
      });
    }
    if (url.endsWith('/api/v1/sync/push')) {
      const noteOp = body.operations.find((o) => o.entity_type === 'note');
      return jsonResponse(200, {
        accepted_ids: [],
        conflicts: noteOp
          ? [
              {
                op_id: noteOp.op_id,
                entity_type: 'note',
                entity_id: noteOp.entity_id,
                reason: 'stale_version',
                server_payload: {
                  book_id: 'sample-ur-002',
                  edition_id: 'ed-1',
                  body_markdown: 'سرور کا محفوظ نوٹ',
                },
              },
            ]
          : [],
        new_cursor: 'cur-stale',
        server_time_utc: '2026-12-24T14:10:00Z',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      pullCalled = true;
      return jsonResponse(410, { code: 'RESYNC_REQUIRED', message: 'cursor expired' });
    }
    if (url.endsWith('/api/v1/sync/snapshot/init')) {
      return jsonResponse(200, {
        snapshot_id: 'snap-99',
        next_page_token: 'page-1',
        server_cursor: 'cur-snap-99',
        total_items: 1,
      });
    }
    if (url.includes('/api/v1/sync/snapshot/page')) {
      snapshotPagesRequested += 1;
      return jsonResponse(200, {
        items: [
          {
            entity_type: 'bookmark',
            entity_id: 'remote-bm-1',
            payload: {
              book_id: 'sample-ar-001',
              edition_id: 'ed-synth-1',
              pdf_page_no: 7,
              label: 'رموٹ بک مارک',
            },
            updated_at: '2026-12-24T14:09:00Z',
            deleted_at: null,
          },
        ],
        next_page_token: null,
        has_more: false,
        server_cursor: 'cur-snap-99',
      });
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({
    win: {},
    storage,
    nowIso: () => '2026-12-24T14:10:00Z',
  });
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  let appliedNotifications = 0;
  const engine = new DesktopAccountSyncEngine({
    client,
    repo,
    storage,
    onLocalDataApplied: () => {
      appliedNotifications += 1;
    },
  });

  // Sign in with empty local store -> directly authenticatedSynced.
  await engine.verifyOtp('sync@example.com', '111222');
  assert.equal(engine.getState().mode, 'authenticatedSynced');

  // Add a local note, then sync -> conflict copy preserved + 410 triggers snapshot recovery.
  await repo.saveNote({
    id: 'local-note-1',
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    bodyMarkdown: 'مقامی نوٹ',
  });

  const ok = await engine.syncNow();
  assert.equal(ok, true);
  assert.equal(pullCalled, true);
  assert.equal(snapshotPagesRequested, 1);
  assert.equal(engine.getState().syncPhase, 'synced');
  assert.equal(engine.getState().cursor, 'cur-snap-99');
  assert.ok(appliedNotifications >= 1);

  const notes = await repo.listNotes('sample-ur-002');
  assert.equal(notes.length, 2);
  assert.ok(notes.some((n) => n.body_markdown.includes('تضاد نقل')));

  const bookmarks = await repo.listBookmarks('sample-ar-001');
  assert.equal(bookmarks.length, 1);
  assert.equal(bookmarks[0].id, 'remote-bm-1');
});

test('401 DEVICE_REVOKED fails closed, clears tokens, locks sync, and preserves local data', async () => {
  const fetchFn = async (url) => {
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-rev',
        device_id: 'dev-rev',
        access_token: 'tok-rev',
        refresh_token: 'ref-rev',
        expires_in_sec: 900,
      });
    }
    if (url.includes('/api/v1/account/devices') && !url.endsWith('/revoke')) {
      return jsonResponse(200, {
        devices: [
          { device_id: 'dev-rev', device_name: 'Office PC', platform: 'desktop' },
          { device_id: 'dev-other', device_name: 'Phone', platform: 'android' },
        ],
      });
    }
    if (url.endsWith('/api/v1/account/devices/dev-other/revoke')) {
      return jsonResponse(204, null);
    }
    if (url.includes('/api/v1/sync/')) {
      return jsonResponse(401, { code: 'DEVICE_REVOKED', message: 'device revoked' });
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({ win: {}, storage });
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  const engine = new DesktopAccountSyncEngine({ client, repo, storage });

  await engine.verifyOtp('rev@example.com', '999888');
  const devices = await engine.refreshDevices();
  assert.equal(devices.length, 2);

  // Revoking another device removes it from the list without revoking current session.
  assert.equal(await engine.revokeDevice('dev-other'), true);
  assert.equal(engine.getState().devices.length, 1);

  // Save local note, then hit 401 DEVICE_REVOKED on sync.
  await repo.saveNote({
    id: 'precious-note',
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    bodyMarkdown: 'قیمتی تحقیقی نوٹ',
  });
  const syncOk = await engine.syncNow();
  assert.equal(syncOk, false);
  assert.equal(engine.getState().deviceRevoked, true);
  assert.equal(engine.getState().mode, 'guest');
  assert.equal(client.getSession(), null);

  // Local data MUST remain untouched after device revocation.
  const localNotes = await repo.listNotes('sample-ur-002');
  assert.equal(localNotes.length, 1);
  assert.equal(localNotes[0].id, 'precious-note');

  // Direct client call without session rejects cleanly.
  await assert.rejects(() => client.listDevices(), AuthSyncApiError);
});

test('Desktop Account Export queues export (202) and refreshes status to ready with download_url', async () => {
  const fetchFn = async (url, init = {}) => {
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-exp',
        device_id: 'dev-exp',
        access_token: 'tok-exp',
        refresh_token: 'ref-exp',
        expires_in_sec: 900,
      });
    }
    if (url.endsWith('/api/v1/account/export') && init.method === 'POST') {
      return jsonResponse(202, {
        export_id: 'exp-desktop-1',
        status: 'queued',
        download_url: null,
        expires_at: null,
      });
    }
    if (url.endsWith('/api/v1/account/export/exp-desktop-1') && init.method === 'GET') {
      return jsonResponse(200, {
        export_id: 'exp-desktop-1',
        status: 'ready',
        download_url: 'https://downloads.example.test/exports/exp-desktop-1.zip',
        expires_at: '2026-12-25T18:00:00Z',
      });
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({ win: {}, storage });
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  const engine = new DesktopAccountSyncEngine({ client, repo, storage });

  await engine.verifyOtp('export@example.com', '123456');

  const queued = await engine.requestDataExport();
  assert.equal(queued?.export_id, 'exp-desktop-1');
  assert.equal(queued?.status, 'queued');
  assert.equal(engine.getState().exportRecord?.status, 'queued');

  const ready = await engine.refreshDataExportStatus();
  assert.equal(ready?.status, 'ready');
  assert.equal(ready?.download_url, 'https://downloads.example.test/exports/exp-desktop-1.zip');
  assert.equal(engine.getState().exportRecord?.expires_at, '2026-12-25T18:00:00Z');
});

test('Desktop Account Deletion handles 403 REAUTH_REQUIRED -> fresh OTP -> 204 and preserves local offline data', async () => {
  let deleteAttempts = 0;

  const fetchFn = async (url, init = {}) => {
    const body = init.body ? JSON.parse(init.body) : null;
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse(202, { accepted: true, cooldown_seconds: 60 });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      assert.equal(body.platform, 'desktop');
      return jsonResponse(200, {
        user_id: 'usr-del',
        device_id: 'dev-del',
        access_token: deleteAttempts > 0 ? 'tok-fresh' : 'tok-stale',
        refresh_token: 'ref-del',
        expires_in_sec: 900,
      });
    }
    if (url.endsWith('/api/v1/account') && init.method === 'DELETE') {
      deleteAttempts += 1;
      if (deleteAttempts === 1) {
        return jsonResponse(403, {
          code: 'REAUTH_REQUIRED',
          message: 'recent re-authentication required before deleting account',
        });
      }
      assert.equal(init.headers.Authorization, 'Bearer tok-fresh');
      return jsonResponse(204, null);
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({ win: {}, storage });
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  const engine = new DesktopAccountSyncEngine({ client, repo, storage });

  await engine.verifyOtp('delete@example.com', '111111');
  await repo.saveNote({
    id: 'offline-safe-note',
    bookId: 'sample-ur-002',
    editionId: 'ed-1',
    bodyMarkdown: 'مقامی محفوظ تحقیقی نوٹ',
  });

  const firstAttempt = await engine.deleteAccount();
  assert.equal(firstAttempt, 'reauth_required');
  assert.equal(engine.getState().deleteReauthRequired, true);
  assert.equal(engine.getState().mode, 'authenticatedSynced');

  const sent = await engine.requestDeleteReauthCode();
  assert.equal(sent, true);
  assert.equal(engine.getState().deleteReauthOtpSent, true);

  const deleted = await engine.verifyDeleteReauthAndDelete('999888');
  assert.equal(deleted, true);
  assert.equal(engine.getState().accountDeleted, true);
  assert.equal(engine.getState().mode, 'guest');
  assert.equal(client.getSession(), null);

  // Offline-first guarantee: local desktop notes stay intact after cloud account deletion.
  const remainingNotes = await repo.listNotes('sample-ur-002');
  assert.equal(remainingNotes.length, 1);
  assert.equal(remainingNotes[0].id, 'offline-safe-note');
});

test('Desktop fails closed on 401 ACCOUNT_DELETED and preserves local offline data', async () => {
  const fetchFn = async (url) => {
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-gone',
        device_id: 'dev-gone',
        access_token: 'tok-gone',
        refresh_token: 'ref-gone',
        expires_in_sec: 900,
      });
    }
    if (url.includes('/api/v1/sync/')) {
      return jsonResponse(401, { code: 'ACCOUNT_DELETED', message: 'account has been deleted' });
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({ win: {}, storage });
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  const engine = new DesktopAccountSyncEngine({ client, repo, storage });

  await engine.verifyOtp('gone@example.com', '222333');
  await repo.saveBookmark({
    id: 'local-bm-safe',
    bookId: 'sample-ar-001',
    editionId: 'ed-1',
    label: 'محفوظ بک مارک',
  });

  const syncOk = await engine.syncNow();
  assert.equal(syncOk, false);
  assert.equal(engine.getState().accountDeleted, true);
  assert.equal(engine.getState().mode, 'guest');
  assert.equal(client.getSession(), null);

  const bookmarks = await repo.listBookmarks('sample-ar-001');
  assert.equal(bookmarks.length, 1);
  assert.equal(bookmarks[0].id, 'local-bm-safe');
});

test('DesktopAccountSyncEngine ingests library_item upserts/deletes from sync pull and clears cloudShelf on signOut', async () => {
  const mb = 1024 * 1024;
  let pullCount = 0;

  const fetchFn = async (url) => {
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse(200, {
        user_id: 'usr-shelf',
        device_id: 'dev-shelf',
        access_token: 'tok-shelf',
        refresh_token: 'ref-shelf',
        expires_in_sec: 900,
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      pullCount += 1;
      if (pullCount === 1) {
        return jsonResponse(200, {
          operations: [
            {
              op_id: 'op-shelf-1',
              entity_type: 'library_item',
              entity_id: 'b-bukhari',
              op_type: 'upsert',
              updated_at: '2026-12-24T18:00:00Z',
              payload: {
                book_id: 'b-bukhari',
                edition_id: 'ed-1',
                title: 'صحیح البخاری',
                preferred_format: 'unicode',
                compressed_bytes: 20 * mb,
                uncompressed_bytes: 60 * mb,
                is_unicode: true,
              },
            },
            {
              op_id: 'op-shelf-2',
              entity_type: 'library_item',
              entity_id: 'b-muslim',
              op_type: 'upsert',
              updated_at: '2026-12-24T18:01:00Z',
              payload: {
                book_id: 'b-muslim',
                edition_id: 'ed-1',
                title: 'صحیح مسلم',
                preferred_format: 'unicode',
                compressed_bytes: 15 * mb,
                uncompressed_bytes: 45 * mb,
                is_unicode: true,
              },
            },
          ],
          next_cursor: 'cur-shelf-1',
          has_more: false,
          server_time_utc: '2026-12-24T18:01:00Z',
        });
      }
      return jsonResponse(200, {
        operations: [
          {
            op_id: 'op-shelf-3',
            entity_type: 'library_item',
            entity_id: 'b-muslim',
            op_type: 'delete',
            updated_at: '2026-12-24T18:02:00Z',
            payload: { book_id: 'b-muslim', edition_id: 'ed-1' },
          },
        ],
        next_cursor: 'cur-shelf-2',
        has_more: false,
        server_time_utc: '2026-12-24T18:02:00Z',
      });
    }
    if (url.endsWith('/api/v1/auth/logout')) {
      return jsonResponse(204, null);
    }
    return jsonResponse(404, {});
  };

  const storage = createMemoryStorage();
  const repo = new DesktopLocalRepository({ win: {}, storage });
  const client = new DesktopAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchFn,
    storage,
  });
  const engine = new DesktopAccountSyncEngine({ client, repo, storage });

  await engine.verifyOtp('shelf@example.com', '123456');
  assert.equal(await engine.syncNow(), true);
  assert.equal(engine.getState().cloudShelf.length, 2);
  assert.equal(engine.getState().cloudShelf[0].title, 'صحیح البخاری');

  assert.equal(await engine.syncNow(), true);
  assert.equal(engine.getState().cloudShelf.length, 1);
  assert.equal(engine.getState().cloudShelf[0].bookId, 'b-bukhari');

  await engine.signOut();
  assert.equal(engine.getState().cloudShelf.length, 0);
});

test('DesktopCloudShelfRestoreController enforces K=4 disk guard (1 GiB margin), Smart Restore fitting, and selective restore', async () => {
  const mb = 1024 * 1024;

  // Verify exact canonical K=4 formula with 5 items: Top-4 peak costs count, 5th does not.
  const exactRequired = computeRequiredFreeDiskBytes({
    items: [
      { compressedBytes: 10 * mb, uncompressedBytes: 40 * mb, isUnicode: true },
      { compressedBytes: 10 * mb, uncompressedBytes: 40 * mb, isUnicode: true },
      { compressedBytes: 10 * mb, uncompressedBytes: 40 * mb, isUnicode: true },
      { compressedBytes: 10 * mb, uncompressedBytes: 40 * mb, isUnicode: true },
      { compressedBytes: 5 * mb, uncompressedBytes: 20 * mb, isUnicode: false },
    ],
    concurrencyK: DESKTOP_CONCURRENCY_K,
    indexOverheadAlpha: 0.75,
    osSafetyMarginBytes: DESKTOP_OS_SAFETY_MARGIN_BYTES,
  });
  // base = 180 MB, top-4 peak = 4 * 50 MB = 200 MB, alpha*unicode = 0.75 * 160 MB = 120 MB, margin = 1024 MB -> 1524 MB.
  assert.equal(exactRequired, (180 + 200 + 120) * mb + DESKTOP_OS_SAFETY_MARGIN_BYTES);
  assert.equal(formatStorageSize(DESKTOP_OS_SAFETY_MARGIN_BYTES), '1.0 GB');

  const restoredIds = [];
  const ctrl = new DesktopCloudShelfRestoreController({
    // 1 GiB OS margin + 250 MB headroom -> fits b-small (~60 MB required over margin), not b-huge (~765 MB over margin).
    availableFreeDiskBytes: DESKTOP_OS_SAFETY_MARGIN_BYTES + 250 * mb,
    installedBookKeys: ['b-already::ed-1'],
    restoreExecutor: async (item) => {
      restoredIds.push(item.bookId);
      return true;
    },
  });

  ctrl.syncShelfItems([
    {
      bookId: 'b-already',
      editionId: 'ed-1',
      title: 'موجودہ کتاب',
      preferredFormat: 'unicode',
      addedAt: null,
      compressedBytes: 5 * mb,
      uncompressedBytes: 20 * mb,
      isUnicode: true,
      revision: 1,
    },
    {
      bookId: 'b-small',
      editionId: 'ed-1',
      title: 'مختصر سیرت',
      preferredFormat: 'unicode',
      addedAt: null,
      compressedBytes: 5 * mb,
      uncompressedBytes: 20 * mb,
      isUnicode: true,
      revision: 2,
    },
    {
      bookId: 'b-huge',
      editionId: 'ed-1',
      title: 'تفسیر کبیر',
      preferredFormat: 'unicode',
      addedAt: null,
      compressedBytes: 120 * mb,
      uncompressedBytes: 300 * mb,
      isUnicode: true,
      revision: 3,
    },
  ]);

  // Selecting all missing exceeds available space -> disk guard blocks restore.
  ctrl.selectAllMissing();
  assert.equal(ctrl.hasEnoughDiskSpace, false);
  assert.ok(ctrl.shortfallBytes > 0);
  assert.equal(await ctrl.restoreSelected(), 0);
  assert.equal(ctrl.getSnapshot().blockedByDiskGuard, true);

  // Smart Restore automatically fits b-small and skips b-huge.
  const plan = ctrl.planSmartRestore();
  assert.deepEqual(plan.selectedKeys, ['b-small::ed-1']);
  assert.deepEqual(plan.skippedForSpaceKeys, ['b-huge::ed-1']);
  assert.equal(plan.fitsDiskGuard, true);
  assert.equal(ctrl.hasEnoughDiskSpace, true);

  const restoredCount = await ctrl.restoreSelected();
  assert.equal(restoredCount, 1);
  assert.deepEqual(restoredIds, ['b-small']);
  assert.equal(ctrl.stateFor('b-small::ed-1'), 'installed');
  assert.equal(ctrl.getSnapshot().installedCount, 2);
});

test('Wave 2 Urdu, Arabic, and English UI strings and Cloud Shelf strings avoid technical jargon and include 24h/30-day disclosure', () => {
  const forbidden = [
    'JWT',
    'SQLite',
    'HTTP 410',
    '401',
    '403',
    '410',
    'HMAC',
    'API',
    'HTTP',
    'RESYNC_REQUIRED',
    'cursor',
    'snapshot',
    'tombstone',
    'Noto Nastaliq Urdu',
    'Jameel Noori',
  ];
  for (const locale of ['ur', 'ar', 'en']) {
    const strings = getUiStrings(locale);
    for (const [key, value] of Object.entries(strings)) {
      for (const term of forbidden) {
        assert.equal(
          value.toLowerCase().includes(term.toLowerCase()),
          false,
          `${locale}.${key} must not contain technical jargon "${term}"`,
        );
      }
    }
    assert.ok(strings.deleteDisclosureBody.includes('24'), `Missing 24h disclosure in ${locale}`);
    assert.ok(strings.deleteDisclosureBody.includes('30'), `Missing 30-day disclosure in ${locale}`);

    for (const text of getAllCloudShelfUserStrings(locale)) {
      for (const term of forbidden) {
        assert.equal(
          text.toLowerCase().includes(term.toLowerCase()),
          false,
          `CloudShelf ${locale} must not contain technical jargon "${term}" in "${text}"`,
        );
      }
    }
  }
});
