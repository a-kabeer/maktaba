/// Client-side transactional sync contracts bridging `user_data_*.db` outbox
/// to Go API `POST /sync/push` & `GET /sync/pull` (`T-021`).
class SyncOutboxItem {
  const SyncOutboxItem({
    required this.changeId,
    required this.entityType,
    required this.entityId,
    required this.operation, // 'upsert' | 'delete'
    required this.baseRevision,
    required this.payloadJson,
  });

  final String changeId;
  final String entityType;
  final String entityId;
  final String operation;
  final int baseRevision;
  final String payloadJson;
}

class SyncConflictItem {
  const SyncConflictItem({
    required this.changeId,
    required this.entityType,
    required this.entityId,
    required this.serverRevision,
    required this.serverPayloadJson,
  });

  final String changeId;
  final String entityType;
  final String entityId;
  final int serverRevision;
  final String serverPayloadJson;
}

class ConflictCopyRecord {
  const ConflictCopyRecord({
    required this.newId,
    required this.conflictOfId,
    required this.entityType,
    required this.localPayloadJson,
  });

  final String newId;
  final String conflictOfId;
  final String entityType;
  final String localPayloadJson;
}

class SyncPushResponse {
  const SyncPushResponse({
    required this.acceptedChangeIds,
    required this.conflicts,
    required this.currentRevision,
  });

  final List<String> acceptedChangeIds;
  final List<SyncConflictItem> conflicts;
  final int currentRevision;
}

class ResyncRequiredException implements Exception {
  const ResyncRequiredException(this.minAvailableRevision);
  final int minAvailableRevision;

  @override
  String toString() =>
      '410 RESYNC_REQUIRED (minAvailableRevision=$minAvailableRevision)';
}

abstract interface class SyncTransport {
  Future<SyncPushResponse> push(List<SyncOutboxItem> batch);
  Future<int> pullSince(int cursor);
}

/// Coordinates outbox push, non-destructive conflict copy creation,
/// and `410 RESYNC_REQUIRED` detection.
class SyncClientCoordinator {
  SyncClientCoordinator({
    required this.transport,
    required this.nextUuid,
  });

  final SyncTransport transport;
  final String Function() nextUuid;

  /// Pushes pending outbox items and materializes non-destructive conflict copies
  /// for any conflicting `notes` / `research_workspaces` without overwriting server text.
  Future<({List<String> ackedIds, List<ConflictCopyRecord> conflictCopies, int newRevision})>
      flushOutbox(List<SyncOutboxItem> pending) async {
    final resp = await transport.push(pending);
    final byChangeId = {for (final item in pending) item.changeId: item};

    final copies = <ConflictCopyRecord>[];
    for (final c in resp.conflicts) {
      final local = byChangeId[c.changeId];
      if (local != null) {
        copies.add(
          ConflictCopyRecord(
            newId: nextUuid(),
            conflictOfId: c.entityId,
            entityType: c.entityType,
            localPayloadJson: local.payloadJson,
          ),
        );
      }
    }

    return (
      ackedIds: resp.acceptedChangeIds,
      conflictCopies: copies,
      newRevision: resp.currentRevision,
    );
  }
}
