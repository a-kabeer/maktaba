import 'dart:convert';
import 'dart:io';

import 'package:maktabatul_kabeer/core/auth/secure_token_store.dart';
import 'package:maktabatul_kabeer/core/sync/sync_client.dart';

/// Raw HTTP JSON response returned by [HttpJsonTransport].
class HttpJsonResponse {
  const HttpJsonResponse({
    required this.statusCode,
    required this.body,
  });

  final int statusCode;
  final String body;
}

/// Injectable HTTP transport so unit and widget tests can exercise all
/// `TB-1` status codes (`200`, `202`, `204`, `401`, `403`, `410`, `429`) without sockets.
abstract interface class HttpJsonTransport {
  Future<HttpJsonResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  });
}

/// Production `dart:io` [HttpClient] implementation of [HttpJsonTransport].
class DartIoHttpJsonTransport implements HttpJsonTransport {
  DartIoHttpJsonTransport({HttpClient? client})
    : _client = client ?? HttpClient();

  final HttpClient _client;

  @override
  Future<HttpJsonResponse> send({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? body,
  }) async {
    final request = await _client.openUrl(method, uri);
    headers.forEach(request.headers.set);
    if (body != null && body.isNotEmpty) {
      final bytes = utf8.encode(body);
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close();
    final responseBody = await utf8.decodeStream(response);
    return HttpJsonResponse(
      statusCode: response.statusCode,
      body: responseBody,
    );
  }
}

/// Thrown when the server returns `401 DEVICE_REVOKED`.
class DeviceRevokedException implements Exception {
  const DeviceRevokedException([this.message = 'Device has been revoked']);

  final String message;

  @override
  String toString() => 'DeviceRevokedException: $message';
}

/// Thrown when the server returns `401 ACCOUNT_DELETED`.
class AccountDeletedException implements Exception {
  const AccountDeletedException([this.message = 'Account has been deleted']);

  final String message;

  @override
  String toString() => 'AccountDeletedException: $message';
}

/// Thrown when `DELETE /api/v1/account` returns `403 REAUTH_REQUIRED` because
/// the active access token is older than the 5-minute re-authentication window.
class ReauthRequiredException implements Exception {
  const ReauthRequiredException([
    this.message = 'Recent re-authentication required',
  ]);

  final String message;

  @override
  String toString() => 'ReauthRequiredException: $message';
}

/// Thrown when the server returns `401 UNAUTHORIZED` or `401 TOKEN_EXPIRED`.
class AuthUnauthorizedException implements Exception {
  const AuthUnauthorizedException({
    required this.code,
    required this.message,
  });

  final String code;
  final String message;

  @override
  String toString() => 'AuthUnauthorizedException($code): $message';
}

/// Thrown when OTP resend or API rate limiting returns `429 RATE_LIMITED`.
class RateLimitedException implements Exception {
  const RateLimitedException([this.message = 'Too many requests']);

  final String message;

  @override
  String toString() => 'RateLimitedException: $message';
}

/// Thrown for non-2xx API responses not covered by a specialized exception.
class ApiRequestException implements Exception {
  const ApiRequestException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'ApiRequestException($statusCode, $code): $message';
}

class AuthSessionResponse {
  const AuthSessionResponse({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresInSeconds,
    required this.userId,
    required this.deviceId,
  });

  final String accessToken;
  final String refreshToken;
  final int expiresInSeconds;
  final String userId;
  final String deviceId;
}

class SyncPullChange {
  const SyncPullChange({
    required this.revision,
    required this.changeId,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.deviceId,
    required this.serverReceivedAt,
    required this.payload,
  });

  final int revision;
  final String changeId;
  final String entityType;
  final String entityId;
  final String operation;
  final String deviceId;
  final String serverReceivedAt;
  final Map<String, dynamic> payload;
}

class SyncPullPage {
  const SyncPullPage({
    required this.currentRevision,
    required this.minAvailableRevision,
    required this.hasMore,
    required this.changes,
  });

  final int currentRevision;
  final int minAvailableRevision;
  final bool hasMore;
  final List<SyncPullChange> changes;
}

class SnapshotInitResult {
  const SnapshotInitResult({
    required this.snapshotRevision,
    required this.entityTypes,
  });

  final int snapshotRevision;
  final List<String> entityTypes;
}

class SnapshotPageItem {
  const SnapshotPageItem({
    required this.entityId,
    required this.revision,
    required this.payload,
  });

  final String entityId;
  final int revision;
  final Map<String, dynamic> payload;
}

class SnapshotPageResult {
  const SnapshotPageResult({
    required this.snapshotRevision,
    required this.entityType,
    required this.nextAfterId,
    required this.hasMore,
    required this.items,
  });

  final int snapshotRevision;
  final String entityType;
  final String? nextAfterId;
  final bool hasMore;
  final List<SnapshotPageItem> items;
}

class DeviceSummary {
  const DeviceSummary({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.lastSeenAt,
    required this.isCurrent,
    this.revokedAt,
  });

  final String deviceId;
  final String deviceName;
  final String platform;
  final String lastSeenAt;
  final String? revokedAt;
  final bool isCurrent;

  bool get isRevoked => revokedAt != null && revokedAt!.isNotEmpty;
}

/// Export job status returned by `POST /api/v1/account/export` and
/// `GET /api/v1/account/export/{exportId}`.
class AccountExportRecord {
  const AccountExportRecord({
    required this.exportId,
    required this.status,
    this.downloadUrl,
    this.expiresAt,
  });

  final String exportId;
  final String status;
  final String? downloadUrl;
  final String? expiresAt;
}

/// Normalizes local SQLite table names (plural) to canonical OpenAPI 3.1
/// `SyncEntityType` names (singular) expected by Go API `POST /api/v1/sync/push`.
String normalizeSyncEntityType(String raw) {
  return switch (raw.trim()) {
    'bookmarks' => 'bookmark',
    'notes' => 'note',
    'highlights' => 'highlight',
    'reading_progress' => 'reading_progress',
    'research_workspaces' => 'workspace',
    'workspace_items' => 'workspace_item',
    'search_scopes' => 'search_scope',
    'reading_sessions' => 'reading_session',
    'ignored_books' => 'ignored_book',
    'user_library_items' => 'library_item',
    final other => other,
  };
}

/// Production HTTP client for `TB-1` Auth, Sync (`push`, `pull`, `410` snapshot
/// recovery), Account Devices (`list`, `revoke`, `401 DEVICE_REVOKED`),
/// Account Data Export, and Permanent Account Deletion.
class HttpAuthSyncClient implements SyncTransport {
  HttpAuthSyncClient({
    required this.baseUrl,
    required this.tokenStore,
    HttpJsonTransport? httpTransport,
    String Function()? nowIsoProvider,
  }) : _http = httpTransport ?? DartIoHttpJsonTransport(),
       _nowIso =
           nowIsoProvider ?? (() => DateTime.now().toUtc().toIso8601String());

  final String baseUrl;
  final SecureTokenStore tokenStore;
  final HttpJsonTransport _http;
  final String Function() _nowIso;

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final trimmedBase = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final parsed = Uri.parse('$trimmedBase$path');
    if (queryParameters == null || queryParameters.isEmpty) {
      return parsed;
    }
    return parsed.replace(queryParameters: queryParameters);
  }

  Map<String, dynamic> _decodeObject(String raw) {
    if (raw.trim().isEmpty) return const <String, dynamic>{};
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return const <String, dynamic>{};
  }

  Future<Never> _throwForErrorResponse(HttpJsonResponse response) async {
    final body = _decodeObject(response.body);
    final code = (body['code'] as String?) ?? 'HTTP_${response.statusCode}';
    final message = (body['message'] as String?) ?? 'Request failed';
    final details = body['details'];

    if (response.statusCode == 401) {
      if (code == 'DEVICE_REVOKED') {
        await tokenStore.clearTokens();
        throw DeviceRevokedException(message);
      }
      if (code == 'ACCOUNT_DELETED') {
        await tokenStore.clearTokens();
        throw AccountDeletedException(message);
      }
      throw AuthUnauthorizedException(code: code, message: message);
    }
    if (response.statusCode == 403 && code == 'REAUTH_REQUIRED') {
      throw ReauthRequiredException(message);
    }
    if (response.statusCode == 410 && code == 'RESYNC_REQUIRED') {
      final minRev = details is Map<String, dynamic>
          ? (details['min_available_revision'] as num?)?.toInt() ?? 0
          : 0;
      throw ResyncRequiredException(minRev);
    }
    if (response.statusCode == 429) {
      throw RateLimitedException(message);
    }
    throw ApiRequestException(
      statusCode: response.statusCode,
      code: code,
      message: message,
    );
  }

  Future<HttpJsonResponse> _sendAuthorized({
    required String method,
    required Uri uri,
    String? body,
    bool allowRefreshRetry = true,
  }) async {
    final tokens = await tokenStore.readTokens();
    if (tokens == null || tokens.accessTokenJwt.isEmpty) {
      throw const AuthUnauthorizedException(
        code: 'UNAUTHORIZED',
        message: 'Authentication required',
      );
    }

    final response = await _http.send(
      method: method,
      uri: uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${tokens.accessTokenJwt}',
      },
      body: body,
    );

    if (response.statusCode == 401 && allowRefreshRetry) {
      final errObj = _decodeObject(response.body);
      final errCode = errObj['code'] as String?;
      if (errCode == 'TOKEN_EXPIRED' && tokens.refreshTokenOpaque.isNotEmpty) {
        await refreshSession(deviceId: tokens.deviceId);
        return _sendAuthorized(
          method: method,
          uri: uri,
          body: body,
          allowRefreshRetry: false,
        );
      }
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForErrorResponse(response);
    }
    return response;
  }

  /// `POST /api/v1/auth/otp/request` -> `202 Accepted`.
  Future<void> requestOtp({
    required String email,
    String locale = 'ur',
  }) async {
    final response = await _http.send(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/otp/request'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim().toLowerCase(),
        'locale': locale,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForErrorResponse(response);
    }
  }

  /// `POST /api/v1/auth/otp/verify` -> `200 OK` and persists tokens in [tokenStore].
  Future<AuthSessionResponse> verifyOtp({
    required String email,
    required String code,
    required String deviceId,
    required String deviceName,
    String platform = 'android',
  }) async {
    final response = await _http.send(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/otp/verify'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim().toLowerCase(),
        'code': code.trim(),
        'device_id': deviceId,
        'device_name': deviceName,
        'platform': platform,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForErrorResponse(response);
    }
    final data = _decodeObject(response.body);
    final session = AuthSessionResponse(
      accessToken: data['access_token'] as String? ?? '',
      refreshToken: data['refresh_token'] as String? ?? '',
      expiresInSeconds: (data['expires_in_seconds'] as num?)?.toInt() ?? 900,
      userId: data['user_id'] as String? ?? '',
      deviceId: data['device_id'] as String? ?? deviceId,
    );
    await tokenStore.writeTokens(
      SessionTokens(
        accessTokenJwt: session.accessToken,
        refreshTokenOpaque: session.refreshToken,
        userId: session.userId,
        deviceId: session.deviceId,
      ),
    );
    return session;
  }

  /// `POST /api/v1/auth/token/refresh` -> rotates refresh + access tokens.
  Future<AuthSessionResponse> refreshSession({String? deviceId}) async {
    final existing = await tokenStore.readTokens();
    final refreshToken = existing?.refreshTokenOpaque ?? '';
    final effectiveDeviceId = deviceId ?? existing?.deviceId ?? '';
    if (refreshToken.isEmpty) {
      throw const AuthUnauthorizedException(
        code: 'UNAUTHORIZED',
        message: 'Refresh token missing',
      );
    }
    final response = await _http.send(
      method: 'POST',
      uri: _buildUri('/api/v1/auth/token/refresh'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'refresh_token': refreshToken,
        if (effectiveDeviceId.isNotEmpty) 'device_id': effectiveDeviceId,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await _throwForErrorResponse(response);
    }
    final data = _decodeObject(response.body);
    final session = AuthSessionResponse(
      accessToken: data['access_token'] as String? ?? '',
      refreshToken: data['refresh_token'] as String? ?? refreshToken,
      expiresInSeconds: (data['expires_in_seconds'] as num?)?.toInt() ?? 900,
      userId: data['user_id'] as String? ?? existing?.userId ?? '',
      deviceId: data['device_id'] as String? ?? effectiveDeviceId,
    );
    await tokenStore.writeTokens(
      SessionTokens(
        accessTokenJwt: session.accessToken,
        refreshTokenOpaque: session.refreshToken,
        userId: session.userId,
        deviceId: session.deviceId,
      ),
    );
    return session;
  }

  /// `POST /api/v1/auth/logout` -> revokes token family and clears local [tokenStore].
  Future<void> logout() async {
    final tokens = await tokenStore.readTokens();
    try {
      if (tokens != null && tokens.accessTokenJwt.isNotEmpty) {
        await _sendAuthorized(
          method: 'POST',
          uri: _buildUri('/api/v1/auth/logout'),
          allowRefreshRetry: false,
        );
      }
    } on AuthUnauthorizedException {
      // Already expired/unauthorized on server; local clear still completes.
    } on DeviceRevokedException {
      // Already revoked on server; local clear still completes.
    } on AccountDeletedException {
      // Already deleted on server; local clear still completes.
    } finally {
      await tokenStore.clearTokens();
    }
  }

  /// `POST /api/v1/sync/push` implementing [SyncTransport.push].
  @override
  Future<SyncPushResponse> push(List<SyncOutboxItem> batch) async {
    final tokens = await tokenStore.readTokens();
    final deviceId = tokens?.deviceId ?? '';
    final nowIso = _nowIso();

    final encodedChanges = batch.map((item) {
      dynamic decodedPayload;
      try {
        decodedPayload = jsonDecode(item.payloadJson);
      } on Object {
        decodedPayload = const <String, dynamic>{};
      }
      return <String, dynamic>{
        'change_id': item.changeId,
        'entity_type': normalizeSyncEntityType(item.entityType),
        'entity_id': item.entityId,
        'operation': item.operation,
        'base_revision': item.baseRevision,
        'client_updated_at': nowIso,
        'device_id': deviceId,
        'payload': decodedPayload,
      };
    }).toList(growable: false);

    final response = await _sendAuthorized(
      method: 'POST',
      uri: _buildUri('/api/v1/sync/push'),
      body: jsonEncode({
        'device_id': deviceId,
        'changes': encodedChanges,
      }),
    );

    final data = _decodeObject(response.body);
    final currentRevision = (data['current_revision'] as num?)?.toInt() ?? 0;
    final rawResults = (data['results'] as List<dynamic>?) ?? const [];

    final byChangeId = {for (final item in batch) item.changeId: item};
    final accepted = <String>[];
    final conflicts = <SyncConflictItem>[];

    for (final raw in rawResults) {
      if (raw is! Map<String, dynamic>) continue;
      final changeId = raw['change_id'] as String? ?? '';
      final status = raw['status'] as String? ?? '';
      if (status == 'acked') {
        accepted.add(changeId);
      } else if (status == 'revision_mismatch' || status == 'parent_deleted') {
        final orig = byChangeId[changeId];
        final serverEntity = raw['server_entity'];
        conflicts.add(
          SyncConflictItem(
            changeId: changeId,
            entityType: orig?.entityType ?? '',
            entityId: orig?.entityId ?? '',
            serverRevision: (raw['server_revision'] as num?)?.toInt() ?? 0,
            serverPayloadJson: serverEntity == null
                ? '{}'
                : jsonEncode(serverEntity),
          ),
        );
      }
    }

    return SyncPushResponse(
      acceptedChangeIds: accepted,
      conflicts: conflicts,
      currentRevision: currentRevision,
    );
  }

  /// `GET /api/v1/sync/pull?since_revision=&limit=`.
  Future<SyncPullPage> pullPage({
    required int sinceRevision,
    int limit = 200,
  }) async {
    final response = await _sendAuthorized(
      method: 'GET',
      uri: _buildUri('/api/v1/sync/pull', {
        'since_revision': sinceRevision.toString(),
        'limit': limit.toString(),
      }),
    );

    final data = _decodeObject(response.body);
    final rawChanges = (data['changes'] as List<dynamic>?) ?? const [];
    final changes = <SyncPullChange>[];
    for (final raw in rawChanges) {
      if (raw is! Map<String, dynamic>) continue;
      final payloadRaw = raw['payload'];
      changes.add(
        SyncPullChange(
          revision: (raw['revision'] as num?)?.toInt() ?? 0,
          changeId: raw['change_id'] as String? ?? '',
          entityType: raw['entity_type'] as String? ?? '',
          entityId: raw['entity_id'] as String? ?? '',
          operation: raw['operation'] as String? ?? 'upsert',
          deviceId: raw['device_id'] as String? ?? '',
          serverReceivedAt: raw['server_received_at'] as String? ?? '',
          payload: payloadRaw is Map<String, dynamic>
              ? payloadRaw
              : const <String, dynamic>{},
        ),
      );
    }

    return SyncPullPage(
      currentRevision: (data['current_revision'] as num?)?.toInt() ?? 0,
      minAvailableRevision:
          (data['min_available_revision'] as num?)?.toInt() ?? 0,
      hasMore: (data['has_more'] as bool?) ?? false,
      changes: changes,
    );
  }

  /// Implements [SyncTransport.pullSince] by paginating `GET /api/v1/sync/pull`
  /// until `has_more` is false. Throws [ResyncRequiredException] on `410`.
  @override
  Future<int> pullSince(int cursor) async {
    var nextCursor = cursor;
    var latestRevision = cursor;
    while (true) {
      final page = await pullPage(sinceRevision: nextCursor);
      latestRevision = page.currentRevision;
      if (page.changes.isNotEmpty) {
        nextCursor = page.changes.last.revision;
      }
      if (!page.hasMore || page.changes.isEmpty) {
        return latestRevision;
      }
    }
  }

  /// `POST /api/v1/sync/snapshot/init`.
  Future<SnapshotInitResult> snapshotInit() async {
    final response = await _sendAuthorized(
      method: 'POST',
      uri: _buildUri('/api/v1/sync/snapshot/init'),
    );
    final data = _decodeObject(response.body);
    final entityTypes = ((data['entity_types'] as List<dynamic>?) ?? const [])
        .whereType<String>()
        .toList(growable: false);
    return SnapshotInitResult(
      snapshotRevision: (data['snapshot_revision'] as num?)?.toInt() ?? 0,
      entityTypes: entityTypes,
    );
  }

  /// `GET /api/v1/sync/snapshot/page`.
  Future<SnapshotPageResult> snapshotPage({
    required int snapshotRevision,
    required String entityType,
    String? afterId,
    int limit = 200,
  }) async {
    final query = <String, String>{
      'snapshot_revision': snapshotRevision.toString(),
      'entity_type': normalizeSyncEntityType(entityType),
      'limit': limit.toString(),
    };
    if (afterId != null && afterId.isNotEmpty) {
      query['after_id'] = afterId;
    }

    final response = await _sendAuthorized(
      method: 'GET',
      uri: _buildUri('/api/v1/sync/snapshot/page', query),
    );
    final data = _decodeObject(response.body);
    final rawItems = (data['items'] as List<dynamic>?) ?? const [];
    final items = <SnapshotPageItem>[];
    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final payloadRaw = raw['payload'];
      items.add(
        SnapshotPageItem(
          entityId: raw['entity_id'] as String? ?? '',
          revision: (raw['revision'] as num?)?.toInt() ?? snapshotRevision,
          payload: payloadRaw is Map<String, dynamic>
              ? payloadRaw
              : const <String, dynamic>{},
        ),
      );
    }

    return SnapshotPageResult(
      snapshotRevision:
          (data['snapshot_revision'] as num?)?.toInt() ?? snapshotRevision,
      entityType: data['entity_type'] as String? ?? entityType,
      nextAfterId: data['next_after_id'] as String?,
      hasMore: (data['has_more'] as bool?) ?? false,
      items: items,
    );
  }

  /// Full `410 RESYNC_REQUIRED` recovery helper: initializes a snapshot and
  /// keyset-paginates every entity type, invoking [onPage] for each page.
  Future<int> recoverFullSnapshot({
    required void Function(String entityType, List<SnapshotPageItem> items)
    onPage,
    int pageLimit = 200,
  }) async {
    final init = await snapshotInit();
    for (final entityType in init.entityTypes) {
      String? afterId;
      while (true) {
        final page = await snapshotPage(
          snapshotRevision: init.snapshotRevision,
          entityType: entityType,
          afterId: afterId,
          limit: pageLimit,
        );
        if (page.items.isNotEmpty) {
          onPage(entityType, page.items);
        }
        if (!page.hasMore ||
            page.nextAfterId == null ||
            page.nextAfterId!.isEmpty) {
          break;
        }
        afterId = page.nextAfterId;
      }
    }
    return init.snapshotRevision;
  }

  /// `GET /api/v1/account/preferences`.
  Future<Map<String, dynamic>> getPreferences() async {
    final response = await _sendAuthorized(
      method: 'GET',
      uri: _buildUri('/api/v1/account/preferences'),
    );
    return _decodeObject(response.body);
  }

  /// `PATCH /api/v1/account/preferences`.
  Future<Map<String, dynamic>> updatePreferences(
    Map<String, dynamic> patch,
  ) async {
    final response = await _sendAuthorized(
      method: 'PATCH',
      uri: _buildUri('/api/v1/account/preferences'),
      body: jsonEncode(patch),
    );
    return _decodeObject(response.body);
  }

  /// `GET /api/v1/account/devices`.
  Future<List<DeviceSummary>> listDevices() async {
    final response = await _sendAuthorized(
      method: 'GET',
      uri: _buildUri('/api/v1/account/devices'),
    );
    final data = _decodeObject(response.body);
    final rawDevices = (data['devices'] as List<dynamic>?) ?? const [];
    return rawDevices
        .whereType<Map<String, dynamic>>()
        .map(
          (d) => DeviceSummary(
            deviceId: d['device_id'] as String? ?? '',
            deviceName: d['device_name'] as String? ?? '',
            platform: d['platform'] as String? ?? 'android',
            lastSeenAt: d['last_seen_at'] as String? ?? '',
            revokedAt: d['revoked_at'] as String?,
            isCurrent: (d['is_current'] as bool?) ?? false,
          ),
        )
        .toList(growable: false);
  }

  /// `POST /api/v1/account/devices/{deviceId}/revoke` -> `204 No Content`.
  Future<void> revokeDevice(String deviceId) async {
    await _sendAuthorized(
      method: 'POST',
      uri: _buildUri('/api/v1/account/devices/$deviceId/revoke'),
    );
  }

  AccountExportRecord _parseExportRecord(Map<String, dynamic> data) {
    return AccountExportRecord(
      exportId: data['export_id'] as String? ?? '',
      status: data['status'] as String? ?? 'queued',
      downloadUrl: data['download_url'] as String?,
      expiresAt: data['expires_at'] as String?,
    );
  }

  /// `POST /api/v1/account/export` -> `202 Accepted`.
  Future<AccountExportRecord> createAccountExport() async {
    final response = await _sendAuthorized(
      method: 'POST',
      uri: _buildUri('/api/v1/account/export'),
    );
    return _parseExportRecord(_decodeObject(response.body));
  }

  /// `GET /api/v1/account/export/{exportId}` -> `200 OK`.
  Future<AccountExportRecord> getAccountExport(String exportId) async {
    final encodedId = Uri.encodeComponent(exportId);
    final response = await _sendAuthorized(
      method: 'GET',
      uri: _buildUri('/api/v1/account/export/$encodedId'),
    );
    return _parseExportRecord(_decodeObject(response.body));
  }

  /// `DELETE /api/v1/account` -> `204 No Content` (or throws
  /// [ReauthRequiredException] on `403 REAUTH_REQUIRED`).
  Future<void> deleteAccount() async {
    await _sendAuthorized(
      method: 'DELETE',
      uri: _buildUri('/api/v1/account'),
    );
    await tokenStore.clearTokens();
  }
}
