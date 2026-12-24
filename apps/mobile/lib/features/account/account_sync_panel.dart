import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/i18n/app_localizations.dart';
import 'package:maktabatul_kabeer/core/migration/guest_migration_executor.dart';
import 'package:maktabatul_kabeer/core/storage/local_user_db.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/features/account/account_lifecycle_strings.dart';
import 'package:maktabatul_kabeer/features/account/account_sync_controller.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_panel.dart';

/// Urdu-first RTL Account, Sync (`push`/`pull`/`410`), Cloud Shelf (`میری الماری`),
/// Devices, Gate 1 Guest-to-Account Migration, Account Data Export, and
/// Permanent Account Deletion UI panel.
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
  final TextEditingController _deleteReauthOtpController =
      TextEditingController();
  bool _showSignInForm = false;
  bool _deleteConfirmed = false;
  bool _exportLinkCopied = false;

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    _deleteReauthOtpController.dispose();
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
    final lifecycle = AccountLifecycleStrings(localeCode);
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
            if (ctrl.accountDeleted)
              Container(
                key: const Key('account_deleted_banner'),
                width: double.infinity,
                padding: const EdgeInsetsDirectional.all(12),
                margin: const EdgeInsetsDirectional.only(bottom: 12),
                decoration: BoxDecoration(
                  color: palette.footnoteBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lifecycle.accountDeletedTitle,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(lifecycle.accountDeletedMessage),
                    const SizedBox(height: 6),
                    TextButton(
                      key: const Key('dismiss_account_deleted_button'),
                      onPressed: ctrl.dismissAccountDeletedNotice,
                      child: Text(lifecycle.dismissLabel),
                    ),
                  ],
                ),
              ),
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
              if (!ctrl.deviceRevoked) ...[
                const SizedBox(height: 12),
                CloudShelfPanel(items: ctrl.cloudShelf),
              ],
              const SizedBox(height: 12),
              _buildDevicesCard(context, ctrl, l10n, palette),
              const SizedBox(height: 12),
              _buildDataExportCard(context, ctrl, lifecycle, palette),
              const SizedBox(height: 12),
              _buildDeleteAccountCard(context, ctrl, l10n, lifecycle, palette),
            ],
            if (ctrl.errorCode != null &&
                !ctrl.deviceRevoked &&
                !ctrl.accountDeleted) ...[
              const SizedBox(height: 8),
              Text(
                _localizedError(ctrl.errorCode!, l10n, lifecycle),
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

  Widget _buildDataExportCard(
    BuildContext context,
    AccountSyncController ctrl,
    AccountLifecycleStrings lifecycle,
    ThemePaletteTokens palette,
  ) {
    final record = ctrl.exportRecord;
    final hasDownloadUrl =
        record != null &&
        record.status == 'ready' &&
        record.downloadUrl != null &&
        record.downloadUrl!.isNotEmpty;

    return Card(
      key: const Key('account_export_card'),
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
              lifecycle.exportTitle,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              lifecycle.exportDescription,
              style: TextStyle(color: palette.textSecondary),
            ),
            if (record != null) ...[
              const SizedBox(height: 8),
              Text(
                lifecycle.exportStatusLabel(record.status),
                key: const Key('account_export_status_text'),
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              if (hasDownloadUrl) ...[
                const SizedBox(height: 6),
                Text(lifecycle.exportDownloadReadyLabel),
                const SizedBox(height: 4),
                Text(
                  bidiIsolate(record.downloadUrl!),
                  key: const Key('account_export_download_url'),
                  style: TextStyle(color: palette.accent),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  key: const Key('account_export_copy_link_button'),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: record.downloadUrl!),
                    );
                    if (mounted) {
                      setState(() => _exportLinkCopied = true);
                    }
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(
                    _exportLinkCopied
                        ? lifecycle.exportLinkCopiedMessage
                        : lifecycle.exportCopyLinkLabel,
                  ),
                ),
              ],
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('account_export_request_button'),
                  onPressed: ctrl.exportBusy || ctrl.deviceRevoked
                      ? null
                      : () async {
                          setState(() => _exportLinkCopied = false);
                          await ctrl.requestDataExport();
                        },
                  child: Text(lifecycle.exportRequestLabel),
                ),
                if (record != null)
                  TextButton(
                    key: const Key('account_export_refresh_button'),
                    onPressed: ctrl.exportBusy || ctrl.deviceRevoked
                        ? null
                        : () async {
                            setState(() => _exportLinkCopied = false);
                            await ctrl.refreshDataExportStatus();
                          },
                    child: Text(lifecycle.exportRefreshLabel),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeleteAccountCard(
    BuildContext context,
    AccountSyncController ctrl,
    AppLocalizations l10n,
    AccountLifecycleStrings lifecycle,
    ThemePaletteTokens palette,
  ) {
    final errorColor = Theme.of(context).colorScheme.error;
    final controlsDisabled = ctrl.deleteBusy || ctrl.isBusy || ctrl.deviceRevoked;

    return Card(
      key: const Key('account_delete_card'),
      color: palette.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: errorColor.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              lifecycle.deleteTitle,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: errorColor,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              lifecycle.deleteDisclosure,
              key: const Key('account_delete_disclosure'),
              style: TextStyle(color: palette.textSecondary),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              key: const Key('account_delete_confirm_checkbox'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _deleteConfirmed,
              onChanged: controlsDisabled
                  ? null
                  : (checked) => setState(() {
                      _deleteConfirmed = checked ?? false;
                    }),
              title: Text(lifecycle.deleteConfirmCheckboxLabel),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('account_delete_button'),
              style: FilledButton.styleFrom(backgroundColor: errorColor),
              onPressed: (!_deleteConfirmed || controlsDisabled)
                  ? null
                  : () async {
                      final outcome = await ctrl.deleteAccount();
                      if (outcome == AccountDeleteOutcome.deleted && mounted) {
                        _deleteReauthOtpController.clear();
                        setState(() => _deleteConfirmed = false);
                      }
                    },
              child: Text(lifecycle.deleteActionLabel),
            ),
            if (ctrl.deleteReauthRequired) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('account_delete_reauth_box'),
                width: double.infinity,
                padding: const EdgeInsetsDirectional.all(12),
                decoration: BoxDecoration(
                  color: errorColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: errorColor.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(lifecycle.deleteReauthPrompt),
                    const SizedBox(height: 10),
                    if (!ctrl.deleteReauthOtpSent)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            key: const Key(
                              'account_delete_send_reauth_otp_button',
                            ),
                            onPressed: controlsDisabled
                                ? null
                                : () => ctrl.requestDeleteReauthCode(
                                    locale: l10n.localeCode,
                                  ),
                            child: Text(lifecycle.deleteReauthSendCodeLabel),
                          ),
                          TextButton(
                            key: const Key(
                              'account_delete_cancel_reauth_button',
                            ),
                            onPressed: controlsDisabled
                                ? null
                                : () {
                                    _deleteReauthOtpController.clear();
                                    ctrl.cancelDeleteReauth();
                                  },
                            child: Text(l10n.cancelLabel),
                          ),
                        ],
                      )
                    else ...[
                      TextField(
                        key: const Key('account_delete_reauth_otp_field'),
                        controller: _deleteReauthOtpController,
                        enabled: !controlsDisabled,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: InputDecoration(
                          labelText: lifecycle.deleteReauthCodeLabel,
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
                            key: const Key(
                              'account_delete_confirm_reauth_button',
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: errorColor,
                            ),
                            onPressed: controlsDisabled
                                ? null
                                : () async {
                                    final outcome = await ctrl
                                        .verifyDeleteReauthAndDelete(
                                          code: _deleteReauthOtpController.text,
                                          activeDb: widget.database,
                                        );
                                    if (outcome ==
                                            AccountDeleteOutcome.deleted &&
                                        mounted) {
                                      _deleteReauthOtpController.clear();
                                      setState(() => _deleteConfirmed = false);
                                    }
                                  },
                            child: Text(lifecycle.deleteReauthConfirmLabel),
                          ),
                          TextButton(
                            key: const Key(
                              'account_delete_cancel_reauth_button',
                            ),
                            onPressed: controlsDisabled
                                ? null
                                : () {
                                    _deleteReauthOtpController.clear();
                                    ctrl.cancelDeleteReauth();
                                  },
                            child: Text(l10n.cancelLabel),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _localizedError(
    String code,
    AppLocalizations l10n,
    AccountLifecycleStrings lifecycle,
  ) {
    return switch (code) {
      'INVALID_EMAIL' => l10n.invalidEmailMessage,
      'INVALID_OTP' => l10n.invalidOtpMessage,
      'RATE_LIMITED' => l10n.rateLimitedMessage,
      'SYNC_PAUSED_LOCAL_ONLY' => l10n.syncPausedLocalOnlyMessage,
      'DEVICE_REVOKED' => l10n.deviceRevokedMessage,
      'EXPORT_FAILED' => lifecycle.exportFailedMessage,
      'ACCOUNT_DELETE_FAILED' => lifecycle.deleteFailedMessage,
      'ACCOUNT_DELETED' => lifecycle.accountDeletedMessage,
      _ => l10n.syncFailedMessage,
    };
  }
}
