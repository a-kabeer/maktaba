/// Opaque session token pair stored strictly in OS Keystore / Keychain (`T-022`).
/// Android: EncryptedSharedPreferences / Android Keystore (AES-GCM).
/// iOS: Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
class SessionTokens {
  const SessionTokens({
    required this.accessTokenJwt,
    required this.refreshTokenOpaque,
    required this.userId,
    required this.deviceId,
  });

  final String accessTokenJwt;
  final String refreshTokenOpaque;
  final String userId;
  final String deviceId;
}

abstract interface class SecureTokenStore {
  Future<void> writeTokens(SessionTokens tokens);
  Future<SessionTokens?> readTokens();
  Future<void> clearTokens();
}

/// Test-only / ephemeral in-memory implementation for unit & widget tests.
class InMemorySecureTokenStore implements SecureTokenStore {
  SessionTokens? _tokens;

  @override
  Future<void> writeTokens(SessionTokens tokens) async {
    _tokens = tokens;
  }

  @override
  Future<SessionTokens?> readTokens() async => _tokens;

  @override
  Future<void> clearTokens() async {
    _tokens = null;
  }
}
