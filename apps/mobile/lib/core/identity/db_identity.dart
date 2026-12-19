/// Strict account isolation context bound to every `user_data_*.db` open (P0-5).
sealed class SessionContext {
  const SessionContext();
}

final class GuestSessionContext extends SessionContext {
  const GuestSessionContext();
}

final class AuthenticatedSessionContext extends SessionContext {
  const AuthenticatedSessionContext({
    required this.userId,
    required this.deviceId,
  });

  final String userId;
  final String deviceId;
}

class DbIdentity {
  const DbIdentity({
    required this.dbKind,
    required this.ownerUserId,
    required this.schemaVersion,
  });

  final String dbKind;
  final String? ownerUserId;
  final int schemaVersion;

  void assertMatches(SessionContext ctx) {
    final valid = switch (ctx) {
      GuestSessionContext() => dbKind == 'guest' && ownerUserId == null,
      AuthenticatedSessionContext(:final userId) =>
        dbKind == 'user' && ownerUserId == userId,
    };
    if (!valid) {
      throw StateError(
        'db_identity mismatch: dbKind=$dbKind owner=$ownerUserId ctx=$ctx',
      );
    }
  }
}
