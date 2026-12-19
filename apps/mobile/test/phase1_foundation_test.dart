import 'package:flutter_test/flutter_test.dart';
import 'package:maktabatul_kabeer/config/app_config.dart';
import 'package:maktabatul_kabeer/core/identity/db_identity.dart';

void main() {
  test('T-002 AppConfig locks packageId and default dev endpoints', () {
    expect(AppConfig.packageId, 'com.maktabatulkabeer.app');
    final cfg = AppConfig.fromEnvironment();
    expect(cfg.deepLinkHost, 'maktabatulkabeer.example.org');
  });

  test('T-005 DbIdentity enforces strict guest/user isolation', () {
    const guestDb = DbIdentity(dbKind: 'guest', ownerUserId: null, schemaVersion: 1);
    const userADb = DbIdentity(dbKind: 'user', ownerUserId: 'user-a', schemaVersion: 1);

    expect(() => guestDb.assertMatches(const GuestSessionContext()), returnsNormally);
    expect(
      () => userADb.assertMatches(const GuestSessionContext()),
      throwsStateError,
    );
    expect(
      () => userADb.assertMatches(
        const AuthenticatedSessionContext(userId: 'user-b', deviceId: 'dev-1'),
      ),
      throwsStateError,
    );
    expect(
      () => userADb.assertMatches(
        const AuthenticatedSessionContext(userId: 'user-a', deviceId: 'dev-1'),
      ),
      returnsNormally,
    );
  });
}
