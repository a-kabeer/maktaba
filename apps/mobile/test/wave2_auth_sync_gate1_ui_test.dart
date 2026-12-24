import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/auth/auth_sync_api_client.dart';
import 'package:maktabatul_kabeer/core/auth/secure_token_store.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_executor.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/sync/sync_client.dart';
import 'package:maktabatul_kabeer/features/account/account_lifecycle_strings.dart';
import 'package:maktabatul_kabeer/features/account/account_sync_controller.dart';
import 'package:maktabatul_kabeer/features/account/account_sync_panel.dart';

typedef _MockHandler =
    Future<HttpJsonResponse> Function(
      String method,
      Uri uri,
      Map<String, String> headers,
      String? body,
    );

class _FakeHttpJsonTransport implements HttpJsonTransport {
  _FakeHttpJsonTransport(this._handler);

  final _MockHandler _handler;
  final List<({String method, String path, String? body})> calls = [];

  @override
  Future<HttpJsonResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    calls.add((method: method, path: uri.path, body: body));
    return _handler(method, uri, headers, body);
  }
}

void main() {
  test(
    'HttpAuthSyncClient handles OTP login, auto-refresh on 401 TOKEN_EXPIRED, push/pull, and 410 snapshot recovery',
    () async {
      final tokenStore = InMemorySecureTokenStore();
      var pullCalls = 0;
      var refreshed = false;

      final transport = _FakeHttpJsonTransport((
        method,
        uri,
        headers,
        body,
      ) async {
        if (uri.path == '/api/v1/auth/otp/request') {
          return const HttpJsonResponse(
            statusCode: 202,
            body: '{"status":"accepted"}',
          );
        }
        if (uri.path == '/api/v1/auth/otp/verify') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': 'jwt-initial',
              'refresh_token': 'ref-1',
              'expires_in_seconds': 900,
              'user_id': 'user-101',
              'device_id': 'dev-1',
            }),
          );
        }
        if (uri.path == '/api/v1/auth/token/refresh') {
          refreshed = true;
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': 'jwt-rotated',
              'refresh_token': 'ref-2',
              'expires_in_seconds': 900,
              'user_id': 'user-101',
              'device_id': 'dev-1',
            }),
          );
        }
        if (uri.path == '/api/v1/sync/push') {
          if (headers['Authorization'] == 'Bearer jwt-initial') {
            return HttpJsonResponse(
              statusCode: 401,
              body: jsonEncode({
                'code': 'TOKEN_EXPIRED',
                'message': 'access token expired',
              }),
            );
          }
          final payload = jsonDecode(body!) as Map<String, dynamic>;
          final changes = payload['changes'] as List<dynamic>;
          final first = changes.first as Map<String, dynamic>;
          // Plural 'bookmarks' must be normalized to singular 'bookmark'.
          expect(first['entity_type'], 'bookmark');
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'current_revision': 7,
              'results': [
                {
                  'change_id': first['change_id'],
                  'status': 'acked',
                  'server_revision': 7,
                },
              ],
            }),
          );
        }
        if (uri.path == '/api/v1/sync/pull') {
          pullCalls++;
          return HttpJsonResponse(
            statusCode: 410,
            body: jsonEncode({
              'code': 'RESYNC_REQUIRED',
              'message': 'cursor behind min_available_revision',
              'details': {'min_available_revision': 12},
            }),
          );
        }
        if (uri.path == '/api/v1/sync/snapshot/init') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'snapshot_revision': 15,
              'entity_types': ['note'],
            }),
          );
        }
        if (uri.path == '/api/v1/sync/snapshot/page') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'snapshot_revision': 15,
              'entity_type': 'note',
              'next_after_id': null,
              'has_more': false,
              'items': [
                {
                  'entity_id': 'note-snap-1',
                  'revision': 15,
                  'payload': {
                    'book_id': 'b-bukhari',
                    'edition_id': 'ed-1',
                    'body_markdown': 'سنیپ شاٹ سے بحال شدہ نوٹ',
                    'updated_at': '2026-12-24T10:00:00Z',
                  },
                },
              ],
            }),
          );
        }
        return const HttpJsonResponse(statusCode: 404, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: tokenStore,
        httpTransport: transport,
      );

      await client.requestOtp(email: 'scholar@example.org', locale: 'ur');
      final session = await client.verifyOtp(
        email: 'scholar@example.org',
        code: '123456',
        deviceId: 'dev-1',
        deviceName: 'Pixel 9',
      );
      expect(session.userId, 'user-101');

      final pushRes = await client.push(const [
        SyncOutboxItem(
          changeId: 'chg-1',
          entityType: 'bookmarks',
          entityId: 'bm-1',
          operation: 'upsert',
          baseRevision: 0,
          payloadJson: '{"book_id":"b-bukhari","volume":1,"page":3}',
        ),
      ]);
      expect(refreshed, isTrue);
      expect(pushRes.currentRevision, 7);
      expect(pushRes.acceptedChangeIds, ['chg-1']);

      await expectLater(
        client.pullPage(sinceRevision: 1),
        throwsA(
          isA<ResyncRequiredException>().having(
            (e) => e.minAvailableRevision,
            'minAvailableRevision',
            12,
          ),
        ),
      );
      expect(pullCalls, 1);

      final recovered = <SnapshotPageItem>[];
      final snapRev = await client.recoverFullSnapshot(
        onPage: (_, items) => recovered.addAll(items),
      );
      expect(snapRev, 15);
      expect(recovered.single.entityId, 'note-snap-1');
    },
  );

  test(
    'AccountSyncController enforces Gate 1 (no silent merge), executes migration, handles 410 resync, and fails closed on 401 DEVICE_REVOKED',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('maktaba_w2s1_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final manager = AccountDatabaseManager(tempDir);
      final guestDb = manager.openGuestDatabase();
      addTearDown(guestDb.close);

      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-guest-1',
          bookId: 'b-bukhari',
          volume: 1,
          page: 3,
        ),
      );

      final tokenStore = InMemorySecureTokenStore();
      var forceRevoked = false;

      final transport = _FakeHttpJsonTransport((
        method,
        uri,
        headers,
        body,
      ) async {
        if (forceRevoked) {
          return HttpJsonResponse(
            statusCode: 401,
            body: jsonEncode({
              'code': 'DEVICE_REVOKED',
              'message': 'device revoked',
            }),
          );
        }
        if (uri.path == '/api/v1/auth/otp/verify') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': 'jwt-ok',
              'refresh_token': 'ref-ok',
              'expires_in_seconds': 900,
              'user_id': 'user-77',
              'device_id': 'dev-77',
            }),
          );
        }
        if (uri.path == '/api/v1/sync/push') {
          final parsed = jsonDecode(body!) as Map<String, dynamic>;
          final changes = parsed['changes'] as List<dynamic>;
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'current_revision': 20,
              'results': [
                for (final c in changes)
                  {
                    'change_id': (c as Map<String, dynamic>)['change_id'],
                    'status': 'acked',
                    'server_revision': 20,
                  },
              ],
            }),
          );
        }
        if (uri.path == '/api/v1/sync/pull') {
          return HttpJsonResponse(
            statusCode: 410,
            body: jsonEncode({
              'code': 'RESYNC_REQUIRED',
              'message': 'pruned',
              'details': {'min_available_revision': 19},
            }),
          );
        }
        if (uri.path == '/api/v1/sync/snapshot/init') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'snapshot_revision': 22,
              'entity_types': ['note'],
            }),
          );
        }
        if (uri.path == '/api/v1/sync/snapshot/page') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'snapshot_revision': 22,
              'entity_type': 'note',
              'next_after_id': null,
              'has_more': false,
              'items': [
                {
                  'entity_id': 'note-from-snap',
                  'revision': 22,
                  'payload': {
                    'book_id': 'b-anwar',
                    'edition_id': 'ed-1',
                    'body_markdown': 'بحال شدہ تحقیقی نوٹ',
                    'updated_at': '2026-12-24T11:00:00Z',
                  },
                },
              ],
            }),
          );
        }
        return const HttpJsonResponse(statusCode: 200, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: tokenStore,
        httpTransport: transport,
      );

      final ctrl = AccountSyncController(
        apiClient: client,
        migrationWorkspaceOpener: (uid, devId) async {
          final targetUserDb = manager.openUserDatabase(
            userId: uid,
            deviceId: devId,
          );
          final journal = GuestMigrationJournalStore.open(
            manager.migrationJournalDbPath,
          );
          return MigrationWorkspaceHandles(
            guestDb: guestDb,
            targetUserDb: targetUserDb,
            journalStore: journal,
            close: () {
              journal.close();
              targetUserDb.close();
            },
          );
        },
      );
      addTearDown(ctrl.dispose);

      // 1. Verify OTP -> MUST enter authenticatedLocalOnly because guestDb has 1 bookmark.
      final loggedIn = await ctrl.verifyOtp(
        email: 'reader@example.org',
        code: '654321',
        guestDb: guestDb,
      );
      expect(loggedIn, isTrue);
      expect(ctrl.mode, AccountSyncMode.authenticatedLocalOnly);
      expect(ctrl.shouldShowMigrationCard, isTrue);
      expect(ctrl.guestItemCount, 1);

      // Sync is blocked until Gate 1 migration finishes.
      final blockedSync = await ctrl.syncNow(activeDb: guestDb);
      expect(blockedSync, isFalse);
      expect(ctrl.errorCode, 'SYNC_PAUSED_LOCAL_ONLY');

      // 2. Explicit Gate 1 migration -> finalizes and unlocks authenticatedSynced.
      final migResult = await ctrl.runOrResumeGuestMigration();
      expect(migResult, isNotNull);
      expect(migResult!.guestDbFinalized, isTrue);
      expect(ctrl.mode, AccountSyncMode.authenticatedSynced);
      expect(guestDb.getSetting('migrated_to_user_id'), 'user-77');

      // 3. SyncNow triggers 410 RESYNC_REQUIRED -> recovers snapshot into userDb.
      final userDb = manager.openUserDatabase(
        userId: 'user-77',
        deviceId: 'dev-77',
      );
      addTearDown(userDb.close);

      final synced = await ctrl.syncNow(activeDb: userDb);
      expect(synced, isTrue);
      expect(ctrl.syncPhase, SyncStatusPhase.synced);
      expect(ctrl.lastSyncedRevision, 22);
      expect(userDb.listNotes().single.id, 'note-from-snap');

      // 4. 401 DEVICE_REVOKED fails closed: clears tokens, locks sync, preserves local notes.
      forceRevoked = true;
      final afterRevoke = await ctrl.syncNow(activeDb: userDb);
      expect(afterRevoke, isFalse);
      expect(ctrl.deviceRevoked, isTrue);
      expect(ctrl.syncPhase, SyncStatusPhase.deviceRevoked);
      expect(ctrl.mode, AccountSyncMode.authenticatedLocalOnly);
      expect(await tokenStore.readTokens(), isNull);
      expect(userDb.listNotes().single.id, 'note-from-snap');
    },
  );

  testWidgets(
    'AccountSyncPanel renders Urdu RTL OTP login, Gate 1 migration prompt, Sync, and Devices revoke',
    (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('maktaba_w2ui_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final manager = AccountDatabaseManager(tempDir);
      final guestDb = manager.openGuestDatabase();
      addTearDown(guestDb.close);

      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-ui-1',
          bookId: 'b-bukhari',
          volume: 1,
          page: 3,
        ),
      );

      final tokenStore = InMemorySecureTokenStore();
      var revokedOther = false;

      final transport = _FakeHttpJsonTransport((
        method,
        uri,
        headers,
        body,
      ) async {
        if (uri.path == '/api/v1/auth/otp/request') {
          return const HttpJsonResponse(
            statusCode: 202,
            body: '{"status":"accepted"}',
          );
        }
        if (uri.path == '/api/v1/auth/otp/verify') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': 'jwt-ui',
              'refresh_token': 'ref-ui',
              'expires_in_seconds': 900,
              'user_id': 'user-ui',
              'device_id': 'dev-ui',
            }),
          );
        }
        if (uri.path == '/api/v1/sync/push') {
          final parsed = jsonDecode(body!) as Map<String, dynamic>;
          final changes = parsed['changes'] as List<dynamic>;
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'current_revision': 5,
              'results': [
                for (final c in changes)
                  {
                    'change_id': (c as Map<String, dynamic>)['change_id'],
                    'status': 'acked',
                    'server_revision': 5,
                  },
              ],
            }),
          );
        }
        if (uri.path == '/api/v1/sync/pull') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'current_revision': 5,
              'min_available_revision': 0,
              'has_more': false,
              'changes': const [],
            }),
          );
        }
        if (uri.path == '/api/v1/account/devices') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'devices': [
                {
                  'device_id': 'dev-ui',
                  'device_name': 'My Android',
                  'platform': 'android',
                  'last_seen_at': '2026-12-24T12:00:00Z',
                  'revoked_at': null,
                  'is_current': true,
                },
                {
                  'device_id': 'dev-old',
                  'device_name': 'Old Tablet',
                  'platform': 'android',
                  'last_seen_at': '2026-12-20T12:00:00Z',
                  'revoked_at': revokedOther ? '2026-12-24T12:05:00Z' : null,
                  'is_current': false,
                },
              ],
            }),
          );
        }
        if (uri.path == '/api/v1/account/devices/dev-old/revoke') {
          revokedOther = true;
          return const HttpJsonResponse(statusCode: 204, body: '');
        }
        if (uri.path == '/api/v1/auth/logout') {
          return const HttpJsonResponse(statusCode: 204, body: '');
        }
        return const HttpJsonResponse(statusCode: 200, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: tokenStore,
        httpTransport: transport,
      );

      final ctrl = AccountSyncController(
        apiClient: client,
        migrationWorkspaceOpener: (uid, devId) async {
          final targetDb = manager.openUserDatabase(
            userId: uid,
            deviceId: devId,
          );
          final journal = GuestMigrationJournalStore.open(
            manager.migrationJournalDbPath,
          );
          return MigrationWorkspaceHandles(
            guestDb: guestDb,
            targetUserDb: targetDb,
            journalStore: journal,
            close: () {
              journal.close();
              targetDb.close();
            },
          );
        },
      );
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountSyncControllerProvider.overrideWithValue(ctrl),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: AccountSyncPanel(database: guestDb),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts in Guest mode (Urdu) with collapsed sign-in form.
      expect(find.text('مہمان'), findsOneWidget);
      await tester.tap(find.byKey(const Key('auth_open_sign_in_button')));
      await tester.pumpAndSettle();

      // Step 1: Enter email and request OTP.
      await tester.enterText(
        find.byKey(const Key('auth_email_field')),
        'reader@example.org',
      );
      await tester.tap(find.byKey(const Key('auth_send_otp_button')));
      await tester.pumpAndSettle();

      // Step 2: Enter 6-digit OTP and verify.
      await tester.enterText(
        find.byKey(const Key('auth_otp_field')),
        '123456',
      );
      await tester.tap(find.byKey(const Key('auth_verify_otp_button')));
      await tester.pumpAndSettle();

      // Gate 1 migration card must appear (no silent merge).
      expect(find.byKey(const Key('gate1_migration_card')), findsOneWidget);
      expect(find.text('صرف مقامی'), findsOneWidget);

      // Step 3: Tap Migrate -> transitions to Synced mode.
      await tester.tap(find.byKey(const Key('gate1_migrate_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gate1_migration_card')), findsNothing);
      expect(find.text('ہم آہنگ'), findsOneWidget);

      // Step 4: Refresh devices & revoke old device.
      await tester.ensureVisible(
        find.byKey(const Key('refresh_devices_button')),
      );
      await tester.tap(find.byKey(const Key('refresh_devices_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device_tile_dev-old')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('revoke_device_dev-old')),
      );
      await tester.tap(find.byKey(const Key('revoke_device_dev-old')));
      await tester.pumpAndSettle();
      expect(find.text('منسوخ شدہ'), findsOneWidget);
    },
  );

  test(
    'AccountSyncController supports data export lifecycle (202 queued -> 200 ready) and permanent deletion with 403 REAUTH_REQUIRED -> fresh OTP -> 204 while preserving local SQLite data',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('maktaba_exp_del_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final manager = AccountDatabaseManager(tempDir);
      final localDb = manager.openGuestDatabase();
      addTearDown(localDb.close);

      localDb.upsertNote(
        const NoteRow(
          id: 'note-local-safe',
          bookId: 'b-bukhari',
          bodyMarkdown: 'مقامی نوٹ محفوظ رہنا چاہیے',
          updatedAt: '2026-12-24T12:00:00Z',
        ),
      );
      // Mark guest DB already migrated so login enters authenticatedSynced directly.
      localDb.setSetting('migrated_to_user_id', 'user-del-1');

      final tokenStore = InMemorySecureTokenStore();
      var reauthed = false;

      final transport = _FakeHttpJsonTransport((
        method,
        uri,
        headers,
        body,
      ) async {
        if (uri.path == '/api/v1/auth/otp/request') {
          return const HttpJsonResponse(
            statusCode: 202,
            body: '{"status":"accepted"}',
          );
        }
        if (uri.path == '/api/v1/auth/otp/verify') {
          final parsed = jsonDecode(body!) as Map<String, dynamic>;
          final isFresh = parsed['code'] == '999888';
          if (isFresh) reauthed = true;
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': isFresh ? 'jwt-fresh' : 'jwt-stale',
              'refresh_token': 'ref-del',
              'expires_in_seconds': 900,
              'user_id': 'user-del-1',
              'device_id': 'dev-del-1',
            }),
          );
        }
        if (method == 'POST' && uri.path == '/api/v1/account/export') {
          return HttpJsonResponse(
            statusCode: 202,
            body: jsonEncode({
              'export_id': 'exp-42',
              'status': 'queued',
              'download_url': null,
              'expires_at': null,
            }),
          );
        }
        if (method == 'GET' && uri.path == '/api/v1/account/export/exp-42') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'export_id': 'exp-42',
              'status': 'ready',
              'download_url':
                  'https://exports.maktabatulkabeer.example.org/exp-42.zip',
              'expires_at': '2026-12-25T12:00:00Z',
            }),
          );
        }
        if (method == 'DELETE' && uri.path == '/api/v1/account') {
          if (!reauthed || headers['Authorization'] != 'Bearer jwt-fresh') {
            return HttpJsonResponse(
              statusCode: 403,
              body: jsonEncode({
                'code': 'REAUTH_REQUIRED',
                'message': 'recent re-authentication required',
              }),
            );
          }
          return const HttpJsonResponse(statusCode: 204, body: '');
        }
        return const HttpJsonResponse(statusCode: 404, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: tokenStore,
        httpTransport: transport,
      );
      final ctrl = AccountSyncController(apiClient: client);
      addTearDown(ctrl.dispose);

      final signedIn = await ctrl.verifyOtp(
        email: 'user@example.org',
        code: '123456',
        guestDb: localDb,
      );
      expect(signedIn, isTrue);

      // 1. Export: 202 queued -> 200 ready with downloadUrl.
      final queued = await ctrl.requestDataExport();
      expect(queued?.exportId, 'exp-42');
      expect(queued?.status, 'queued');

      final ready = await ctrl.refreshDataExportStatus();
      expect(ready?.status, 'ready');
      expect(
        ready?.downloadUrl,
        'https://exports.maktabatulkabeer.example.org/exp-42.zip',
      );

      // 2. First DELETE hits 403 REAUTH_REQUIRED.
      final firstAttempt = await ctrl.deleteAccount();
      expect(firstAttempt, AccountDeleteOutcome.reauthRequired);
      expect(ctrl.deleteReauthRequired, isTrue);
      expect(ctrl.isAuthenticated, isTrue);

      // 3. Request fresh code & verify + delete -> 204 No Content.
      expect(await ctrl.requestDeleteReauthCode(locale: 'ur'), isTrue);
      expect(ctrl.deleteReauthOtpSent, isTrue);

      final secondAttempt = await ctrl.verifyDeleteReauthAndDelete(
        code: '999888',
        activeDb: localDb,
      );
      expect(secondAttempt, AccountDeleteOutcome.deleted);
      expect(ctrl.isAuthenticated, isFalse);
      expect(ctrl.mode, AccountSyncMode.guest);
      expect(ctrl.accountDeleted, isTrue);
      expect(await tokenStore.readTokens(), isNull);

      // Offline-first invariant: local SQLite note remains untouched.
      expect(localDb.listNotes().single.id, 'note-local-safe');
    },
  );

  test(
    'AccountSyncController fails closed on 401 ACCOUNT_DELETED, clears tokens, returns to Guest mode, and preserves local SQLite data',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('maktaba_401_del_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final manager = AccountDatabaseManager(tempDir);
      final localDb = manager.openGuestDatabase();
      addTearDown(localDb.close);

      localDb.addBookmark(
        const BookmarkRow(
          id: 'bm-keep-local',
          bookId: 'b-bukhari',
          volume: 1,
          page: 9,
        ),
      );
      localDb.setSetting('migrated_to_user_id', 'user-gone');

      final tokenStore = InMemorySecureTokenStore();
      var accountDeletedRemote = false;

      final transport = _FakeHttpJsonTransport((
        method,
        uri,
        headers,
        body,
      ) async {
        if (accountDeletedRemote) {
          return HttpJsonResponse(
            statusCode: 401,
            body: jsonEncode({
              'code': 'ACCOUNT_DELETED',
              'message': 'account has been deleted',
            }),
          );
        }
        if (uri.path == '/api/v1/auth/otp/verify') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': 'jwt-live',
              'refresh_token': 'ref-live',
              'expires_in_seconds': 900,
              'user_id': 'user-gone',
              'device_id': 'dev-gone',
            }),
          );
        }
        return const HttpJsonResponse(statusCode: 200, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: tokenStore,
        httpTransport: transport,
      );
      final ctrl = AccountSyncController(apiClient: client);
      addTearDown(ctrl.dispose);

      expect(
        await ctrl.verifyOtp(
          email: 'gone@example.org',
          code: '123456',
          guestDb: localDb,
        ),
        isTrue,
      );

      accountDeletedRemote = true;
      final refreshed = await ctrl.refreshDevices();
      expect(refreshed, isFalse);
      expect(ctrl.isAuthenticated, isFalse);
      expect(ctrl.mode, AccountSyncMode.guest);
      expect(ctrl.accountDeleted, isTrue);
      expect(await tokenStore.readTokens(), isNull);
      expect(localDb.listBookmarks().single.id, 'bm-keep-local');
    },
  );

  testWidgets(
    'AccountSyncPanel renders Urdu export & permanent deletion flow with 403 re-auth and zero-jargon 24h/30-day disclosure across ur/ar/en',
    (tester) async {
      // Zero-jargon & mandatory ADR-001 v1.3 (24h / 30 days) check across all 3 locales.
      const forbiddenTokens = [
        'JWT',
        'SQLite',
        '401',
        '403',
        '410',
        'HMAC',
        'tombstone',
        'API',
        'HTTP',
        'cursor',
        'snapshot',
      ];
      for (final locale in ['ur', 'ar', 'en']) {
        final strings = AccountLifecycleStrings(locale);
        expect(strings.deleteDisclosure, contains('24'));
        expect(strings.deleteDisclosure, contains('30'));
        for (final text in strings.allUserFacingStrings()) {
          for (final forbidden in forbiddenTokens) {
            expect(
              text.toLowerCase(),
              isNot(contains(forbidden.toLowerCase())),
              reason: 'Locale $locale leaked jargon "$forbidden" in: $text',
            );
          }
        }
      }

      final tempDir = Directory.systemTemp.createTempSync('maktaba_ui_del_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final manager = AccountDatabaseManager(tempDir);
      final localDb = manager.openGuestDatabase();
      addTearDown(localDb.close);
      localDb.setSetting('migrated_to_user_id', 'user-ui-del');

      final tokenStore = InMemorySecureTokenStore();
      var reauthed = false;

      final transport = _FakeHttpJsonTransport((
        method,
        uri,
        headers,
        body,
      ) async {
        if (uri.path == '/api/v1/auth/otp/request') {
          return const HttpJsonResponse(
            statusCode: 202,
            body: '{"status":"accepted"}',
          );
        }
        if (uri.path == '/api/v1/auth/otp/verify') {
          final parsed = jsonDecode(body!) as Map<String, dynamic>;
          final isFresh = parsed['code'] == '654321';
          if (isFresh) reauthed = true;
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': isFresh ? 'jwt-fresh-ui' : 'jwt-old-ui',
              'refresh_token': 'ref-ui-del',
              'expires_in_seconds': 900,
              'user_id': 'user-ui-del',
              'device_id': 'dev-ui-del',
            }),
          );
        }
        if (method == 'POST' && uri.path == '/api/v1/account/export') {
          return HttpJsonResponse(
            statusCode: 202,
            body: jsonEncode({
              'export_id': 'exp-ui-1',
              'status': 'queued',
            }),
          );
        }
        if (method == 'GET' && uri.path == '/api/v1/account/export/exp-ui-1') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'export_id': 'exp-ui-1',
              'status': 'ready',
              'download_url':
                  'https://exports.maktabatulkabeer.example.org/exp-ui-1.zip',
            }),
          );
        }
        if (method == 'DELETE' && uri.path == '/api/v1/account') {
          if (!reauthed) {
            return HttpJsonResponse(
              statusCode: 403,
              body: jsonEncode({
                'code': 'REAUTH_REQUIRED',
                'message': 'reauth required',
              }),
            );
          }
          return const HttpJsonResponse(statusCode: 204, body: '');
        }
        return const HttpJsonResponse(statusCode: 200, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: tokenStore,
        httpTransport: transport,
      );
      final ctrl = AccountSyncController(apiClient: client);
      addTearDown(ctrl.dispose);

      expect(
        await ctrl.verifyOtp(
          email: 'reader@example.org',
          code: '123456',
          guestDb: localDb,
        ),
        isTrue,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountSyncControllerProvider.overrideWithValue(ctrl),
          ],
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: AccountSyncPanel(database: localDb),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Export card: request -> refresh -> download URL visible.
      await tester.ensureVisible(
        find.byKey(const Key('account_export_request_button')),
      );
      await tester.tap(find.byKey(const Key('account_export_request_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account_export_status_text')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('account_export_refresh_button')),
      );
      await tester.tap(find.byKey(const Key('account_export_refresh_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account_export_download_url')), findsOneWidget);

      // Delete card: ADR-001 disclosure visible, confirm checkbox, hit 403 re-auth, complete deletion.
      expect(find.byKey(const Key('account_delete_disclosure')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('account_delete_confirm_checkbox')),
      );
      await tester.tap(
        find.byKey(const Key('account_delete_confirm_checkbox')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('account_delete_button')));
      await tester.tap(find.byKey(const Key('account_delete_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('account_delete_reauth_box')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('account_delete_send_reauth_otp_button')),
      );
      await tester.tap(
        find.byKey(const Key('account_delete_send_reauth_otp_button')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('account_delete_reauth_otp_field')),
      );
      await tester.enterText(
        find.byKey(const Key('account_delete_reauth_otp_field')),
        '654321',
      );
      await tester.ensureVisible(
        find.byKey(const Key('account_delete_confirm_reauth_button')),
      );
      await tester.tap(
        find.byKey(const Key('account_delete_confirm_reauth_button')),
      );
      await tester.pumpAndSettle();

      // Returned to Guest mode with deletion confirmation banner.
      expect(find.byKey(const Key('account_deleted_banner')), findsOneWidget);
      expect(find.text('مہمان'), findsOneWidget);
    },
  );
}
