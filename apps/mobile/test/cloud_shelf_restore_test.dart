import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/auth/auth_sync_api_client.dart';
import 'package:maktabatul_kabeer/core/auth/secure_token_store.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_executor.dart';
import 'package:maktabatul_kabeer/features/account/account_sync_controller.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_panel.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_restore_controller.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_strings.dart';

class _FakeTransport implements HttpJsonTransport {
  _FakeTransport(this._handler);

  final Future<HttpJsonResponse> Function(String method, Uri uri) _handler;

  @override
  Future<HttpJsonResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) => _handler(method, uri);
}

void main() {
  const mb = 1024 * 1024;

  test(
    'AccountSyncController ingests library_item upserts and deletes from sync pull and clears cloudShelf on signOut',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('maktaba_shelf_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final manager = AccountDatabaseManager(tempDir);
      final localDb = manager.openGuestDatabase();
      addTearDown(localDb.close);
      localDb.setSetting('migrated_to_user_id', 'user-shelf-1');

      var pullCount = 0;
      final transport = _FakeTransport((method, uri) async {
        if (uri.path == '/api/v1/auth/otp/verify') {
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'access_token': 'jwt-shelf',
              'refresh_token': 'ref-shelf',
              'expires_in_seconds': 900,
              'user_id': 'user-shelf-1',
              'device_id': 'dev-shelf-1',
            }),
          );
        }
        if (uri.path == '/api/v1/sync/pull') {
          pullCount++;
          if (pullCount == 1) {
            return HttpJsonResponse(
              statusCode: 200,
              body: jsonEncode({
                'current_revision': 10,
                'min_available_revision': 0,
                'has_more': false,
                'changes': [
                  {
                    'revision': 9,
                    'change_id': 'chg-shelf-1',
                    'entity_type': 'library_item',
                    'entity_id': 'b-bukhari',
                    'operation': 'upsert',
                    'device_id': 'dev-other',
                    'server_received_at': '2026-12-24T12:00:00Z',
                    'payload': {
                      'book_id': 'b-bukhari',
                      'edition_id': 'ed-1',
                      'title': 'صحیح البخاری',
                      'preferred_format': 'unicode',
                      'compressed_bytes': 20 * mb,
                      'uncompressed_bytes': 60 * mb,
                      'is_unicode': true,
                    },
                  },
                  {
                    'revision': 10,
                    'change_id': 'chg-shelf-2',
                    'entity_type': 'library_item',
                    'entity_id': 'b-muslim',
                    'operation': 'upsert',
                    'device_id': 'dev-other',
                    'server_received_at': '2026-12-24T12:01:00Z',
                    'payload': {
                      'book_id': 'b-muslim',
                      'edition_id': 'ed-1',
                      'title': 'صحیح مسلم',
                      'preferred_format': 'unicode',
                      'compressed_bytes': 15 * mb,
                      'uncompressed_bytes': 45 * mb,
                      'is_unicode': true,
                    },
                  },
                ],
              }),
            );
          }
          return HttpJsonResponse(
            statusCode: 200,
            body: jsonEncode({
              'current_revision': 11,
              'min_available_revision': 0,
              'has_more': false,
              'changes': [
                {
                  'revision': 11,
                  'change_id': 'chg-shelf-3',
                  'entity_type': 'library_item',
                  'entity_id': 'b-muslim',
                  'operation': 'delete',
                  'device_id': 'dev-other',
                  'server_received_at': '2026-12-24T12:02:00Z',
                  'payload': {'book_id': 'b-muslim', 'edition_id': 'ed-1'},
                },
              ],
            }),
          );
        }
        if (uri.path == '/api/v1/auth/logout') {
          return const HttpJsonResponse(statusCode: 204, body: '');
        }
        return const HttpJsonResponse(statusCode: 200, body: '{}');
      });

      final client = HttpAuthSyncClient(
        baseUrl: 'https://api.maktabatulkabeer.example.org',
        tokenStore: InMemorySecureTokenStore(),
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

      expect(await ctrl.syncNow(activeDb: localDb), isTrue);
      expect(ctrl.cloudShelf.length, 2);
      expect(ctrl.cloudShelf.first.displayTitle, 'صحیح البخاری');

      expect(await ctrl.syncNow(activeDb: localDb), isTrue);
      expect(ctrl.cloudShelf.length, 1);
      expect(ctrl.cloudShelf.single.bookId, 'b-bukhari');

      await ctrl.signOut();
      expect(ctrl.cloudShelf, isEmpty);
    },
  );

  test(
    'CloudShelfRestoreController enforces K=2 disk guard, runs Smart Restore space fitting, and executes selective restore',
    () async {
      final restoredIds = <String>[];
      final ctrl = CloudShelfRestoreController(
        // 500 MB OS safety margin + room for b-small (~55 MB total overhead), not b-huge.
        availableFreeDiskBytes: 750 * mb,
        installedBookKeys: const {'b-already::ed-1'},
        restoreExecutor: (item) async {
          restoredIds.add(item.bookId);
          return true;
        },
      );
      addTearDown(ctrl.dispose);

      ctrl.syncShelfItems(const [
        CloudShelfItem(
          bookId: 'b-already',
          title: 'موجودہ کتاب',
          compressedBytes: 5 * mb,
          uncompressedBytes: 20 * mb,
        ),
        CloudShelfItem(
          bookId: 'b-small',
          title: 'مختصر کتاب',
          compressedBytes: 5 * mb,
          uncompressedBytes: 20 * mb,
        ),
        CloudShelfItem(
          bookId: 'b-huge',
          title: 'بڑی کتاب',
          compressedBytes: 90 * mb,
          uncompressedBytes: 300 * mb,
        ),
      ]);

      // Selecting all missing exceeds 750 MB due to 500 MB OS margin + K=2 overhead.
      ctrl.selectAllMissing();
      expect(ctrl.hasEnoughDiskSpace, isFalse);
      expect(ctrl.shortfallBytes, greaterThan(0));
      expect(await ctrl.restoreSelected(), 0);
      expect(ctrl.blockedByDiskGuard, isTrue);

      // Smart Restore automatically fits b-small and skips b-huge.
      final plan = ctrl.planSmartRestore();
      expect(plan.selectedKeys, ['b-small::ed-1']);
      expect(plan.skippedForSpaceKeys, ['b-huge::ed-1']);
      expect(plan.fitsDiskGuard, isTrue);
      expect(ctrl.hasEnoughDiskSpace, isTrue);

      final count = await ctrl.restoreSelected();
      expect(count, 1);
      expect(restoredIds, ['b-small']);
      expect(ctrl.stateFor('b-small::ed-1'), ShelfItemRestoreState.installed);
    },
  );

  testWidgets(
    'CloudShelfPanel renders Urdu RTL shelf, enforces disk guard warning, Smart Restore, and zero-jargon copy across ur/ar/en',
    (tester) async {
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
        final strings = CloudShelfStrings(locale);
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

      final restoreCtrl = CloudShelfRestoreController(
        availableFreeDiskBytes: 750 * mb,
        restoreExecutor: (_) async => true,
      );
      addTearDown(restoreCtrl.dispose);

      const shelfItems = [
        CloudShelfItem(
          bookId: 'b-small',
          title: 'مختصر سیرت',
          compressedBytes: 5 * mb,
          uncompressedBytes: 20 * mb,
        ),
        CloudShelfItem(
          bookId: 'b-huge',
          title: 'تفسیر کبیر',
          compressedBytes: 90 * mb,
          uncompressedBytes: 300 * mb,
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: CloudShelfPanel(
                    items: shelfItems,
                    restoreController: restoreCtrl,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('میری الماری'), findsOneWidget);
      expect(find.byKey(const Key('cloud_shelf_item_b-small')), findsOneWidget);
      expect(find.byKey(const Key('cloud_shelf_item_b-huge')), findsOneWidget);

      // Select all -> triggers low-space warning banner and disables restore button.
      await tester.ensureVisible(
        find.byKey(const Key('cloud_shelf_select_all_button')),
      );
      await tester.tap(find.byKey(const Key('cloud_shelf_select_all_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('cloud_shelf_low_space_warning')),
        findsOneWidget,
      );

      // Smart select -> trims to b-small and enables restore.
      await tester.ensureVisible(
        find.byKey(const Key('cloud_shelf_smart_select_button')),
      );
      await tester.tap(find.byKey(const Key('cloud_shelf_smart_select_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('cloud_shelf_low_space_warning')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('cloud_shelf_smart_trimmed_text')),
        findsOneWidget,
      );

      // Restore selected -> succeeds and marks 1/2 installed.
      await tester.ensureVisible(
        find.byKey(const Key('cloud_shelf_restore_button')),
      );
      await tester.tap(find.byKey(const Key('cloud_shelf_restore_button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('cloud_shelf_restore_done_text')),
        findsOneWidget,
      );
      expect(find.text('1/2'), findsOneWidget);
    },
  );
}
