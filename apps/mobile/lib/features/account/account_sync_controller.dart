import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:maktabatul_kabeer/core/auth/auth_sync_api_client.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_executor.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/sync/sync_client.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_restore_controller.dart';
import 'package:path_provider/path_provider.dart';

/// High-level sync lifecycle phase surfaced to the Mobile account/sync UI.
enum SyncStatusPhase {
  idle,
  pushing,
  pulling,
  resyncingSnapshot,
  synced,
  conflictSaved,
  deviceRevoked,
  error,
}

/// Outcome of an account deletion attempt (`DELETE /api/v1/account`).
enum AccountDeleteOutcome {
  deleted,
  reauthRequired,
  failed,
}

/// Holds open isolated handles for a single Gate 1 migration execution.
class MigrationWorkspaceHandles {
  const MigrationWorkspaceHandles({
    required this.guestDb,
    required this.targetUserDb,
    required this.journalStore,
    required this.close,
  });

  final LocalUserDatabase guestDb;
  final LocalUserDatabase targetUserDb;
  final GuestMigrationJournalStore journalStore;
  final void Function() close;
}

typedef MigrationWorkspaceOpener =
    Future<MigrationWorkspaceHandles> Function(String userId, String deviceId);

/// Coordinates Mobile OTP authentication, Gate 1 (`F-115`) crash-safe guest
/// migration, delta sync (`push`/`pull`), `410 RESYNC_REQUIRED` snapshot
/// recovery, `401 DEVICE_REVOKED` / `401 ACCOUNT_DELETED` fail-closed handling,
/// Cloud Shelf (`میری الماری`), Account Data Export, and Permanent Account
/// Deletion.
class AccountSyncController extends ChangeNotifier {
  AccountSyncController({
    required this.apiClient,
    MigrationWorkspaceOpener? migrationWorkspaceOpener,
    this.onAccountDeletedCleanup,
    String Function()? uuidGenerator,
    String Function()? nowIsoProvider,
  }) : _migrationWorkspaceOpener =
           migrationWorkspaceOpener ?? _defaultMigrationWorkspaceOpener,
       _nextUuid = uuidGenerator ?? _generateRandomUuid,
       _nowIso =
           nowIsoProvider ?? (() => DateTime.now().toUtc().toIso8601String());

  final HttpAuthSyncClient apiClient;
  final MigrationWorkspaceOpener _migrationWorkspaceOpener;
  final Future<void> Function(String userId)? onAccountDeletedCleanup;
  final String Function() _nextUuid;
  final String Function() _nowIso;

  /// Default host cleanup helper that deletes only `user_data_<userId>.db`
  /// (and its WAL/SHM sidecars), preserving `books/`, `catalog.db`, and `user_data_guest.db`.
  static Future<void> defaultDeleteUserDatabase(String userId) async {
    final supportDirectory = await getApplicationSupportDirectory();
    final usersDirectory = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}users',
    );
    AccountDatabaseManager(usersDirectory).deleteUserDatabase(userId);
  }

  AccountSyncMode _mode = AccountSyncMode.guest;
  AccountSyncMode get mode => _mode;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  bool _otpRequested = false;
  bool get otpRequested => _otpRequested;

  String? _pendingEmail;
  String? get pendingEmail => _pendingEmail;

  String? _signedInEmail;
  String? get signedInEmail => _signedInEmail;

  String? _userId;
  String? get userId => _userId;

  String? _deviceId;
  String? get deviceId => _deviceId;

  bool _deviceRevoked = false;
  bool get deviceRevoked => _deviceRevoked;

  bool _accountDeleted = false;
  bool get accountDeleted => _accountDeleted;

  AccountExportRecord? _exportRecord;
  AccountExportRecord? get exportRecord => _exportRecord;

  bool _exportBusy = false;
  bool get exportBusy => _exportBusy;

  bool _deleteReauthRequired = false;
  bool get deleteReauthRequired => _deleteReauthRequired;

  bool _deleteReauthOtpSent = false;
  bool get deleteReauthOtpSent => _deleteReauthOtpSent;

  bool _deleteBusy = false;
  bool get deleteBusy => _deleteBusy;

  SyncStatusPhase _syncPhase = SyncStatusPhase.idle;
  SyncStatusPhase get syncPhase => _syncPhase;

  int _lastSyncedRevision = 0;
  int get lastSyncedRevision => _lastSyncedRevision;

  String? _lastSyncedAtIso;
  String? get lastSyncedAtIso => _lastSyncedAtIso;

  int _lastConflictCount = 0;
  int get lastConflictCount => _lastConflictCount;

  int _lastPulledCount = 0;
  int get lastPulledCount => _lastPulledCount;

  bool _hasUnmigratedGuestData = false;
  bool get hasUnmigratedGuestData => _hasUnmigratedGuestData;

  bool _hasInterruptedMigrationRun = false;
  bool get hasInterruptedMigrationRun => _hasInterruptedMigrationRun;

  int _guestItemCount = 0;
  int get guestItemCount => _guestItemCount;

  bool _migrationDeferredByUser = false;
  bool get migrationDeferredByUser => _migrationDeferredByUser;

  GuestMigrationResult? _lastMigrationResult;
  GuestMigrationResult? get lastMigrationResult => _lastMigrationResult;

  List<DeviceSummary> _devices = const [];
  List<DeviceSummary> get devices => _devices;

  final Map<String, CloudShelfItem> _cloudShelf = <String, CloudShelfItem>{};
  List<CloudShelfItem> get cloudShelf => List.unmodifiable(_cloudShelf.values);

  String? _errorCode;
  String? get errorCode => _errorCode;

  String? _errorDetail;
  String? get errorDetail => _errorDetail;

  bool get isAuthenticated => _userId != null && _userId!.isNotEmpty;

  bool get shouldShowMigrationCard =>
      isAuthenticated &&
      !_deviceRevoked &&
      _mode == AccountSyncMode.authenticatedLocalOnly &&
      !_migrationDeferredByUser &&
      (_hasUnmigratedGuestData || _hasInterruptedMigrationRun);

  /// Upserts a book into the in-memory synced Cloud Shelf (`میری الماری`).
  void upsertCloudShelfItem(CloudShelfItem item) {
    _cloudShelf[item.key] = item;
    notifyListeners();
  }

  /// Removes a book from the in-memory synced Cloud Shelf (`میری الماری`).
  void removeCloudShelfItem(String bookId, {String editionId = 'ed-1'}) {
    _cloudShelf.remove('$bookId::$editionId');
    notifyListeners();
  }

  static String _generateRandomUuid() {
    final random = Random.secure();
    String hex(int count) =>
        List.generate(count, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  static Future<MigrationWorkspaceHandles> _defaultMigrationWorkspaceOpener(
    String userId,
    String deviceId,
  ) async {
    final supportDirectory = await getApplicationSupportDirectory();
    final usersDirectory = Directory(
      '${supportDirectory.path}${Platform.pathSeparator}users',
    );
    final manager = AccountDatabaseManager(usersDirectory);
    final guestDb = manager.openGuestDatabase();
    final targetUserDb = manager.openUserDatabase(
      userId: userId,
      deviceId: deviceId,
    );
    final journalStore = GuestMigrationJournalStore.open(
      manager.migrationJournalDbPath,
    );
    return MigrationWorkspaceHandles(
      guestDb: guestDb,
      targetUserDb: targetUserDb,
      journalStore: journalStore,
      close: () {
        journalStore.close();
        targetUserDb.close();
        guestDb.close();
      },
    );
  }

  /// Counts unmigrated local guest items in [guestDb].
  static int countGuestItems(LocalUserDatabase guestDb) {
    return guestDb.listBookmarks().length +
        guestDb.listNotes().length +
        guestDb.listHighlights().length +
        guestDb.listReadingSessions().length;
  }

  void _clearError() {
    _errorCode = null;
    _errorDetail = null;
  }

  /// Dismisses the post-deletion confirmation banner.
  void dismissAccountDeletedNotice() {
    _accountDeleted = false;
    if (_errorCode == 'ACCOUNT_DELETED') {
      _clearError();
    }
    notifyListeners();
  }

  /// Step 1 of OTP login: requests a 6-digit verification code via email.
  Future<bool> requestOtp({
    required String email,
    String locale = 'ur',
  }) async {
    final normalized = email.trim().toLowerCase();
    if (normalized.isEmpty || !normalized.contains('@')) {
      _errorCode = 'INVALID_EMAIL';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _accountDeleted = false;
    _clearError();
    notifyListeners();

    try {
      await apiClient.requestOtp(email: normalized, locale: locale);
      _pendingEmail = normalized;
      _otpRequested = true;
      return true;
    } on RateLimitedException catch (e) {
      _errorCode = 'RATE_LIMITED';
      _errorDetail = e.message;
      return false;
    } on Object catch (e) {
      _errorCode = 'OTP_REQUEST_FAILED';
      _errorDetail = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Step 2 of OTP login: verifies the 6-digit code and enters
  /// [AccountSyncMode.authenticatedLocalOnly] so guest data is NEVER silently merged.
  Future<bool> verifyOtp({
    required String email,
    required String code,
    required LocalUserDatabase guestDb,
    String deviceName = 'Mobile',
    String platform = 'android',
    GuestMigrationJournalStore? journalStoreForInspection,
  }) async {
    final normalized = email.trim().toLowerCase();
    final trimmedCode = code.trim();
    if (normalized.isEmpty || trimmedCode.length != 6) {
      _errorCode = 'INVALID_OTP';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _accountDeleted = false;
    _clearError();
    notifyListeners();

    try {
      final deviceId = guestDb.getOrCreateDeviceId();
      final session = await apiClient.verifyOtp(
        email: normalized,
        code: trimmedCode,
        deviceId: deviceId,
        deviceName: deviceName,
        platform: platform,
      );
      _signedInEmail = normalized;
      _userId = session.userId;
      _deviceId = session.deviceId;
      _otpRequested = false;
      _pendingEmail = null;
      _deviceRevoked = false;
      _migrationDeferredByUser = false;
      _exportRecord = null;
      _deleteReauthRequired = false;
      _deleteReauthOtpSent = false;

      // Inspect guest DB & active journal run for Gate 1 prompt.
      final alreadyMigratedTo = guestDb.getSetting('migrated_to_user_id');
      final itemCount = countGuestItems(guestDb);
      _guestItemCount = alreadyMigratedTo == null ? itemCount : 0;
      _hasUnmigratedGuestData = _guestItemCount > 0;
      _hasInterruptedMigrationRun =
          journalStoreForInspection?.getActiveRun(session.userId) != null;

      // Strict Gate 1: if unmigrated guest data or an interrupted run exists,
      // stay in `authenticatedLocalOnly` until the user explicitly chooses.
      _mode = (_hasUnmigratedGuestData || _hasInterruptedMigrationRun)
          ? AccountSyncMode.authenticatedLocalOnly
          : AccountSyncMode.authenticatedSynced;
      _syncPhase = SyncStatusPhase.idle;
      return true;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return false;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return false;
    } on AuthUnauthorizedException catch (e) {
      _errorCode = e.code;
      _errorDetail = e.message;
      return false;
    } on Object catch (e) {
      _errorCode = 'OTP_VERIFY_FAILED';
      _errorDetail = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Resets the OTP step so the user can edit their email or stay in Guest mode.
  void cancelOtpEntry() {
    _otpRequested = false;
    _pendingEmail = null;
    _clearError();
    notifyListeners();
  }

  /// Explicit user choice: keep `authenticatedLocalOnly` without migrating
  /// or modifying `user_data_guest.db` (`Gate 1` / `F-115`).
  void keepLocalOnlyWithoutMigration() {
    if (!isAuthenticated) return;
    _mode = AccountSyncMode.authenticatedLocalOnly;
    _migrationDeferredByUser = true;
    _clearError();
    notifyListeners();
  }

  /// Re-opens the Gate 1 migration card if the user deferred it earlier.
  void promptMigrationAgain() {
    _migrationDeferredByUser = false;
    notifyListeners();
  }

  /// Runs or resumes crash-safe Gate 1 guest-to-account migration via
  /// [GuestMigrationExecutor]. Transitions to [AccountSyncMode.authenticatedSynced]
  /// ONLY when 100% of rows are server-acknowledged (`guestDbFinalized == true`).
  Future<GuestMigrationResult?> runOrResumeGuestMigration({
    LocalUserDatabase? guestDbOverride,
    LocalUserDatabase? targetUserDbOverride,
    GuestMigrationJournalStore? journalStoreOverride,
    int batchSize = 50,
  }) async {
    final uid = _userId;
    final devId = _deviceId;
    if (uid == null || uid.isEmpty || devId == null || devId.isEmpty) {
      return null;
    }

    _isBusy = true;
    _clearError();
    notifyListeners();

    MigrationWorkspaceHandles? ownedHandles;
    try {
      final LocalUserDatabase guestDb;
      final LocalUserDatabase targetUserDb;
      final GuestMigrationJournalStore journalStore;

      if (guestDbOverride != null &&
          targetUserDbOverride != null &&
          journalStoreOverride != null) {
        guestDb = guestDbOverride;
        targetUserDb = targetUserDbOverride;
        journalStore = journalStoreOverride;
      } else {
        ownedHandles = await _migrationWorkspaceOpener(uid, devId);
        guestDb = ownedHandles.guestDb;
        targetUserDb = ownedHandles.targetUserDb;
        journalStore = ownedHandles.journalStore;
      }

      final executor = GuestMigrationExecutor(
        journalStore: journalStore,
        transport: apiClient,
        nextUuid: _nextUuid,
        batchSize: batchSize,
        nowIsoProvider: _nowIso,
      );

      final result = await executor.execute(
        guestDb: guestDb,
        targetUserDb: targetUserDb,
        targetUserId: uid,
      );
      _lastMigrationResult = result;
      if (result.guestDbFinalized) {
        _hasUnmigratedGuestData = false;
        _hasInterruptedMigrationRun = false;
        _guestItemCount = 0;
        _migrationDeferredByUser = false;
        _mode = AccountSyncMode.authenticatedSynced;
      } else {
        _hasInterruptedMigrationRun = true;
        _mode = AccountSyncMode.authenticatedLocalOnly;
      }
      return result;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return null;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return null;
    } on Object catch (e) {
      _hasInterruptedMigrationRun = true;
      _errorCode = 'MIGRATION_FAILED';
      _errorDetail = e.toString();
      return null;
    } finally {
      ownedHandles?.close();
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Executes a full sync cycle (`push` -> non-destructive conflict copies ->
  /// `pull` -> automatic `410 RESYNC_REQUIRED` snapshot recovery).
  Future<bool> syncNow({required LocalUserDatabase activeDb}) async {
    if (!isAuthenticated || _deviceRevoked) {
      return false;
    }
    if (_mode != AccountSyncMode.authenticatedSynced) {
      _errorCode = 'SYNC_PAUSED_LOCAL_ONLY';
      notifyListeners();
      return false;
    }

    _isBusy = true;
    _clearError();
    _lastConflictCount = 0;
    _lastPulledCount = 0;
    _syncPhase = SyncStatusPhase.pushing;
    notifyListeners();

    try {
      final outbox = _collectOutboxItems(activeDb);
      if (outbox.isNotEmpty) {
        final coordinator = SyncClientCoordinator(
          transport: apiClient,
          nextUuid: _nextUuid,
        );
        final pushOutcome = await coordinator.flushOutbox(outbox);
        _lastSyncedRevision = pushOutcome.newRevision;

        if (pushOutcome.conflictCopies.isNotEmpty) {
          _lastConflictCount = pushOutcome.conflictCopies.length;
          _persistConflictCopies(activeDb, pushOutcome.conflictCopies);
        }
        _markAckedRowsSynced(
          activeDb,
          outbox,
          pushOutcome.ackedIds.toSet(),
          pushOutcome.newRevision,
        );
      }

      _syncPhase = SyncStatusPhase.pulling;
      notifyListeners();

      final storedCursor =
          int.tryParse(activeDb.getSetting('sync_cursor') ?? '') ?? 0;
      var cursor = storedCursor;

      try {
        while (true) {
          final page = await apiClient.pullPage(sinceRevision: cursor);
          for (final change in page.changes) {
            _applyRemoteEntity(
              db: activeDb,
              entityType: change.entityType,
              entityId: change.entityId,
              operation: change.operation,
              revision: change.revision,
              payload: change.payload,
            );
            _lastPulledCount++;
          }
          _lastSyncedRevision = page.currentRevision;
          if (page.changes.isNotEmpty) {
            cursor = page.changes.last.revision;
          }
          if (!page.hasMore || page.changes.isEmpty) {
            break;
          }
        }
        activeDb.setSetting('sync_cursor', _lastSyncedRevision.toString());
      } on ResyncRequiredException {
        _syncPhase = SyncStatusPhase.resyncingSnapshot;
        notifyListeners();
        final snapRev = await apiClient.recoverFullSnapshot(
          onPage: (entityType, items) {
            for (final item in items) {
              _applyRemoteEntity(
                db: activeDb,
                entityType: entityType,
                entityId: item.entityId,
                operation: 'upsert',
                revision: item.revision,
                payload: item.payload,
              );
              _lastPulledCount++;
            }
          },
        );
        _lastSyncedRevision = snapRev;
        activeDb.setSetting('sync_cursor', snapRev.toString());
      }

      _lastSyncedAtIso = _nowIso();
      _syncPhase = _lastConflictCount > 0
          ? SyncStatusPhase.conflictSaved
          : SyncStatusPhase.synced;
      return true;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return false;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return false;
    } on Object catch (e) {
      _syncPhase = SyncStatusPhase.error;
      _errorCode = 'SYNC_FAILED';
      _errorDetail = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Refreshes active and revoked devices from `GET /api/v1/account/devices`.
  Future<bool> refreshDevices() async {
    if (!isAuthenticated || _deviceRevoked) return false;
    _isBusy = true;
    _clearError();
    notifyListeners();

    try {
      _devices = await apiClient.listDevices();
      return true;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return false;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return false;
    } on Object catch (e) {
      _errorCode = 'DEVICES_LOAD_FAILED';
      _errorDetail = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Revokes a device via `POST /api/v1/account/devices/{deviceId}/revoke`.
  Future<bool> revokeDevice(String targetDeviceId) async {
    if (!isAuthenticated || _deviceRevoked) return false;
    _isBusy = true;
    _clearError();
    notifyListeners();

    try {
      await apiClient.revokeDevice(targetDeviceId);
      if (targetDeviceId == _deviceId) {
        _handleDeviceRevoked('Current device revoked');
      } else {
        _devices = await apiClient.listDevices();
      }
      return true;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return false;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return false;
    } on Object catch (e) {
      _errorCode = 'DEVICE_REVOKE_FAILED';
      _errorDetail = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  /// Requests an asynchronous account data export (`POST /api/v1/account/export`).
  Future<AccountExportRecord?> requestDataExport() async {
    if (!isAuthenticated || _deviceRevoked) return null;
    _exportBusy = true;
    _clearError();
    notifyListeners();

    try {
      _exportRecord = await apiClient.createAccountExport();
      return _exportRecord;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return null;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return null;
    } on Object catch (e) {
      _errorCode = 'EXPORT_FAILED';
      _errorDetail = e.toString();
      return null;
    } finally {
      _exportBusy = false;
      notifyListeners();
    }
  }

  /// Refreshes status for the active export job (`GET /api/v1/account/export/{id}`).
  Future<AccountExportRecord?> refreshDataExportStatus() async {
    final current = _exportRecord;
    if (!isAuthenticated || _deviceRevoked || current == null) return null;
    _exportBusy = true;
    _clearError();
    notifyListeners();

    try {
      _exportRecord = await apiClient.getAccountExport(current.exportId);
      return _exportRecord;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return null;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return null;
    } on Object catch (e) {
      _errorCode = 'EXPORT_FAILED';
      _errorDetail = e.toString();
      return null;
    } finally {
      _exportBusy = false;
      notifyListeners();
    }
  }

  /// Permanently deletes the cloud account (`DELETE /api/v1/account`) while
  /// preserving all local SQLite notes/bookmarks/highlights on this device.
  Future<AccountDeleteOutcome> deleteAccount() async {
    if (!isAuthenticated || _deviceRevoked) {
      return AccountDeleteOutcome.failed;
    }
    _deleteBusy = true;
    _clearError();
    notifyListeners();

    try {
      await apiClient.deleteAccount();
      _completeAccountDeletion(fromRemoteError: false);
      return AccountDeleteOutcome.deleted;
    } on ReauthRequiredException {
      _deleteReauthRequired = true;
      _deleteReauthOtpSent = false;
      return AccountDeleteOutcome.reauthRequired;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return AccountDeleteOutcome.failed;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return AccountDeleteOutcome.deleted;
    } on Object catch (e) {
      _errorCode = 'ACCOUNT_DELETE_FAILED';
      _errorDetail = e.toString();
      return AccountDeleteOutcome.failed;
    } finally {
      _deleteBusy = false;
      notifyListeners();
    }
  }

  /// Sends a fresh verification code to the signed-in email so the user can
  /// satisfy the 5-minute re-authentication window for account deletion.
  Future<bool> requestDeleteReauthCode({String locale = 'ur'}) async {
    final email = _signedInEmail?.trim().toLowerCase();
    if (!isAuthenticated || email == null || email.isEmpty) return false;

    _deleteBusy = true;
    _clearError();
    notifyListeners();

    try {
      await apiClient.requestOtp(email: email, locale: locale);
      _deleteReauthOtpSent = true;
      return true;
    } on RateLimitedException catch (e) {
      _errorCode = 'RATE_LIMITED';
      _errorDetail = e.message;
      return false;
    } on Object catch (e) {
      _errorCode = 'OTP_REQUEST_FAILED';
      _errorDetail = e.toString();
      return false;
    } finally {
      _deleteBusy = false;
      notifyListeners();
    }
  }

  /// Verifies the fresh 6-digit code to obtain a recent access token and
  /// immediately completes `DELETE /api/v1/account`.
  Future<AccountDeleteOutcome> verifyDeleteReauthAndDelete({
    required String code,
    required LocalUserDatabase activeDb,
    String deviceName = 'Mobile',
    String platform = 'android',
  }) async {
    final email = _signedInEmail?.trim().toLowerCase();
    final trimmedCode = code.trim();
    if (!isAuthenticated || email == null || email.isEmpty) {
      return AccountDeleteOutcome.failed;
    }
    if (trimmedCode.length != 6) {
      _errorCode = 'INVALID_OTP';
      notifyListeners();
      return AccountDeleteOutcome.failed;
    }

    _deleteBusy = true;
    _clearError();
    notifyListeners();

    try {
      final effectiveDeviceId = (_deviceId != null && _deviceId!.isNotEmpty)
          ? _deviceId!
          : activeDb.getOrCreateDeviceId();
      await apiClient.verifyOtp(
        email: email,
        code: trimmedCode,
        deviceId: effectiveDeviceId,
        deviceName: deviceName,
        platform: platform,
      );
      await apiClient.deleteAccount();
      _completeAccountDeletion(fromRemoteError: false);
      return AccountDeleteOutcome.deleted;
    } on ReauthRequiredException {
      _deleteReauthRequired = true;
      return AccountDeleteOutcome.reauthRequired;
    } on DeviceRevokedException catch (e) {
      _handleDeviceRevoked(e.message);
      return AccountDeleteOutcome.failed;
    } on AccountDeletedException catch (e) {
      _completeAccountDeletion(fromRemoteError: true, detail: e.message);
      return AccountDeleteOutcome.deleted;
    } on AuthUnauthorizedException catch (e) {
      _errorCode = e.code;
      _errorDetail = e.message;
      return AccountDeleteOutcome.failed;
    } on Object catch (e) {
      _errorCode = 'ACCOUNT_DELETE_FAILED';
      _errorDetail = e.toString();
      return AccountDeleteOutcome.failed;
    } finally {
      _deleteBusy = false;
      notifyListeners();
    }
  }

  /// Cancels the inline 5-minute re-authentication step for account deletion.
  void cancelDeleteReauth() {
    _deleteReauthRequired = false;
    _deleteReauthOtpSent = false;
    _clearError();
    notifyListeners();
  }

  /// Signs out cleanly, clearing tokens and returning to Guest mode without
  /// deleting local user data.
  Future<void> signOut() async {
    _isBusy = true;
    _clearError();
    notifyListeners();

    try {
      await apiClient.logout();
    } finally {
      _mode = AccountSyncMode.guest;
      _userId = null;
      _signedInEmail = null;
      _otpRequested = false;
      _pendingEmail = null;
      _deviceRevoked = false;
      _devices = const [];
      _cloudShelf.clear();
      _exportRecord = null;
      _deleteReauthRequired = false;
      _deleteReauthOtpSent = false;
      _syncPhase = SyncStatusPhase.idle;
      _hasUnmigratedGuestData = false;
      _hasInterruptedMigrationRun = false;
      _migrationDeferredByUser = false;
      _isBusy = false;
      notifyListeners();
    }
  }

  void _completeAccountDeletion({
    required bool fromRemoteError,
    String? detail,
  }) {
    final deletedUserId = _userId;
    if (deletedUserId != null &&
        deletedUserId.isNotEmpty &&
        onAccountDeletedCleanup != null) {
      onAccountDeletedCleanup!(deletedUserId).catchError((_) {});
    }
    _mode = AccountSyncMode.guest;
    _userId = null;
    _signedInEmail = null;
    _otpRequested = false;
    _pendingEmail = null;
    _deviceRevoked = false;
    _devices = const [];
    _cloudShelf.clear();
    _exportRecord = null;
    _deleteReauthRequired = false;
    _deleteReauthOtpSent = false;
    _syncPhase = SyncStatusPhase.idle;
    _hasUnmigratedGuestData = false;
    _hasInterruptedMigrationRun = false;
    _migrationDeferredByUser = false;
    _accountDeleted = true;
    if (fromRemoteError) {
      _errorCode = 'ACCOUNT_DELETED';
      _errorDetail = detail;
    } else {
      _clearError();
    }
  }

  void _handleDeviceRevoked(String message) {
    _deviceRevoked = true;
    _syncPhase = SyncStatusPhase.deviceRevoked;
    _mode = AccountSyncMode.authenticatedLocalOnly;
    _errorCode = 'DEVICE_REVOKED';
    _errorDetail = message;
  }

  List<SyncOutboxItem> _collectOutboxItems(LocalUserDatabase db) {
    final items = <SyncOutboxItem>[];

    for (final b in db.listBookmarks(includeDeleted: true)) {
      if (b.syncState == 'synced' || b.syncState == 'paused_by_privacy') {
        continue;
      }
      items.add(
        SyncOutboxItem(
          changeId: _nextUuid(),
          entityType: 'bookmark',
          entityId: b.id,
          operation: b.deletedAt == null ? 'upsert' : 'delete',
          baseRevision: b.revision,
          payloadJson: jsonEncode({
            'book_id': b.bookId,
            'edition_id': b.editionId,
            'passage_id': b.passageId,
            'pdf_page_no': b.pdfPageNo,
            'volume': b.volume,
            'page': b.page,
            'label': b.label,
          }),
        ),
      );
    }

    for (final n in db.listNotes(includeDeleted: true)) {
      if (n.syncState == 'synced' || n.syncState == 'paused_by_privacy') {
        continue;
      }
      items.add(
        SyncOutboxItem(
          changeId: _nextUuid(),
          entityType: 'note',
          entityId: n.id,
          operation: n.deletedAt == null ? 'upsert' : 'delete',
          baseRevision: n.revision,
          payloadJson: jsonEncode({
            'book_id': n.bookId,
            'edition_id': n.editionId,
            'passage_id': n.passageId,
            'pdf_page_no': n.pdfPageNo,
            'body_markdown': n.bodyMarkdown,
            'conflict_of_id': n.conflictOfId,
            'updated_at': n.updatedAt,
          }),
        ),
      );
    }

    for (final h in db.listHighlights(includeDeleted: true)) {
      if (h.syncState == 'synced' || h.syncState == 'paused_by_privacy') {
        continue;
      }
      items.add(
        SyncOutboxItem(
          changeId: _nextUuid(),
          entityType: 'highlight',
          entityId: h.id,
          operation: h.deletedAt == null ? 'upsert' : 'delete',
          baseRevision: h.revision,
          payloadJson: jsonEncode({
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
          }),
        ),
      );
    }

    for (final s in db.listReadingSessions(includeDeleted: true)) {
      if (s.syncState == 'synced' || s.syncState == 'paused_by_privacy') {
        continue;
      }
      items.add(
        SyncOutboxItem(
          changeId: _nextUuid(),
          entityType: 'reading_session',
          entityId: s.id,
          operation: s.deletedAt == null ? 'upsert' : 'delete',
          baseRevision: s.revision,
          payloadJson: jsonEncode({
            'name': s.name,
            'tabs_json': s.tabsJson,
            'active_tab_idx': s.activeTabIndex,
            'is_autosave': s.isAutosave,
            'updated_at': s.updatedAt,
          }),
        ),
      );
    }

    return items;
  }

  void _markAckedRowsSynced(
    LocalUserDatabase db,
    List<SyncOutboxItem> outbox,
    Set<String> ackedIds,
    int revision,
  ) {
    final owner = _userId;
    for (final item in outbox) {
      if (!ackedIds.contains(item.changeId)) continue;
      if (item.operation == 'delete') continue;
      final payload = jsonDecode(item.payloadJson) as Map<String, dynamic>;
      _applyRemoteEntity(
        db: db,
        entityType: item.entityType,
        entityId: item.entityId,
        operation: 'upsert',
        revision: revision,
        payload: payload,
        ownerOverride: owner,
      );
    }
  }

  void _persistConflictCopies(
    LocalUserDatabase db,
    List<ConflictCopyRecord> copies,
  ) {
    final now = _nowIso();
    for (final copy in copies) {
      if (normalizeSyncEntityType(copy.entityType) != 'note') continue;
      try {
        final payload =
            jsonDecode(copy.localPayloadJson) as Map<String, dynamic>;
        db.upsertNote(
          NoteRow(
            id: copy.newId,
            ownerUserId: _userId,
            bookId: payload['book_id'] as String? ?? 'unknown',
            editionId: payload['edition_id'] as String? ?? 'ed-1',
            passageId: payload['passage_id'] as String?,
            pdfPageNo: (payload['pdf_page_no'] as num?)?.toInt(),
            bodyMarkdown: payload['body_markdown'] as String? ?? '',
            conflictOfId: copy.conflictOfId,
            revision: 0,
            updatedAt: now,
            syncState: 'conflict',
          ),
        );
      } on Object {
        // Ignore malformed conflict payloads without crashing sync.
      }
    }
  }

  void _applyRemoteEntity({
    required LocalUserDatabase db,
    required String entityType,
    required String entityId,
    required String operation,
    required int revision,
    required Map<String, dynamic> payload,
    String? ownerOverride,
  }) {
    final normalized = normalizeSyncEntityType(entityType);
    final owner = ownerOverride ?? _userId;
    final now = _nowIso();

    if (normalized == 'library_item') {
      final bookId = (payload['book_id'] as String?)?.trim();
      final effectiveBookId =
          (bookId != null && bookId.isNotEmpty) ? bookId : entityId;
      final editionId = (payload['edition_id'] as String?)?.trim();
      final effectiveEditionId =
          (editionId != null && editionId.isNotEmpty) ? editionId : 'ed-1';
      final key = '$effectiveBookId::$effectiveEditionId';

      if (operation == 'delete' || payload['deleted_at'] != null) {
        _cloudShelf.remove(key);
        return;
      }

      final rawFmt = (payload['preferred_format'] as String?) ?? 'unicode';
      final preferredFormat =
          (rawFmt == 'pdf' || rawFmt == 'both') ? rawFmt : 'unicode';
      _cloudShelf[key] = CloudShelfItem(
        bookId: effectiveBookId,
        editionId: effectiveEditionId,
        title: payload['title'] as String?,
        preferredFormat: preferredFormat,
        addedAt: payload['added_at'] as String?,
        compressedBytes:
            (payload['compressed_bytes'] as num?)?.toInt() ?? 0,
        uncompressedBytes:
            (payload['uncompressed_bytes'] as num?)?.toInt() ?? 0,
        isUnicode: (payload['is_unicode'] as bool?) ?? (preferredFormat != 'pdf'),
        revision: revision,
      );
      return;
    }

    if (operation == 'delete') {
      switch (normalized) {
        case 'bookmark':
          db.removeBookmark(entityId);
        case 'note':
          db.removeNote(entityId);
        case 'highlight':
          db.removeHighlight(entityId);
        case 'reading_session':
          db.removeReadingSession(entityId);
      }
      return;
    }

    switch (normalized) {
      case 'bookmark':
        final bookId = payload['book_id'] as String?;
        if (bookId == null || bookId.isEmpty) return;
        db.addBookmark(
          BookmarkRow(
            id: entityId,
            ownerUserId: owner,
            bookId: bookId,
            editionId: payload['edition_id'] as String? ?? 'ed-1',
            passageId: payload['passage_id'] as String?,
            pdfPageNo: (payload['pdf_page_no'] as num?)?.toInt(),
            volume: (payload['volume'] as num?)?.toInt() ?? 1,
            page: (payload['page'] as num?)?.toInt() ?? 1,
            label: payload['label'] as String?,
            revision: revision,
            syncState: 'synced',
          ),
        );
      case 'note':
        final bookId = payload['book_id'] as String?;
        final body = payload['body_markdown'] as String?;
        if (bookId == null || body == null) return;
        db.upsertNote(
          NoteRow(
            id: entityId,
            ownerUserId: owner,
            bookId: bookId,
            editionId: payload['edition_id'] as String? ?? 'ed-1',
            passageId: payload['passage_id'] as String?,
            pdfPageNo: (payload['pdf_page_no'] as num?)?.toInt(),
            bodyMarkdown: body,
            conflictOfId: payload['conflict_of_id'] as String?,
            revision: revision,
            updatedAt: payload['updated_at'] as String? ?? now,
            syncState: 'synced',
          ),
        );
      case 'highlight':
        final bookId = payload['book_id'] as String?;
        final anchorType = payload['anchor_type'] as String?;
        if (bookId == null || anchorType == null) return;
        try {
          db.upsertHighlight(
            HighlightRow(
              id: entityId,
              ownerUserId: owner,
              bookId: bookId,
              editionId: payload['edition_id'] as String? ?? 'ed-1',
              anchorType: anchorType,
              passageId: payload['passage_id'] as String?,
              charStart: (payload['char_start'] as num?)?.toInt(),
              charEnd: (payload['char_end'] as num?)?.toInt(),
              pdfPageNo: (payload['pdf_page_no'] as num?)?.toInt(),
              pdfRectsNormJson: payload['pdf_rects_norm_json'] as String?,
              color: payload['color'] as String? ?? '#FFFF00',
              revision: revision,
              updatedAt: payload['updated_at'] as String? ?? now,
              syncState: 'synced',
            ),
          );
        } on ArgumentError {
          // Skip invalid highlight anchor safely.
        }
      case 'reading_session':
        final name = payload['name'] as String?;
        final tabsJson = payload['tabs_json'] as String?;
        if (name == null || tabsJson == null) return;
        try {
          db.upsertReadingSession(
            ReadingSessionRow(
              id: entityId,
              ownerUserId: owner,
              name: name,
              tabsJson: tabsJson,
              activeTabIndex: (payload['active_tab_idx'] as num?)?.toInt() ?? 0,
              isAutosave: (payload['is_autosave'] as bool?) ?? false,
              revision: revision,
              updatedAt: payload['updated_at'] as String? ?? now,
              syncState: 'synced',
            ),
          );
        } on ArgumentError {
          // Skip invalid session payload safely.
        }
    }
  }
}
