import assert from 'node:assert/strict';
import test from 'node:test';
import {
  WebAuthSyncClient,
  normalizeWebSyncEntityType,
} from '../src/lib/webAuthSyncClient.ts';
import { WebAccountSyncController } from '../src/lib/webAccountState.ts';
import { getWebUiStrings } from '../src/lib/webUiStrings.ts';

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

test('Wave 2 Web normalizeWebSyncEntityType maps canonical singular and legacy plural aliases', () => {
  assert.equal(normalizeWebSyncEntityType('library_item'), 'library_item');
  assert.equal(normalizeWebSyncEntityType('user_library_items'), 'library_item');
  assert.equal(normalizeWebSyncEntityType('bookmarks'), 'bookmark');
  assert.equal(normalizeWebSyncEntityType('research_workspaces'), 'workspace');
  assert.equal(normalizeWebSyncEntityType('workspace_items'), 'workspace_item');
  assert.equal(normalizeWebSyncEntityType('reading_sessions'), 'reading_session');
  assert.equal(normalizeWebSyncEntityType('ignored_books'), 'ignored_book');
  assert.equal(normalizeWebSyncEntityType('unknown_entity'), null);
});

test('Wave 2 Web OTP verify sends credentials:include + platform:web and auto-refreshes once on 401 TOKEN_EXPIRED', async () => {
  const calls = [];
  let pullAttempts = 0;

  const mockFetch = async (url, init = {}) => {
    calls.push({ url, init });
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse({ challenge_id: 'ch-1', expires_in_seconds: 600, resend_after_seconds: 60 });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      const parsed = JSON.parse(String(init.body));
      assert.equal(parsed.platform, 'web');
      assert.equal(parsed.device_class, 'web');
      assert.equal(init.credentials, 'include');
      return jsonResponse({
        user: { id: 'u-1', email: 'reader@example.org' },
        device: { id: 'dev-web-1', device_name: 'Web Browser' },
        access_token: 'tok-initial',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      pullAttempts += 1;
      if (pullAttempts === 1) {
        return jsonResponse({ code: 'TOKEN_EXPIRED', message: 'expired' }, 401);
      }
      return jsonResponse({ changes: [], next_cursor: 4, has_more: false });
    }
    if (url.endsWith('/api/v1/auth/token/refresh')) {
      assert.equal(init.credentials, 'include');
      return jsonResponse({ access_token: 'tok-refreshed' });
    }
    return jsonResponse({}, 404);
  };

  const client = new WebAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchImpl: mockFetch,
  });

  const req = await client.requestOtp('reader@example.org');
  assert.equal(req.challengeId, 'ch-1');

  const session = await client.verifyOtp({
    challengeId: 'ch-1',
    email: 'reader@example.org',
    code: '123456',
  });
  assert.equal(session.userId, 'u-1');
  assert.equal(session.deviceId, 'dev-web-1');

  const pulled = await client.pullChanges(0, 100);
  assert.equal(pulled.next_cursor, 4);
  assert.equal(pullAttempts, 2);
  assert.equal(client.getAccessToken(), 'tok-refreshed');
  assert.ok(calls.every((c) => c.init.credentials === 'include'));
});

test('Wave 2 Web recovers from 410 RESYNC_REQUIRED via pinned snapshot and enforces read-only Cloud Shelf', async () => {
  let pullCount = 0;

  const mockFetch = async (url) => {
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse({ challenge_id: 'ch-2' });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse({
        user: { id: 'u-2', email: 'scholar@example.org' },
        device: { id: 'dev-web-2', device_name: 'Web Browser' },
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      pullCount += 1;
      if (pullCount === 1) {
        return jsonResponse({ code: 'RESYNC_REQUIRED', message: 'cursor pruned' }, 410);
      }
      return jsonResponse({
        changes: [
          {
            revision: 11,
            change_id: 'chg-11',
            entity_type: 'library_item',
            entity_id: 'sample-ur-002',
            operation: 'upsert',
            payload: { book_id: 'sample-ur-002', edition_id: 'ed-1', preferred_format: 'unicode' },
          },
          {
            revision: 12,
            change_id: 'chg-12',
            entity_type: 'library_item',
            entity_id: 'removed-book',
            operation: 'delete',
            payload: { book_id: 'removed-book', edition_id: 'ed-1' },
          },
        ],
        next_cursor: 12,
        has_more: false,
      });
    }
    if (url.endsWith('/api/v1/sync/snapshot/init')) {
      return jsonResponse({ snapshot_revision: 10 });
    }
    if (url.includes('/api/v1/sync/snapshot/page')) {
      if (!url.includes('after_id=')) {
        return jsonResponse({
          snapshot_revision: 10,
          items: [
            {
              id: 'snap-1',
              entity_type: 'user_library_items',
              entity_id: 'sample-ar-001',
              payload: { book_id: 'sample-ar-001', edition_id: 'ed-1', preferred_format: 'unicode' },
            },
            {
              id: 'snap-2',
              entity_type: 'library_item',
              entity_id: 'removed-book',
              payload: { book_id: 'removed-book', edition_id: 'ed-1', preferred_format: 'pdf' },
            },
          ],
          next_after_id: 'snap-2',
          has_more: true,
        });
      }
      return jsonResponse({
        snapshot_revision: 10,
        items: [
          {
            id: 'snap-3',
            entity_type: 'bookmark',
            entity_id: 'bm-1',
            payload: { book_id: 'sample-ar-001', edition_id: 'ed-1', label: 'باب النية' },
          },
        ],
        next_after_id: null,
        has_more: false,
      });
    }
    if (url.endsWith('/api/v1/account/preferences')) {
      return jsonResponse({
        sync_annotations_enabled: true,
        sync_history_enabled: true,
        remember_downloads_enabled: true,
        wifi_only_default: true,
        auto_download_enabled: false,
        preferred_restore_format: 'unicode',
      });
    }
    if (url.endsWith('/api/v1/account/devices')) {
      return jsonResponse({
        devices: [
          { device_id: 'dev-web-2', device_name: 'Web Browser', platform: 'web', device_class: 'web', is_current: true },
        ],
      });
    }
    return jsonResponse({}, 404);
  };

  const client = new WebAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchImpl: mockFetch,
  });
  const controller = new WebAccountSyncController(client);

  assert.equal(controller.cloudShelfReadOnly, true);
  assert.equal('addToCloudShelf' in controller, false);
  assert.equal('removeFromCloudShelf' in controller, false);

  await controller.requestEmailOtp('scholar@example.org');
  const ok = await controller.verifyEmailOtp('654321');
  assert.equal(ok, true);

  const state = controller.getState();
  assert.equal(state.status, 'signed_in');
  assert.equal(state.resyncRecoveredCount, 1);
  assert.equal(state.lastPulledRevision, 12);
  assert.equal(state.cloudShelfReadOnly, true);
  assert.equal(state.cloudShelf.length, 2);
  assert.ok(state.cloudShelf.every((item) => item.readOnly === true));
  assert.equal(state.cloudShelf.some((item) => item.bookId === 'removed-book'), false);
  assert.equal(state.syncedAnnotations.length, 1);
  assert.equal(state.syncedAnnotations[0].label, 'باب النية');
});

test('Wave 2 Web fails closed on 401 DEVICE_REVOKED and updates privacy preferences cleanly', async () => {
  let revokeOnNextPull = false;

  const mockFetch = async (url, init = {}) => {
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse({ challenge_id: 'ch-3' });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse({
        user: { id: 'u-3', email: 'privacy@example.org' },
        device: { id: 'dev-web-3', device_name: 'Web Browser' },
        access_token: 'tok-3',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      if (revokeOnNextPull) {
        return jsonResponse({ code: 'DEVICE_REVOKED', message: 'revoked' }, 401);
      }
      return jsonResponse({ changes: [], next_cursor: 1, has_more: false });
    }
    if (url.endsWith('/api/v1/account/preferences')) {
      if (init.method === 'PATCH') {
        const patch = JSON.parse(String(init.body));
        return jsonResponse({
          sync_annotations_enabled: patch.sync_annotations_enabled ?? true,
          sync_history_enabled: patch.sync_history_enabled ?? true,
          remember_downloads_enabled: patch.remember_downloads_enabled ?? true,
          wifi_only_default: true,
          auto_download_enabled: false,
          preferred_restore_format: 'unicode',
        });
      }
      return jsonResponse({
        sync_annotations_enabled: true,
        sync_history_enabled: true,
        remember_downloads_enabled: true,
      });
    }
    if (url.endsWith('/api/v1/account/devices')) {
      return jsonResponse({ devices: [] });
    }
    return jsonResponse({}, 404);
  };

  let controller;
  const client = new WebAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchImpl: mockFetch,
    onDeviceRevoked: () => controller.handleDeviceRevoked(),
  });
  controller = new WebAccountSyncController(client);

  await controller.requestEmailOtp('privacy@example.org');
  await controller.verifyEmailOtp('111222');

  const updated = await controller.updatePrivacyPreference({
    sync_history_enabled: false,
  });
  assert.equal(updated, true);
  assert.equal(controller.getState().preferences.sync_history_enabled, false);

  revokeOnNextPull = true;
  const syncOk = await controller.syncNow();
  assert.equal(syncOk, false);
  assert.equal(controller.getState().status, 'revoked');
  assert.equal(controller.getState().session, null);
  assert.equal(client.getAccessToken(), null);
});

test('Web Account Export queues export (202) and polls status to ready with download_url', async () => {
  const calls = [];

  const mockFetch = async (url, init = {}) => {
    calls.push({ url, method: init.method ?? 'GET', credentials: init.credentials });
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse({ challenge_id: 'ch-exp' });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse({
        user: { id: 'u-exp', email: 'export@example.org' },
        device: { id: 'dev-exp', device_name: 'Web Browser' },
        access_token: 'tok-exp',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      return jsonResponse({ changes: [], next_cursor: 1, has_more: false });
    }
    if (url.endsWith('/api/v1/account/preferences')) {
      return jsonResponse({ sync_annotations_enabled: true, sync_history_enabled: true, remember_downloads_enabled: true });
    }
    if (url.endsWith('/api/v1/account/devices')) {
      return jsonResponse({ devices: [] });
    }
    if (url.endsWith('/api/v1/account/export') && init.method === 'POST') {
      return jsonResponse(
        {
          export_id: 'exp-101',
          status: 'queued',
          download_url: null,
          expires_at: null,
        },
        202,
      );
    }
    if (url.endsWith('/api/v1/account/export/exp-101') && init.method === 'GET') {
      return jsonResponse({
        export_id: 'exp-101',
        status: 'ready',
        download_url: 'https://downloads.example.test/exports/exp-101.zip',
        expires_at: '2026-12-25T12:00:00Z',
      });
    }
    return jsonResponse({}, 404);
  };

  const client = new WebAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchImpl: mockFetch,
  });
  const controller = new WebAccountSyncController(client);

  await controller.requestEmailOtp('export@example.org');
  await controller.verifyEmailOtp('123456');

  const queued = await controller.requestDataExport();
  assert.equal(queued?.export_id, 'exp-101');
  assert.equal(queued?.status, 'queued');
  assert.equal(controller.getState().exportRecord?.status, 'queued');

  const ready = await controller.refreshDataExportStatus();
  assert.equal(ready?.status, 'ready');
  assert.equal(ready?.download_url, 'https://downloads.example.test/exports/exp-101.zip');
  assert.equal(controller.getState().exportRecord?.expires_at, '2026-12-25T12:00:00Z');
  assert.ok(calls.every((c) => c.credentials === 'include'));
});

test('Web Account Deletion handles 403 REAUTH_REQUIRED -> fresh OTP -> 204 No Content and clears all state', async () => {
  let deleteAttempts = 0;

  const mockFetch = async (url, init = {}) => {
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse({ challenge_id: deleteAttempts > 0 ? 'ch-reauth' : 'ch-init' });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      const body = JSON.parse(String(init.body));
      assert.equal(body.platform, 'web');
      return jsonResponse({
        user: { id: 'u-del', email: 'delete@example.org' },
        device: { id: 'dev-del', device_name: 'Web Browser' },
        access_token: body.challenge_id === 'ch-reauth' ? 'tok-fresh' : 'tok-stale',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      return jsonResponse({
        changes: [
          {
            revision: 1,
            change_id: 'chg-1',
            entity_type: 'library_item',
            entity_id: 'sample-ar-001',
            operation: 'upsert',
            payload: { book_id: 'sample-ar-001', edition_id: 'ed-1', preferred_format: 'unicode' },
          },
        ],
        next_cursor: 1,
        has_more: false,
      });
    }
    if (url.endsWith('/api/v1/account/preferences')) {
      return jsonResponse({ sync_annotations_enabled: true });
    }
    if (url.endsWith('/api/v1/account/devices')) {
      return jsonResponse({
        devices: [{ device_id: 'dev-del', device_name: 'Web Browser', platform: 'web', device_class: 'web', is_current: true }],
      });
    }
    if (url.endsWith('/api/v1/account') && init.method === 'DELETE') {
      deleteAttempts += 1;
      if (deleteAttempts === 1) {
        return jsonResponse(
          { code: 'REAUTH_REQUIRED', message: 'recent re-authentication required before deleting account' },
          403,
        );
      }
      assert.equal(init.headers.Authorization, 'Bearer tok-fresh');
      return new Response(null, { status: 204 });
    }
    return jsonResponse({}, 404);
  };

  const client = new WebAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchImpl: mockFetch,
  });
  const controller = new WebAccountSyncController(client);

  await controller.requestEmailOtp('delete@example.org');
  await controller.verifyEmailOtp('111111');
  assert.equal(controller.getState().cloudShelf.length, 1);

  const firstAttempt = await controller.deleteAccount();
  assert.equal(firstAttempt, 'reauth_required');
  assert.equal(controller.getState().deleteReauthRequired, true);
  assert.equal(controller.getState().status, 'signed_in');

  const codeSent = await controller.requestDeleteReauthCode();
  assert.equal(codeSent, true);
  assert.equal(controller.getState().deleteReauthChallengeId, 'ch-reauth');

  const deleted = await controller.verifyDeleteReauthAndDelete('999888');
  assert.equal(deleted, true);

  const finalState = controller.getState();
  assert.equal(finalState.status, 'deleted');
  assert.equal(finalState.session, null);
  assert.equal(finalState.cloudShelf.length, 0);
  assert.equal(finalState.devices.length, 0);
  assert.equal(finalState.deleteReauthRequired, false);
  assert.equal(client.getAccessToken(), null);
});

test('Web client fails closed on 401 ACCOUNT_DELETED and clears in-memory state', async () => {
  let deletedOnServer = false;

  const mockFetch = async (url) => {
    if (url.endsWith('/api/v1/auth/otp/request')) {
      return jsonResponse({ challenge_id: 'ch-gone' });
    }
    if (url.endsWith('/api/v1/auth/otp/verify')) {
      return jsonResponse({
        user: { id: 'u-gone', email: 'gone@example.org' },
        device: { id: 'dev-gone', device_name: 'Web Browser' },
        access_token: 'tok-gone',
      });
    }
    if (url.includes('/api/v1/sync/pull')) {
      if (deletedOnServer) {
        return jsonResponse({ code: 'ACCOUNT_DELETED', message: 'account has been deleted' }, 401);
      }
      return jsonResponse({ changes: [], next_cursor: 1, has_more: false });
    }
    if (url.endsWith('/api/v1/account/preferences')) {
      return jsonResponse({ sync_annotations_enabled: true });
    }
    if (url.endsWith('/api/v1/account/devices')) {
      return jsonResponse({ devices: [] });
    }
    return jsonResponse({}, 404);
  };

  let controller;
  const client = new WebAuthSyncClient({
    baseUrl: 'https://api.example.test',
    fetchImpl: mockFetch,
    onAccountDeleted: () => controller.handleAccountDeleted(),
  });
  controller = new WebAccountSyncController(client);

  await controller.requestEmailOtp('gone@example.org');
  await controller.verifyEmailOtp('222333');

  deletedOnServer = true;
  const syncOk = await controller.syncNow();
  assert.equal(syncOk, false);
  assert.equal(controller.getState().status, 'deleted');
  assert.equal(controller.getState().session, null);
  assert.equal(client.getAccessToken(), null);
});

test('Wave 2 Web UI strings keep Urdu/Arabic/English zero-jargon, include 24h/30-day disclosure, and avoid forbidden fonts', () => {
  const forbiddenTerms = [
    'JWT',
    'SQLite',
    '410',
    '401',
    '403',
    'HMAC',
    'API',
    'HTTP',
    'tombstone',
    'Noto Nastaliq Urdu',
    'Jameel Noori',
  ];
  for (const lang of ['ur', 'ar', 'en']) {
    const strings = getWebUiStrings(lang);
    const joined = Object.values(strings).join(' ');
    for (const term of forbiddenTerms) {
      assert.equal(joined.includes(term), false, `Found forbidden term "${term}" in ${lang} UI strings`);
    }
    assert.ok(strings.deleteDisclosureBody.includes('24'), `Missing 24h disclosure in ${lang}`);
    assert.ok(strings.deleteDisclosureBody.includes('30'), `Missing 30-day disclosure in ${lang}`);
  }
});
