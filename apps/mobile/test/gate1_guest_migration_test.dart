import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/identity/db_identity.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_executor.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_journal.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/sync/sync_client.dart';

class _CrashSimulatingSyncTransport implements SyncTransport {
  _CrashSimulatingSyncTransport({
    this.crashOnCallNumber,
    this.rejectChangeIds = const {},
  });

  int? crashOnCallNumber;
  Set<String> rejectChangeIds;
  int callCount = 0;
  int serverRevision = 100;
  final List<String> allSeenChangeIds = [];
  final Map<String, SyncOutboxItem> serverLedger = {};

  @override
  Future<SyncPushResponse> push(List<SyncOutboxItem> batch) async {
    callCount++;
    for (final item in batch) {
      allSeenChangeIds.add(item.changeId);
    }
    if (crashOnCallNumber != null && callCount == crashOnCallNumber) {
      throw StateError('Simulated mid-push process crash');
    }

    final accepted = <String>[];
    for (final item in batch) {
      if (!rejectChangeIds.contains(item.changeId)) {
        // Idempotent server ledger keyed by change_id
        serverLedger.putIfAbsent(item.changeId, () => item);
        accepted.add(item.changeId);
      }
    }
    serverRevision++;
    return SyncPushResponse(
      acceptedChangeIds: accepted,
      conflicts: const [],
      currentRevision: serverRevision,
    );
  }

  @override
  Future<int> pullSince(int cursor) async => serverRevision;
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('maktaba_gate1_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test(
    'F-115 AccountDatabaseManager enforces db_identity isolation and AUTHENTICATED_LOCAL_ONLY mode',
    () {
      final manager = AccountDatabaseManager(tempDir);

      final guestDb = manager.openForMode(mode: AccountSyncMode.guest);
      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-guest-1',
          bookId: 'sample-ur-002',
          volume: 1,
          page: 12,
          label: 'مہمان نشان',
        ),
      );
      guestDb.close();

      // Opening guest DB file as an authenticated user must fail closed.
      expect(
        () => LocalUserDatabase.open(
          manager.guestDbPath,
          context: const AuthenticatedSessionContext(
            userId: 'user-a',
            deviceId: 'dev-1',
          ),
        ),
        throwsStateError,
      );

      // AUTHENTICATED_LOCAL_ONLY opens isolated user_data_user-a.db and leaves guest DB untouched.
      final userADb = manager.openForMode(
        mode: AccountSyncMode.authenticatedLocalOnly,
        userId: 'user-a',
        deviceId: 'dev-1',
      );
      expect(userADb.listBookmarks(), isEmpty);
      userADb.addBookmark(
        const BookmarkRow(
          id: 'bm-user-a-1',
          ownerUserId: 'user-a',
          bookId: 'sample-ar-001',
          volume: 1,
          page: 5,
        ),
      );
      userADb.close();

      // Opening user-a DB as user-b must fail closed.
      expect(
        () => LocalUserDatabase.open(
          manager.userDbPath('user-a'),
          context: const AuthenticatedSessionContext(
            userId: 'user-b',
            deviceId: 'dev-2',
          ),
        ),
        throwsStateError,
      );

      // Guest DB remains completely intact and isolated.
      final guestReopened = manager.openGuestDatabase();
      expect(guestReopened.listBookmarks().single.id, 'bm-guest-1');
      guestReopened.close();
    },
  );

  test(
    'F-115 crash-safe migration resumes after mid-push crash with identical change_ids and zero duplicates',
    () async {
      final manager = AccountDatabaseManager(tempDir);
      final guestDb = manager.openGuestDatabase();
      final userDb = manager.openUserDatabase(
        userId: 'user-42',
        deviceId: 'dev-1',
      );
      final journalStore = GuestMigrationJournalStore.open(
        manager.migrationJournalDbPath,
      );

      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-1',
          bookId: 'sample-ur-002',
          volume: 1,
          page: 10,
        ),
      );
      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-2',
          bookId: 'sample-ur-002',
          volume: 1,
          page: 20,
        ),
      );
      guestDb.upsertNote(
        const NoteRow(
          id: 'note-1',
          bookId: 'sample-ur-002',
          editionId: 'ed-1',
          passageId: 'p-1',
          bodyMarkdown: 'تحقیقی نوٹ',
          updatedAt: '2026-12-24T10:00:00Z',
        ),
      );

      var counter = 0;
      String nextUuid() => 'uuid-${++counter}';

      // Batch size 1 -> 1st push succeeds, 2nd push crashes!
      final transport = _CrashSimulatingSyncTransport(crashOnCallNumber: 2);
      final executor = GuestMigrationExecutor(
        journalStore: journalStore,
        transport: transport,
        nextUuid: nextUuid,
        batchSize: 1,
      );

      await expectLater(
        executor.execute(
          guestDb: guestDb,
          targetUserDb: userDb,
          targetUserId: 'user-42',
        ),
        throwsStateError,
      );

      // Verify guest DB was NOT finalized and 1 row was already durably acked.
      expect(guestDb.getSetting('migrated_to_user_id'), isNull);
      final activeRun = journalStore.getActiveRun('user-42');
      expect(activeRun, isNotNull);
      expect(activeRun!.state, GuestMigrationState.pushing);
      final midRows = journalStore.listJournalRows(activeRun.migrationId);
      expect(midRows.length, 3);
      expect(
        midRows.where((r) => r.status == MigrationRowStatus.acked).length,
        1,
      );
      final stagedChangeIds = midRows.map((r) => r.changeId).toList();

      // Simulate restart: close and reopen journal store, clear crash trigger, resume.
      journalStore.close();
      final reopenedJournal = GuestMigrationJournalStore.open(
        manager.migrationJournalDbPath,
      );
      transport.crashOnCallNumber = null;

      final resumedExecutor = GuestMigrationExecutor(
        journalStore: reopenedJournal,
        transport: transport,
        nextUuid: nextUuid,
        batchSize: 1,
      );

      final result = await resumedExecutor.execute(
        guestDb: guestDb,
        targetUserDb: userDb,
        targetUserId: 'user-42',
      );

      expect(result.resumedFromExistingRun, isTrue);
      expect(result.state, GuestMigrationState.finalized);
      expect(result.guestDbFinalized, isTrue);
      expect(result.ackedRows, 3);
      expect(result.failedRows, 0);

      // Exact same change_ids preserved; zero duplicate entities on server or target DB.
      final finalRows = reopenedJournal.listJournalRows(result.migrationId);
      expect(finalRows.map((r) => r.changeId).toList(), stagedChangeIds);
      expect(transport.serverLedger.length, 3);
      expect(userDb.listBookmarks().length, 2);
      expect(userDb.listNotes().length, 1);
      expect(userDb.listBookmarks().every((b) => b.ownerUserId == 'user-42'), isTrue);
      expect(userDb.listBookmarks().every((b) => b.syncState == 'synced'), isTrue);
      expect(guestDb.getSetting('migrated_to_user_id'), 'user-42');

      reopenedJournal.close();
      guestDb.close();
      userDb.close();
    },
  );

  test(
    'F-115 remaps colliding UUIDs and rewrites note conflict_of_id without overwriting target rows',
    () async {
      final manager = AccountDatabaseManager(tempDir);
      final guestDb = manager.openGuestDatabase();
      final userDb = manager.openUserDatabase(
        userId: 'user-99',
        deviceId: 'dev-1',
      );
      final journalStore = GuestMigrationJournalStore.inMemory();

      // Target user already owns a note with id 'note-shared'.
      userDb.upsertNote(
        const NoteRow(
          id: 'note-shared',
          ownerUserId: 'user-99',
          bookId: 'sample-ar-001',
          editionId: 'ed-1',
          bodyMarkdown: 'Existing server note',
          updatedAt: '2026-12-20T00:00:00Z',
          syncState: 'synced',
        ),
      );

      // Guest has colliding 'note-shared' and a child conflict note referencing it.
      guestDb.upsertNote(
        const NoteRow(
          id: 'note-shared',
          bookId: 'sample-ur-002',
          editionId: 'ed-1',
          bodyMarkdown: 'Guest note with colliding ID',
          updatedAt: '2026-12-24T00:00:00Z',
        ),
      );
      guestDb.upsertNote(
        const NoteRow(
          id: 'note-child',
          bookId: 'sample-ur-002',
          editionId: 'ed-1',
          bodyMarkdown: 'Conflict copy referencing parent',
          conflictOfId: 'note-shared',
          updatedAt: '2026-12-24T00:01:00Z',
        ),
      );

      var seq = 0;
      final executor = GuestMigrationExecutor(
        journalStore: journalStore,
        transport: _CrashSimulatingSyncTransport(),
        nextUuid: () => 'remapped-${++seq}',
      );

      final result = await executor.execute(
        guestDb: guestDb,
        targetUserDb: userDb,
        targetUserId: 'user-99',
      );

      expect(result.state, GuestMigrationState.finalized);
      final allTargetNotes = userDb.listNotes();
      expect(allTargetNotes.length, 3);
      expect(
        allTargetNotes.singleWhere((n) => n.id == 'note-shared').bodyMarkdown,
        'Existing server note',
      );
      final migratedParent = allTargetNotes.singleWhere(
        (n) => n.bodyMarkdown == 'Guest note with colliding ID',
      );
      expect(migratedParent.id, isNot('note-shared'));
      final migratedChild = allTargetNotes.singleWhere(
        (n) => n.id == 'note-child',
      );
      expect(migratedChild.conflictOfId, migratedParent.id);

      journalStore.close();
      guestDb.close();
      userDb.close();
    },
  );

  test(
    'F-115 refuses finalization on partial ack failure and rejects non-guest rows',
    () async {
      final manager = AccountDatabaseManager(tempDir);
      final guestDb = manager.openGuestDatabase();
      final userDb = manager.openUserDatabase(
        userId: 'user-7',
        deviceId: 'dev-1',
      );
      final journalStore = GuestMigrationJournalStore.inMemory();

      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-ok',
          bookId: 'sample-ur-002',
          volume: 1,
          page: 1,
        ),
      );

      var seq = 0;
      // migrationId = id-1, changeId = id-2 -> reject id-2!
      final transport = _CrashSimulatingSyncTransport(
        rejectChangeIds: {'id-2'},
      );
      final executor = GuestMigrationExecutor(
        journalStore: journalStore,
        transport: transport,
        nextUuid: () => 'id-${++seq}',
      );

      final partial = await executor.execute(
        guestDb: guestDb,
        targetUserDb: userDb,
        targetUserId: 'user-7',
      );
      expect(partial.guestDbFinalized, isFalse);
      expect(partial.state, GuestMigrationState.pushing);
      expect(partial.failedRows, 1);
      expect(guestDb.getSetting('migrated_to_user_id'), isNull);
      expect(userDb.listBookmarks(), isEmpty);

      // Strict guest-only gate: a row with non-null owner_user_id must throw.
      guestDb.addBookmark(
        const BookmarkRow(
          id: 'bm-tainted',
          ownerUserId: 'other-user',
          bookId: 'sample-ur-002',
          volume: 1,
          page: 2,
        ),
      );
      final freshJournal = GuestMigrationJournalStore.inMemory();
      final strictExecutor = GuestMigrationExecutor(
        journalStore: freshJournal,
        transport: _CrashSimulatingSyncTransport(),
        nextUuid: () => 'strict-${++seq}',
      );

      await expectLater(
        strictExecutor.execute(
          guestDb: guestDb,
          targetUserDb: userDb,
          targetUserId: 'user-7',
        ),
        throwsStateError,
      );

      freshJournal.close();
      journalStore.close();
      guestDb.close();
      userDb.close();
    },
  );
}
