/// Durable guest-to-account migration state machine & topological UUID remap (`T-010`, `P0-3`, `P0-4`).
enum GuestMigrationState {
  initiated,
  staged,
  pushing,
  verified,
  finalized,
}

enum MigrationRowStatus {
  staged,
  pushed,
  acked,
  failed,
}

class GuestEntityRecord {
  const GuestEntityRecord({
    required this.entityType,
    required this.id,
    this.ownerUserId,
    this.parentWorkspaceId,
    this.refEntityId,
    this.refItemType,
    this.conflictOfId,
  });

  final String entityType; // research_workspaces | notes | bookmarks | highlights | search_scopes | reading_sessions | workspace_items
  final String id;
  final String? ownerUserId;
  final String? parentWorkspaceId;
  final String? refEntityId;
  final String? refItemType;
  final String? conflictOfId;
}

class JournalEntry {
  JournalEntry({
    required this.migrationId,
    required this.targetUserId,
    required this.sourceEntityType,
    required this.sourceEntityId,
    required this.targetEntityId,
    required this.changeId,
    this.remappedParentWorkspaceId,
    this.remappedRefEntityId,
    this.remappedConflictOfId,
    this.status = MigrationRowStatus.staged,
    this.serverRevision,
  });

  final String migrationId;
  final String targetUserId;
  final String sourceEntityType;
  final String sourceEntityId;
  final String targetEntityId;
  final String changeId; // Stable UUIDv7 reused across retries
  final String? remappedParentWorkspaceId;
  final String? remappedRefEntityId;
  final String? remappedConflictOfId;
  MigrationRowStatus status;
  int? serverRevision;
}

class GuestMigrationPlanner {
  GuestMigrationPlanner({required this.nextUuid});

  final String Function() nextUuid;

  /// Topological staging (`P0-3`, `P0-4`):
  /// 1. Rejects any record where `ownerUserId != null` (strict guest-only gate).
  /// 2. Remaps colliding parent UUIDs first (`research_workspaces`, `notes`, `bookmarks`, `highlights`, `search_scopes`, `reading_sessions`).
  /// 3. Rewrites child FKs (`workspace_items.workspace_id`, `ref_entity_id`, `conflict_of_id`).
  List<JournalEntry> stageMigration({
    required String migrationId,
    required String targetUserId,
    required List<GuestEntityRecord> guestRecords,
    required Set<String> existingTargetIds,
  }) {
    for (final rec in guestRecords) {
      if (rec.ownerUserId != null) {
        throw StateError(
          'Strict guest gate violation: ${rec.entityType}:${rec.id} has non-null ownerUserId=${rec.ownerUserId}',
        );
      }
    }

    final idMap = <String, String>{}; // "$entityType:$oldId" -> newId

    String allocateTargetId(String entityType, String sourceId) {
      final key = '$entityType:$sourceId';
      return idMap.putIfAbsent(
        key,
        () => existingTargetIds.contains(sourceId) ? nextUuid() : sourceId,
      );
    }

    // Pass 1: Parent & standalone entities
    final parents = guestRecords.where((r) => r.entityType != 'workspace_items').toList();
    for (final p in parents) {
      allocateTargetId(p.entityType, p.id);
    }

    final entries = <JournalEntry>[];

    for (final p in parents) {
      final targetId = idMap['${p.entityType}:${p.id}']!;
      final remappedConflict = p.conflictOfId == null
          ? null
          : (idMap['${p.entityType}:${p.conflictOfId}'] ?? p.conflictOfId);

      entries.add(JournalEntry(
        migrationId: migrationId,
        targetUserId: targetUserId,
        sourceEntityType: p.entityType,
        sourceEntityId: p.id,
        targetEntityId: targetId,
        changeId: nextUuid(),
        remappedConflictOfId: remappedConflict,
      ));
    }

    // Pass 2: Child workspace_items with rewritten FKs
    final children = guestRecords.where((r) => r.entityType == 'workspace_items');
    for (final c in children) {
      final targetId = allocateTargetId(c.entityType, c.id);
      final remappedWs = c.parentWorkspaceId == null
          ? null
          : (idMap['research_workspaces:${c.parentWorkspaceId}'] ?? c.parentWorkspaceId);
      final remappedRef = (c.refEntityId != null && c.refItemType != null)
          ? (idMap['${c.refItemType}:${c.refEntityId}'] ?? c.refEntityId)
          : c.refEntityId;

      entries.add(JournalEntry(
        migrationId: migrationId,
        targetUserId: targetUserId,
        sourceEntityType: c.entityType,
        sourceEntityId: c.id,
        targetEntityId: targetId,
        changeId: nextUuid(),
        remappedParentWorkspaceId: remappedWs,
        remappedRefEntityId: remappedRef,
      ));
    }

    return entries;
  }

  /// Only returns true when 100% of journal rows are acknowledged (`P0-3`).
  bool canFinalizeCleanup(List<JournalEntry> entries) {
    return entries.every(
      (e) => e.status == MigrationRowStatus.acked && e.serverRevision != null,
    );
  }
}
