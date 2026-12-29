import 'dart:convert';
import 'dart:io';

import 'package:maktabatul_kabeer/core/identity/db_identity.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_journal.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/sync/sync_client.dart';
import 'package:sqlite3/sqlite3.dart';

/// Account & sync operating mode (`Gate 1` / `F-115`).
///
/// In [authenticatedLocalOnly], a signed-in user works inside their own
/// isolated `user_data_<userId>.db` without touching or merging
/// `user_data_guest.db` until Gate 1 migration is explicitly executed.
enum AccountSyncMode {
  guest,
  authenticatedLocalOnly,
  authenticatedSynced,
}

/// Manages strictly isolated per-account SQLite database paths and opens
/// (`user_data_guest.db` vs `user_data_<userId>.db`) with fail-closed
/// `db_identity` verification.
class AccountDatabaseManager {
  AccountDatabaseManager(this.usersDirectory);

  final Directory usersDirectory;

  String get guestDbPath =>
      '${usersDirectory.path}${Platform.pathSeparator}user_data_guest.db';

  String get migrationJournalDbPath =>
      '${usersDirectory.path}${Platform.pathSeparator}guest_migration_journal.db';

  String userDbPath(String userId) {
    final sanitized = _sanitizeUserId(userId);
    return '${usersDirectory.path}${Platform.pathSeparator}user_data_$sanitized.db';
  }

  static String _sanitizeUserId(String userId) {
    final trimmed = userId.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('userId must not be empty');
    }
    final sanitized = trimmed.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      throw ArgumentError('userId contains no valid filename characters');
    }
    return sanitized;
  }

  LocalUserDatabase openGuestDatabase() {
    usersDirectory.createSync(recursive: true);
    return LocalUserDatabase.open(
      guestDbPath,
      context: const GuestSessionContext(),
    );
  }

  LocalUserDatabase openUserDatabase({
    required String userId,
    required String deviceId,
  }) {
    if (deviceId.trim().isEmpty) {
      throw ArgumentError('deviceId must not be empty');
    }
    usersDirectory.createSync(recursive: true);
    return LocalUserDatabase.open(
      userDbPath(userId),
      context: AuthenticatedSessionContext(
        userId: userId,
        deviceId: deviceId,
      ),
    );
  }

  /// Deletes only the isolated `user_data_<userId>.db` (and SQLite WAL/SHM
  /// sidecar files). Never touches `user_data_guest.db`, `catalog.db`, or `books/`.
  bool deleteUserDatabase(String userId) {
    final basePath = userDbPath(userId);
    var deletedAny = false;
    for (final suffix in const ['', '-wal', '-shm']) {
      final file = File('$basePath$suffix');
      if (file.existsSync()) {
        file.deleteSync();
        deletedAny = true;
      }
    }
    return deletedAny;
  }

  /// Opens the appropriate isolated database for [mode].
  ///
  /// - [AccountSyncMode.guest]: opens `user_data_guest.db`.
  /// - [AccountSyncMode.authenticatedLocalOnly] / [AccountSyncMode.authenticatedSynced]:
  ///   opens `user_data_<userId>.db` and never opens or mutates `user_data_guest.db`.
  LocalUserDatabase openForMode({
    required AccountSyncMode mode,
    String? userId,
    String? deviceId,
  }) {
    return switch (mode) {
      AccountSyncMode.guest => openGuestDatabase(),
      AccountSyncMode.authenticatedLocalOnly ||
      AccountSyncMode.authenticatedSynced =>
        openUserDatabase(
          userId: userId ?? '',
          deviceId: deviceId ?? '',
        ),
    };
  }
}

class PersistedMigrationRun {
  const PersistedMigrationRun({
    required this.migrationId,
    required this.targetUserId,
    required this.state,
    required this.createdAt,
    required this.updatedAt,
    this.finalizedAt,
  });

  final String migrationId;
  final String targetUserId;
  final GuestMigrationState state;
  final String createdAt;
  final String updatedAt;
  final String? finalizedAt;
}

class PersistedJournalRow {
  const PersistedJournalRow({
    required this.migrationId,
    required this.targetUserId,
    required this.sourceEntityType,
    required this.sourceEntityId,
    required this.targetEntityId,
    required this.changeId,
    required this.payloadJson,
    required this.status,
    required this.updatedAt,
    this.remappedParentWorkspaceId,
    this.remappedRefEntityId,
    this.remappedConflictOfId,
    this.serverRevision,
  });

  final String migrationId;
  final String targetUserId;
  final String sourceEntityType;
  final String sourceEntityId;
  final String targetEntityId;
  final String changeId;
  final String? remappedParentWorkspaceId;
  final String? remappedRefEntityId;
  final String? remappedConflictOfId;
  final String payloadJson;
  final MigrationRowStatus status;
  final int? serverRevision;
  final String updatedAt;

  JournalEntry toJournalEntry() {
    return JournalEntry(
      migrationId: migrationId,
      targetUserId: targetUserId,
      sourceEntityType: sourceEntityType,
      sourceEntityId: sourceEntityId,
      targetEntityId: targetEntityId,
      changeId: changeId,
      remappedParentWorkspaceId: remappedParentWorkspaceId,
      remappedRefEntityId: remappedRefEntityId,
      remappedConflictOfId: remappedConflictOfId,
      status: status,
      serverRevision: serverRevision,
    );
  }
}

/// Durable SQLite journal (`guest_migration_runs` & `guest_migration_journal`)
/// enabling crash-safe, idempotent resume across process restarts (`F-115`).
class GuestMigrationJournalStore {
  GuestMigrationJournalStore._(this._db) {
    _initSchema();
  }

  factory GuestMigrationJournalStore.open(String path) =>
      GuestMigrationJournalStore._(sqlite3.open(path));

  factory GuestMigrationJournalStore.inMemory() =>
      GuestMigrationJournalStore._(sqlite3.openInMemory());

  final Database _db;

  void _initSchema() {
    _db.execute('PRAGMA journal_mode = WAL;');
    _db.execute('PRAGMA foreign_keys = ON;');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS guest_migration_runs (
        migration_id   TEXT PRIMARY KEY,
        target_user_id TEXT NOT NULL,
        state          TEXT NOT NULL CHECK (state IN ('initiated','staged','pushing','verified','finalized')),
        created_at     TEXT NOT NULL,
        updated_at     TEXT NOT NULL,
        finalized_at   TEXT NULL
      );
      CREATE INDEX IF NOT EXISTS idx_gmr_user_state
        ON guest_migration_runs(target_user_id, state);

      CREATE TABLE IF NOT EXISTS guest_migration_journal (
        migration_id                 TEXT NOT NULL,
        target_user_id               TEXT NOT NULL,
        source_entity_type           TEXT NOT NULL,
        source_entity_id             TEXT NOT NULL,
        target_entity_id             TEXT NOT NULL,
        change_id                    TEXT NOT NULL UNIQUE,
        remapped_parent_workspace_id TEXT NULL,
        remapped_ref_entity_id       TEXT NULL,
        remapped_conflict_of_id      TEXT NULL,
        payload_json                 TEXT NOT NULL,
        status                       TEXT NOT NULL CHECK (status IN ('staged','pushed','acked','failed')),
        server_revision              INTEGER NULL,
        updated_at                   TEXT NOT NULL,
        PRIMARY KEY (migration_id, source_entity_type, source_entity_id),
        FOREIGN KEY (migration_id) REFERENCES guest_migration_runs(migration_id)
      );
      CREATE INDEX IF NOT EXISTS idx_gmj_migration_status
        ON guest_migration_journal(migration_id, status);
    ''');
  }

  PersistedMigrationRun? getActiveRun(String targetUserId) {
    final rows = _db.select(
      '''
      SELECT migration_id, target_user_id, state, created_at, updated_at, finalized_at
      FROM guest_migration_runs
      WHERE target_user_id = ? AND state != 'finalized'
      ORDER BY created_at DESC
      LIMIT 1
      ''',
      [targetUserId],
    );
    if (rows.isEmpty) return null;
    return _mapRun(rows.first);
  }

  PersistedMigrationRun? getRun(String migrationId) {
    final rows = _db.select(
      '''
      SELECT migration_id, target_user_id, state, created_at, updated_at, finalized_at
      FROM guest_migration_runs
      WHERE migration_id = ?
      ''',
      [migrationId],
    );
    if (rows.isEmpty) return null;
    return _mapRun(rows.first);
  }

  void createRun({
    required String migrationId,
    required String targetUserId,
    required GuestMigrationState state,
    required String nowIso,
  }) {
    _db.execute(
      '''
      INSERT INTO guest_migration_runs (
        migration_id, target_user_id, state, created_at, updated_at, finalized_at
      ) VALUES (?, ?, ?, ?, ?, NULL)
      ''',
      [migrationId, targetUserId, state.name, nowIso, nowIso],
    );
  }

  void updateRunState({
    required String migrationId,
    required GuestMigrationState state,
    required String nowIso,
    String? finalizedAt,
  }) {
    _db.execute(
      '''
      UPDATE guest_migration_runs
      SET state = ?, updated_at = ?, finalized_at = COALESCE(?, finalized_at)
      WHERE migration_id = ?
      ''',
      [state.name, nowIso, finalizedAt, migrationId],
    );
  }

  void insertJournalRows(List<PersistedJournalRow> rows) {
    if (rows.isEmpty) return;
    _db.execute('BEGIN IMMEDIATE;');
    try {
      for (final row in rows) {
        _db.execute(
          '''
          INSERT INTO guest_migration_journal (
            migration_id, target_user_id, source_entity_type, source_entity_id,
            target_entity_id, change_id, remapped_parent_workspace_id,
            remapped_ref_entity_id, remapped_conflict_of_id, payload_json,
            status, server_revision, updated_at
          ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            row.migrationId,
            row.targetUserId,
            row.sourceEntityType,
            row.sourceEntityId,
            row.targetEntityId,
            row.changeId,
            row.remappedParentWorkspaceId,
            row.remappedRefEntityId,
            row.remappedConflictOfId,
            row.payloadJson,
            row.status.name,
            row.serverRevision,
            row.updatedAt,
          ],
        );
      }
      _db.execute('COMMIT;');
    } on Object {
      _db.execute('ROLLBACK;');
      rethrow;
    }
  }

  List<PersistedJournalRow> listJournalRows(String migrationId) {
    final rows = _db.select(
      '''
      SELECT migration_id, target_user_id, source_entity_type, source_entity_id,
             target_entity_id, change_id, remapped_parent_workspace_id,
             remapped_ref_entity_id, remapped_conflict_of_id, payload_json,
             status, server_revision, updated_at
      FROM guest_migration_journal
      WHERE migration_id = ?
      ORDER BY rowid ASC
      ''',
      [migrationId],
    );
    return rows.map(_mapJournalRow).toList(growable: false);
  }

  void markRowsPushed({
    required String migrationId,
    required Iterable<String> changeIds,
    required String nowIso,
  }) {
    _db.execute('BEGIN IMMEDIATE;');
    try {
      for (final cid in changeIds) {
        _db.execute(
          '''
          UPDATE guest_migration_journal
          SET status = 'pushed', updated_at = ?
          WHERE migration_id = ? AND change_id = ? AND status != 'acked'
          ''',
          [nowIso, migrationId, cid],
        );
      }
      _db.execute('COMMIT;');
    } on Object {
      _db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void markRowAcked({
    required String migrationId,
    required String changeId,
    required int serverRevision,
    required String nowIso,
  }) {
    _db.execute(
      '''
      UPDATE guest_migration_journal
      SET status = 'acked', server_revision = ?, updated_at = ?
      WHERE migration_id = ? AND change_id = ?
      ''',
      [serverRevision, nowIso, migrationId, changeId],
    );
  }

  void markRowFailed({
    required String migrationId,
    required String changeId,
    required String nowIso,
  }) {
    _db.execute(
      '''
      UPDATE guest_migration_journal
      SET status = 'failed', updated_at = ?
      WHERE migration_id = ? AND change_id = ? AND status != 'acked'
      ''',
      [nowIso, migrationId, changeId],
    );
  }

  PersistedMigrationRun _mapRun(Row r) {
    return PersistedMigrationRun(
      migrationId: r['migration_id'] as String,
      targetUserId: r['target_user_id'] as String,
      state: GuestMigrationState.values.byName(r['state'] as String),
      createdAt: r['created_at'] as String,
      updatedAt: r['updated_at'] as String,
      finalizedAt: r['finalized_at'] as String?,
    );
  }

  PersistedJournalRow _mapJournalRow(Row r) {
    return PersistedJournalRow(
      migrationId: r['migration_id'] as String,
      targetUserId: r['target_user_id'] as String,
      sourceEntityType: r['source_entity_type'] as String,
      sourceEntityId: r['source_entity_id'] as String,
      targetEntityId: r['target_entity_id'] as String,
      changeId: r['change_id'] as String,
      remappedParentWorkspaceId: r['remapped_parent_workspace_id'] as String?,
      remappedRefEntityId: r['remapped_ref_entity_id'] as String?,
      remappedConflictOfId: r['remapped_conflict_of_id'] as String?,
      payloadJson: r['payload_json'] as String,
      status: MigrationRowStatus.values.byName(r['status'] as String),
      serverRevision: r['server_revision'] as int?,
      updatedAt: r['updated_at'] as String,
    );
  }

  void close() => _db.dispose();
}

class GuestMigrationResult {
  const GuestMigrationResult({
    required this.migrationId,
    required this.state,
    required this.totalRows,
    required this.ackedRows,
    required this.failedRows,
    required this.resumedFromExistingRun,
    required this.guestDbFinalized,
  });

  final String migrationId;
  final GuestMigrationState state;
  final int totalRows;
  final int ackedRows;
  final int failedRows;
  final bool resumedFromExistingRun;
  final bool guestDbFinalized;
}

/// Crash-safe, resumable Guest-to-Single-Account migration executor (`Gate 1` / `F-115`).
///
/// Guarantees:
/// 1. Strict `db_identity` isolation (`guest` source -> `user` target).
/// 2. Strict guest-only gate (`owner_user_id == null` on every source row).
/// 3. Topological UUID collision remap against existing target DB IDs.
/// 4. Durable `guest_migration_journal` with stable `change_id`s across crashes/restarts.
/// 5. Zero guest data loss: refuses finalization until 100% of rows are server-acknowledged.
class GuestMigrationExecutor {
  GuestMigrationExecutor({
    required this.journalStore,
    required this.transport,
    required this.nextUuid,
    this.batchSize = 50,
    String Function()? nowIsoProvider,
  })  : _planner = GuestMigrationPlanner(nextUuid: nextUuid),
        _nowIso = nowIsoProvider ?? (() => DateTime.now().toUtc().toIso8601String());

  final GuestMigrationJournalStore journalStore;
  final SyncTransport transport;
  final String Function() nextUuid;
  final int batchSize;
  final GuestMigrationPlanner _planner;
  final String Function() _nowIso;

  Future<GuestMigrationResult> execute({
    required LocalUserDatabase guestDb,
    required LocalUserDatabase targetUserDb,
    required String targetUserId,
  }) async {
    guestDb.identity.assertMatches(const GuestSessionContext());
    targetUserDb.identity.assertMatches(
      AuthenticatedSessionContext(userId: targetUserId, deviceId: 'migration'),
    );

    final activeRun = journalStore.getActiveRun(targetUserId);
    final bool resumed = activeRun != null;
    final String migrationId;

    if (activeRun != null) {
      migrationId = activeRun.migrationId;
    } else {
      migrationId = nextUuid();
      final now = _nowIso();
      journalStore.createRun(
        migrationId: migrationId,
        targetUserId: targetUserId,
        state: GuestMigrationState.initiated,
        nowIso: now,
      );
      _stageGuestRecords(
        migrationId: migrationId,
        targetUserId: targetUserId,
        guestDb: guestDb,
        targetUserDb: targetUserDb,
        nowIso: now,
      );
      journalStore.updateRunState(
        migrationId: migrationId,
        state: GuestMigrationState.staged,
        nowIso: _nowIso(),
      );
    }

    journalStore.updateRunState(
      migrationId: migrationId,
      state: GuestMigrationState.pushing,
      nowIso: _nowIso(),
    );

    final allRowsBeforePush = journalStore.listJournalRows(migrationId);
    final pendingRows = allRowsBeforePush
        .where((r) => r.status != MigrationRowStatus.acked)
        .toList(growable: false);

    final effectiveBatchSize = batchSize < 1 ? 1 : batchSize;
    for (var i = 0; i < pendingRows.length; i += effectiveBatchSize) {
      final chunk = pendingRows.sublist(
        i,
        (i + effectiveBatchSize).clamp(0, pendingRows.length),
      );
      journalStore.markRowsPushed(
        migrationId: migrationId,
        changeIds: chunk.map((r) => r.changeId),
        nowIso: _nowIso(),
      );

      final outboxBatch = chunk
          .map(
            (r) => SyncOutboxItem(
              changeId: r.changeId,
              entityType: r.sourceEntityType,
              entityId: r.targetEntityId,
              operation: 'upsert',
              baseRevision: 0,
              payloadJson: r.payloadJson,
            ),
          )
          .toList(growable: false);

      final response = await transport.push(outboxBatch);
      final ackedSet = response.acceptedChangeIds.toSet();
      final ackTime = _nowIso();

      for (final row in chunk) {
        if (ackedSet.contains(row.changeId)) {
          journalStore.markRowAcked(
            migrationId: migrationId,
            changeId: row.changeId,
            serverRevision: response.currentRevision,
            nowIso: ackTime,
          );
        } else {
          journalStore.markRowFailed(
            migrationId: migrationId,
            changeId: row.changeId,
            nowIso: ackTime,
          );
        }
      }
    }

    final finalRows = journalStore.listJournalRows(migrationId);
    final entries = finalRows.map((r) => r.toJournalEntry()).toList(growable: false);
    final ackedCount =
        finalRows.where((r) => r.status == MigrationRowStatus.acked).length;
    final failedCount =
        finalRows.where((r) => r.status == MigrationRowStatus.failed).length;

    if (!_planner.canFinalizeCleanup(entries)) {
      return GuestMigrationResult(
        migrationId: migrationId,
        state: GuestMigrationState.pushing,
        totalRows: finalRows.length,
        ackedRows: ackedCount,
        failedRows: failedCount,
        resumedFromExistingRun: resumed,
        guestDbFinalized: false,
      );
    }

    journalStore.updateRunState(
      migrationId: migrationId,
      state: GuestMigrationState.verified,
      nowIso: _nowIso(),
    );

    _materializeIntoTargetDb(
      targetUserDb: targetUserDb,
      targetUserId: targetUserId,
      rows: finalRows,
    );

    final finalizedAt = _nowIso();
    guestDb.setSetting('migrated_to_user_id', targetUserId);
    guestDb.setSetting('migrated_at', finalizedAt);
    guestDb.setSetting('migration_id', migrationId);

    journalStore.updateRunState(
      migrationId: migrationId,
      state: GuestMigrationState.finalized,
      nowIso: finalizedAt,
      finalizedAt: finalizedAt,
    );

    return GuestMigrationResult(
      migrationId: migrationId,
      state: GuestMigrationState.finalized,
      totalRows: finalRows.length,
      ackedRows: ackedCount,
      failedRows: failedCount,
      resumedFromExistingRun: resumed,
      guestDbFinalized: true,
    );
  }

  void _stageGuestRecords({
    required String migrationId,
    required String targetUserId,
    required LocalUserDatabase guestDb,
    required LocalUserDatabase targetUserDb,
    required String nowIso,
  }) {
    final bookmarks = guestDb.listBookmarks();
    final notes = guestDb.listNotes();
    final highlights = guestDb.listHighlights();
    final sessions = guestDb.listReadingSessions();

    final guestRecords = <GuestEntityRecord>[];
    final payloadBuilders = <String, Map<String, Object?>>{};

    for (final b in bookmarks) {
      guestRecords.add(
        GuestEntityRecord(
          entityType: 'bookmarks',
          id: b.id,
          ownerUserId: b.ownerUserId,
        ),
      );
      payloadBuilders['bookmarks:${b.id}'] = {
        'book_id': b.bookId,
        'edition_id': b.editionId,
        'passage_id': b.passageId,
        'pdf_page_no': b.pdfPageNo,
        'volume': b.volume,
        'page': b.page,
        'label': b.label,
      };
    }

    for (final n in notes) {
      guestRecords.add(
        GuestEntityRecord(
          entityType: 'notes',
          id: n.id,
          ownerUserId: n.ownerUserId,
          conflictOfId: n.conflictOfId,
        ),
      );
      payloadBuilders['notes:${n.id}'] = {
        'book_id': n.bookId,
        'edition_id': n.editionId,
        'passage_id': n.passageId,
        'pdf_page_no': n.pdfPageNo,
        'body_markdown': n.bodyMarkdown,
        'updated_at': n.updatedAt,
      };
    }

    for (final h in highlights) {
      guestRecords.add(
        GuestEntityRecord(
          entityType: 'highlights',
          id: h.id,
          ownerUserId: h.ownerUserId,
        ),
      );
      payloadBuilders['highlights:${h.id}'] = {
        'book_id': h.bookId,
        'edition_id': h.editionId,
        'anchor_type': h.anchorType,
        'passage_id': h.passageId,
        'char_start': h.charStart,
        'char_end': h.charEnd,
        'pdf_page_no': h.pdfPageNo,
        'pdf_rects_norm_json': h.pdfRectsNormJson,
        'color': h.color,
        'updated_at': h.updatedAt,
      };
    }

    for (final s in sessions) {
      guestRecords.add(
        GuestEntityRecord(
          entityType: 'reading_sessions',
          id: s.id,
          ownerUserId: s.ownerUserId,
        ),
      );
      payloadBuilders['reading_sessions:${s.id}'] = {
        'name': s.name,
        'tabs_json': s.tabsJson,
        'active_tab_idx': s.activeTabIndex,
        'is_autosave': s.isAutosave,
        'updated_at': s.updatedAt,
      };
    }

    final existingTargetIds = <String>{
      for (final b in targetUserDb.listBookmarks(includeDeleted: true)) b.id,
      for (final n in targetUserDb.listNotes(includeDeleted: true)) n.id,
      for (final h in targetUserDb.listHighlights(includeDeleted: true)) h.id,
      for (final s in targetUserDb.listReadingSessions(includeDeleted: true)) s.id,
    };

    final stagedEntries = _planner.stageMigration(
      migrationId: migrationId,
      targetUserId: targetUserId,
      guestRecords: guestRecords,
      existingTargetIds: existingTargetIds,
    );

    final persistedRows = stagedEntries.map((entry) {
      final base = Map<String, Object?>.from(
        payloadBuilders['${entry.sourceEntityType}:${entry.sourceEntityId}'] ??
            const <String, Object?>{},
      );
      base['id'] = entry.targetEntityId;
      base['owner_user_id'] = targetUserId;
      if (entry.remappedConflictOfId != null) {
        base['conflict_of_id'] = entry.remappedConflictOfId;
      }
      return PersistedJournalRow(
        migrationId: entry.migrationId,
        targetUserId: entry.targetUserId,
        sourceEntityType: entry.sourceEntityType,
        sourceEntityId: entry.sourceEntityId,
        targetEntityId: entry.targetEntityId,
        changeId: entry.changeId,
        remappedParentWorkspaceId: entry.remappedParentWorkspaceId,
        remappedRefEntityId: entry.remappedRefEntityId,
        remappedConflictOfId: entry.remappedConflictOfId,
        payloadJson: jsonEncode(base),
        status: MigrationRowStatus.staged,
        updatedAt: nowIso,
      );
    }).toList(growable: false);

    journalStore.insertJournalRows(persistedRows);
  }

  void _materializeIntoTargetDb({
    required LocalUserDatabase targetUserDb,
    required String targetUserId,
    required List<PersistedJournalRow> rows,
  }) {
    for (final row in rows) {
      final payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
      final rev = row.serverRevision ?? 0;

      switch (row.sourceEntityType) {
        case 'bookmarks':
          targetUserDb.addBookmark(
            BookmarkRow(
              id: row.targetEntityId,
              ownerUserId: targetUserId,
              bookId: payload['book_id'] as String,
              editionId: payload['edition_id'] as String? ?? 'ed-1',
              passageId: payload['passage_id'] as String?,
              pdfPageNo: payload['pdf_page_no'] as int?,
              volume: payload['volume'] as int? ?? 1,
              page: payload['page'] as int? ?? 1,
              label: payload['label'] as String?,
              revision: rev,
              syncState: 'synced',
            ),
          );
        case 'notes':
          targetUserDb.upsertNote(
            NoteRow(
              id: row.targetEntityId,
              ownerUserId: targetUserId,
              bookId: payload['book_id'] as String,
              editionId: payload['edition_id'] as String,
              passageId: payload['passage_id'] as String?,
              pdfPageNo: payload['pdf_page_no'] as int?,
              bodyMarkdown: payload['body_markdown'] as String,
              conflictOfId: row.remappedConflictOfId,
              revision: rev,
              updatedAt: payload['updated_at'] as String,
              syncState: 'synced',
            ),
          );
        case 'highlights':
          targetUserDb.upsertHighlight(
            HighlightRow(
              id: row.targetEntityId,
              ownerUserId: targetUserId,
              bookId: payload['book_id'] as String,
              editionId: payload['edition_id'] as String,
              anchorType: payload['anchor_type'] as String,
              passageId: payload['passage_id'] as String?,
              charStart: payload['char_start'] as int?,
              charEnd: payload['char_end'] as int?,
              pdfPageNo: payload['pdf_page_no'] as int?,
              pdfRectsNormJson: payload['pdf_rects_norm_json'] as String?,
              color: payload['color'] as String,
              revision: rev,
              updatedAt: payload['updated_at'] as String,
              syncState: 'synced',
            ),
          );
        case 'reading_sessions':
          targetUserDb.upsertReadingSession(
            ReadingSessionRow(
              id: row.targetEntityId,
              ownerUserId: targetUserId,
              name: payload['name'] as String,
              tabsJson: payload['tabs_json'] as String,
              activeTabIndex: payload['active_tab_idx'] as int,
              isAutosave: payload['is_autosave'] as bool,
              revision: rev,
              updatedAt: payload['updated_at'] as String,
              syncState: 'synced',
            ),
          );
      }
    }
  }
}
