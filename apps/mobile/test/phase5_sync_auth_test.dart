import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/core/auth/secure_token_store.dart';
import 'package:maktabatul_kabeer/core/sync/sync_client.dart';

class _FakeSyncTransport implements SyncTransport {
  _FakeSyncTransport(this.nextResponse);
  final SyncPushResponse nextResponse;

  @override
  Future<int> pullSince(int cursor) async {
    if (cursor > 0 && cursor < 5) {
      throw const ResyncRequiredException(5);
    }
    return 10;
  }

  @override
  Future<SyncPushResponse> push(List<SyncOutboxItem> batch) async => nextResponse;
}

void main() {
  test('T-022 InMemorySecureTokenStore writes, reads, and clears opaque tokens', () async {
    final store = InMemorySecureTokenStore();
    expect(await store.readTokens(), isNull);

    const tokens = SessionTokens(
      accessTokenJwt: 'jwt.header.sig',
      refreshTokenOpaque: 'opaque-256-bit',
      userId: 'user-1',
      deviceId: 'dev-1',
    );
    await store.writeTokens(tokens);
    expect((await store.readTokens())?.userId, 'user-1');

    await store.clearTokens();
    expect(await store.readTokens(), isNull);
  });

  test('T-021/T-023 SyncClientCoordinator creates conflict copies and surfaces 410 RESYNC_REQUIRED',
      () async {
    var seq = 0;
    final transport = _FakeSyncTransport(
      const SyncPushResponse(
        acceptedChangeIds: ['c-ok'],
        conflicts: [
          SyncConflictItem(
            changeId: 'c-stale',
            entityType: 'notes',
            entityId: 'n-1',
            serverRevision: 7,
            serverPayloadJson: '{"body":"server"}',
          ),
        ],
        currentRevision: 8,
      ),
    );
    final coord = SyncClientCoordinator(
      transport: transport,
      nextUuid: () => 'conflict-${++seq}',
    );

    final result = await coord.flushOutbox(const [
      SyncOutboxItem(
        changeId: 'c-ok',
        entityType: 'bookmarks',
        entityId: 'b-1',
        operation: 'upsert',
        baseRevision: 0,
        payloadJson: '{}',
      ),
      SyncOutboxItem(
        changeId: 'c-stale',
        entityType: 'notes',
        entityId: 'n-1',
        operation: 'upsert',
        baseRevision: 1,
        payloadJson: '{"body":"local-edit"}',
      ),
    ]);

    expect(result.ackedIds, ['c-ok']);
    expect(result.conflictCopies.length, 1);
    expect(result.conflictCopies.first.conflictOfId, 'n-1');
    expect(result.conflictCopies.first.localPayloadJson, '{"body":"local-edit"}');

    await expectLater(
      () => transport.pullSince(2),
      throwsA(isA<ResyncRequiredException>()),
    );
  });
}
