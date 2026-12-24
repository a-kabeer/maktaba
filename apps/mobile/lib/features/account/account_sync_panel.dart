import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_executor.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/features/account/account_sync_controller.dart';

/// Urdu-first RTL Account, Sync (`push`/`pull`/`410`), Devices, and Gate 1
/// Guest-to-Account Migration UI panel (`Wave 2 Step 1`).
class AccountSyncPanel extends ConsumerStatefulWidget {
  const AccountSyncPanel({
    super.key,
    required this.database,
  });

  final LocalUserDatabase database;

  @override
  ConsumerState<AccountSyncPanel> createState() => _AccountSyncPanelState();
}

class _AccountSyncPanelState extends ConsumerState<AccountSyncPanel> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  bool _showSignInForm = false;

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  String _signInActionLabel(AppLocalizations l10n) {
    return switch (l10n.localeCode) {
      'ur' => 'ای میل سے داخل ہوں',
      'ar' => 'تسجيل الدخول بالبريد الإلكتروني',
      _ => 'Sign in with email',
    };
  }

  String _syncStatusText(
    AccountSyncController ctrl,
    AppLocalizations l10n,
    CitationNumeralStyle numeralStyle,
  ) {
    return switch (ctrl.syncPhase) {
      SyncStatusPhase.idle => l10n.syncReadyMessage,
      SyncStatusPhase.pushing => l10n.syncPushingMessage,
      SyncStatusPhase.pulling => l10n.syncPullingMessage,
      SyncStatusPhase.resyncingSnapshot => l10n.syncSnapshotRecoveryMessage,
      SyncStatusPhase.synced => l10n.syncCompletedMessage(
        ctrl.lastSyncedRevision,
        numeralStyle: numeralStyle,
      ),
      SyncStatusPhase.conflictSaved => l10n.syncConflictMessage,
      SyncStatusPhase.deviceRevoked => l10n.deviceRevokedMessage,
      SyncStatusPhase.error => l10n.syncFailedMessage,
    };
  }

  String _modeLabel(AccountSyncMode mode, AppLocalizations l10n) {
    return switch (mode) {
      AccountSyncMode.guest => l10n.guestModeBadge,
      AccountSyncMode.authenticatedLocalOnly => l10n.localOnlyAccountBadge,
      AccountSyncMode.authenticatedSynced => l10n.syncedAccountBadge,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = ref.watch(accountSyncControllerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final numeralStyle = ref.watch(numeralStyleProvider);
    final l10n = AppLocalizations(localeCode);
    final palette = AppThemeEngine.paletteFor(themeMode);

    return ListenableBuilder(
      listenable: ctrl,
      builder: (context, _) {
        return Column(
          key: const Key('account_sync_panel'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.accountAndSyncTitle,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Chip(
                  key: const Key('account_mode_badge'),
                  label: Text(_modeLabel(ctrl.mode, l10n)),
                  backgroundColor: palette.accent.withValues(alpha: 0.12),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (ctrl.deviceRevoked)
              Container(
                key: const Key('device_revoked_banner'),
                width: double.infinity,
                padding: const EdgeInsetsDirectional.all(12),
                margin: const EdgeInsetsDirectional.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.error.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.deviceRevokedTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(l10n.deviceRevokedMessage),
                  ],
                ),
              ),
            if (!ctrl.isAuthenticated) ...[
              _buildSignInCard(context, ctrl, l10n, palette),
            ] else ...[
              if (ctrl.shouldShowMigrationCard) ...[
                _buildGate1MigrationCard(
                  context,
                  ctrl,
                  l10n,
                  palette,
                  numeralStyle,
                ),
                const SizedBox(height: 12),
              ],
              _buildSignedInSyncCard(
                context,
                ctrl,
                l10n,
                palette,
                numeralStyle,
              ),
              const SizedBox(height: 12),
              _buildDevicesCard(context, ctrl, l10n, palette),
            ],
            if (ctrl.errorCode != null && !ctrl.deviceRevoked) ...[
              const SizedBox(height: 8),
              Text(
                _localizedError(ctrl.errorCode!, l10n),
                key: const Key('account_sync_error_text'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildSignInCard(
    BuildContext context,
    AccountSyncController ctrl,
    AppLocalizations l10n,
    ThemePaletteTokens palette,
  ) {
    final formVisible = _showSignInForm || ctrl.otpRequested;
    return Card(
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.textSecondary.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.signInDescription,
              style: TextStyle(color: palette.textSecondary),
            ),
            const SizedBox(height: 10),
            if (!formVisible)
              OutlinedButton(
                key: const Key('auth_open_sign_in_button'),
                onPressed: ctrl.isBusy
                    ? null
                    : () => setState(() => _showSignInForm = true),
                child: Text(_signInActionLabel(l10n)),
              )
            else ...[
              TextField(
                key: const Key('auth_email_field'),
                controller: _emailController,
                enabled: !ctrl.isBusy && !ctrl.otpRequested,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: l10n.emailLabel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              if (ctrl.otpRequested) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('auth_otp_field'),
                  controller: _otpController,
                  enabled: !ctrl.isBusy,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: l10n.otpCodeLabel,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('auth_verify_otp_button'),
                      onPressed: ctrl.isBusy
                          ? null
                          : () async {
                              final ok = await ctrl.verifyOtp(
                                email:
                                    ctrl.pendingEmail ?? _emailController.text,
                                code: _otpController.text,
                                guestDb: widget.database,
                              );
                              if (ok && mounted) {
                                _otpController.clear();
                                setState(() => _showSignInForm = false);
                              }
                            },
                      child: Text(l10n.verifyCodeLabel),
                    ),
                    TextButton(
                      key: const Key('auth_cancel_otp_button'),
                      onPressed: ctrl.isBusy
                          ? null
                          : () {
                              _otpController.clear();
                              ctrl.cancelOtpEntry();
                              setState(() => _showSignInForm = false);
                            },
                      child: Text(l10n.cancelLabel),
                    ),
                  ],
                ),
              ] else ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      key: const Key('auth_send_otp_button'),
                      onPressed: ctrl.isBusy
                          ? null
                          : () async {
                              await ctrl.requestOtp(
                                email: _emailController.text,
                                locale: l10n.localeCode,
                              );
                            },
                      child: Text(l10n.sendVerificationCodeLabel),
                    ),
                    TextButton(
                      key: const Key('auth_collapse_sign_in_button'),
                      onPressed: ctrl.isBusy
                          ? null
                          : () => setState(() => _showSignInForm = false),
                      child: Text(l10n.cancelLabel),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildGate1MigrationCard(
    BuildContext context,
    AccountSyncController ctrl,
    AppLocalizations l10n,
    ThemePaletteTokens palette,
    CitationNumeralStyle numeralStyle,
  ) {
    return Card(
      key: const Key('gate1_migration_card'),
      color: palette.footnoteBg,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.accent.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ctrl.hasInterruptedMigrationRun
                  ? l10n.resumeGuestMigrationTitle
                  : l10n.guestMigrationTitle,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              ctrl.hasInterruptedMigrationRun
                  ? l10n.resumeGuestMigrationDescription
                  : l10n.guestMigrationDescription(
                      ctrl.guestItemCount,
                      numeralStyle: numeralStyle,
                    ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: const Key('gate1_migrate_button'),
                  onPressed: ctrl.isBusy
                      ? null
                      : () async {
                          await ctrl.runOrResumeGuestMigration();
                          if (mounted) {
                            ref.read(localDataRevisionProvider.notifier).state++;
                          }
                        },
                  child: Text(
                    ctrl.hasInterruptedMigrationRun
                        ? l10n.resumeMigrationActionLabel
                        : l10n.migrateGuestDataActionLabel,
                  ),
                ),
                OutlinedButton(
                  key: const Key('gate1_keep_local_button'),
                  onPressed: ctrl.isBusy
                      ? null
                      : ctrl.keepLocalOnlyWithoutMigration,
                  child: Text(l10n.keepLocalOnlyActionLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignedInSyncCard(
    BuildContext context,
    AccountSyncController ctrl,
    AppLocalizations l10n,
    ThemePaletteTokens palette,
    CitationNumeralStyle numeralStyle,
  ) {
    return Card(
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.textSecondary.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (ctrl.signedInEmail != null)
              Text(
                bidiIsolate(ctrl.signedInEmail!),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            const SizedBox(height: 6),
            Text(
              _syncStatusText(ctrl, l10n, numeralStyle),
              key: const Key('sync_status_text'),
              style: TextStyle(color: palette.textSecondary),
            ),
            if (ctrl.lastMigrationResult != null &&
                ctrl.lastMigrationResult!.guestDbFinalized) ...[
              const SizedBox(height: 6),
              Text(
                l10n.migrationCompletedMessage(
                  ctrl.lastMigrationResult!.ackedRows,
                  numeralStyle: numeralStyle,
                ),
                key: const Key('gate1_migration_done_text'),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('sync_now_button'),
                  onPressed:
                      ctrl.isBusy ||
                          ctrl.deviceRevoked ||
                          ctrl.mode != AccountSyncMode.authenticatedSynced
                      ? null
                      : () async {
                          await ctrl.syncNow(activeDb: widget.database);
                          if (mounted) {
                            ref.read(localDataRevisionProvider.notifier).state++;
                          }
                        },
                  icon: const Icon(Icons.sync),
                  label: Text(l10n.syncNowLabel),
                ),
                if (ctrl.mode == AccountSyncMode.authenticatedLocalOnly &&
                    !ctrl.deviceRevoked &&
                    (ctrl.hasUnmigratedGuestData ||
                        ctrl.hasInterruptedMigrationRun))
                  OutlinedButton(
                    key: const Key('reopen_migration_button'),
                    onPressed: ctrl.isBusy ? null : ctrl.promptMigrationAgain,
                    child: Text(l10n.migrateGuestDataActionLabel),
                  ),
                TextButton(
                  key: const Key('auth_sign_out_button'),
                  onPressed: ctrl.isBusy ? null : ctrl.signOut,
                  child: Text(l10n.signOutLabel),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDevicesCard(
    BuildContext context,
    AccountSyncController ctrl,
    AppLocalizations l10n,
    ThemePaletteTokens palette,
  ) {
    return Card(
      key: const Key('devices_card'),
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: palette.textSecondary.withValues(alpha: 0.2)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.connectedDevicesTitle,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  key: const Key('refresh_devices_button'),
                  tooltip: l10n.refreshStatusLabel,
                  constraints: const BoxConstraints(
                    minWidth: AppThemeTokens.minTouchTargetPx,
                    minHeight: AppThemeTokens.minTouchTargetPx,
                  ),
                  icon: const Icon(Icons.refresh),
                  onPressed: ctrl.isBusy || ctrl.deviceRevoked
                      ? null
                      : ctrl.refreshDevices,
                ),
              ],
            ),
            if (ctrl.devices.isEmpty)
              Text(
                l10n.emptyDevicesMessage,
                style: TextStyle(color: palette.textSecondary),
              )
            else
              for (final device in ctrl.devices)
                ListTile(
                  key: Key('device_tile_${device.deviceId}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(bidiIsolate(device.deviceName)),
                  subtitle: Text(
                    device.isCurrent
                        ? l10n.currentDeviceLabel
                        : device.isRevoked
                        ? l10n.revokedDeviceLabel
                        : device.platform,
                  ),
                  trailing: (!device.isCurrent && !device.isRevoked)
                      ? TextButton(
                          key: Key('revoke_device_${device.deviceId}'),
                          onPressed: ctrl.isBusy || ctrl.deviceRevoked
                              ? null
                              : () => ctrl.revokeDevice(device.deviceId),
                          child: Text(l10n.revokeDeviceLabel),
                        )
                      : null,
                ),
          ],
        ),
      ),
    );
  }

  String _localizedError(String code, AppLocalizations l10n) {
    return switch (code) {
      'INVALID_EMAIL' => l10n.invalidEmailMessage,
      'INVALID_OTP' => l10n.invalidOtpMessage,
      'RATE_LIMITED' => l10n.rateLimitedMessage,
      'SYNC_PAUSED_LOCAL_ONLY' => l10n.syncPausedLocalOnlyMessage,
      'DEVICE_REVOKED' => l10n.deviceRevokedMessage,
      _ => l10n.syncFailedMessage,
    };
  }
}
