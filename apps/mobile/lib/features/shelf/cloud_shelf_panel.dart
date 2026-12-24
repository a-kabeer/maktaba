import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maktabatul_kabeer/app/app_providers.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_restore_controller.dart';
import 'package:maktabatul_kabeer/features/shelf/cloud_shelf_strings.dart';

/// Urdu-first RTL Cloud Shelf (`میری الماری`) & Selective/Smart Restore card
/// with concurrency-aware (`K = 2`) disk guard.
class CloudShelfPanel extends ConsumerStatefulWidget {
  const CloudShelfPanel({
    super.key,
    required this.items,
    this.restoreController,
    this.availableFreeDiskBytes = 2 * 1024 * 1024 * 1024,
  });

  final List<CloudShelfItem> items;
  final CloudShelfRestoreController? restoreController;
  final int availableFreeDiskBytes;

  @override
  ConsumerState<CloudShelfPanel> createState() => _CloudShelfPanelState();
}

class _CloudShelfPanelState extends ConsumerState<CloudShelfPanel> {
  CloudShelfRestoreController? _ownedController;

  CloudShelfRestoreController get _controller =>
      widget.restoreController ?? _ownedController!;

  @override
  void initState() {
    super.initState();
    if (widget.restoreController == null) {
      _ownedController = CloudShelfRestoreController(
        availableFreeDiskBytes: widget.availableFreeDiskBytes,
      );
    }
    _controller.syncShelfItems(widget.items, notify: false);
  }

  @override
  void didUpdateWidget(covariant CloudShelfPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.restoreController == null && _ownedController == null) {
      _ownedController = CloudShelfRestoreController(
        availableFreeDiskBytes: widget.availableFreeDiskBytes,
      );
    }
    _controller.syncShelfItems(widget.items, notify: false);
  }

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  String _statusLabel(
    ShelfItemRestoreState state,
    CloudShelfStrings strings,
  ) {
    return switch (state) {
      ShelfItemRestoreState.installed => strings.installedBadge,
      ShelfItemRestoreState.queued ||
      ShelfItemRestoreState.restoring => strings.restoringBadge,
      ShelfItemRestoreState.failed => strings.failedBadge,
      ShelfItemRestoreState.cloudOnly => strings.cloudOnlyBadge,
    };
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final localeCode = ref.watch(localeCodeProvider);
    final strings = CloudShelfStrings(localeCode);
    final palette = AppThemeEngine.paletteFor(themeMode);
    final errorColor = Theme.of(context).colorScheme.error;

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final hasSelection = _controller.selectedKeys.isNotEmpty;
        final diskOk = _controller.hasEnoughDiskSpace;
        final showLowSpaceWarning =
            !diskOk || _controller.blockedByDiskGuard;

        return Card(
          key: const Key('cloud_shelf_card'),
          color: palette.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: palette.textSecondary.withValues(alpha: 0.2),
            ),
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
                        strings.shelfTitle,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Chip(
                      key: const Key('cloud_shelf_count_chip'),
                      label: Text(
                        '${_controller.installedCount}/${_controller.items.length}',
                      ),
                      backgroundColor: palette.accent.withValues(alpha: 0.12),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  strings.shelfSubtitle,
                  style: TextStyle(color: palette.textSecondary),
                ),
                const SizedBox(height: 10),
                if (_controller.items.isEmpty)
                  Text(
                    strings.emptyShelfMessage,
                    key: const Key('cloud_shelf_empty_text'),
                    style: TextStyle(color: palette.textSecondary),
                  )
                else ...[
                  for (final item in _controller.items)
                    _buildShelfItemRow(
                      item: item,
                      strings: strings,
                      palette: palette,
                    ),
                  const SizedBox(height: 10),
                  if (hasSelection)
                    Container(
                      key: const Key('cloud_shelf_disk_guard_banner'),
                      width: double.infinity,
                      padding: const EdgeInsetsDirectional.all(10),
                      margin: const EdgeInsetsDirectional.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: showLowSpaceWarning
                            ? errorColor.withValues(alpha: 0.10)
                            : palette.footnoteBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: showLowSpaceWarning
                              ? errorColor
                              : palette.accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.diskGuardSummary(
                              requiredLabel: formatStorageSize(
                                _controller.requiredFreeDiskBytes,
                              ),
                              availableLabel: formatStorageSize(
                                _controller.availableFreeDiskBytes,
                              ),
                            ),
                            key: const Key('cloud_shelf_disk_summary_text'),
                          ),
                          if (showLowSpaceWarning) ...[
                            const SizedBox(height: 4),
                            Text(
                              strings.diskGuardInsufficientMessage,
                              key: const Key('cloud_shelf_low_space_warning'),
                              style: TextStyle(color: errorColor),
                            ),
                          ],
                        ],
                      ),
                    )
                  else if (_controller.blockedByDiskGuard)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 10),
                      child: Text(
                        strings.diskGuardInsufficientMessage,
                        key: const Key('cloud_shelf_low_space_warning'),
                        style: TextStyle(color: errorColor),
                      ),
                    ),
                  if (_controller.lastSmartSkippedCount > 0 && hasSelection)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 8),
                      child: Text(
                        strings.smartRestoreTrimmedMessage(
                          selectedCount: _controller.selectedKeys.length,
                          skippedCount: _controller.lastSmartSkippedCount,
                        ),
                        key: const Key('cloud_shelf_smart_trimmed_text'),
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ),
                  if (_controller.lastRestoredCount > 0 &&
                      !_controller.isRestoring)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 8),
                      child: Text(
                        strings.restoreCompletedMessage(
                          _controller.lastRestoredCount,
                        ),
                        key: const Key('cloud_shelf_restore_done_text'),
                        style: TextStyle(color: palette.accent),
                      ),
                    ),
                  if (_controller.lastRestoreCancelled &&
                      !_controller.isRestoring)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(bottom: 8),
                      child: Text(
                        strings.restoreCancelledMessage,
                        key: const Key('cloud_shelf_restore_cancelled_text'),
                        style: TextStyle(color: palette.textSecondary),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        key: const Key('cloud_shelf_smart_select_button'),
                        onPressed:
                            _controller.isRestoring ||
                                _controller.missingItems.isEmpty
                            ? null
                            : () => _controller.planSmartRestore(),
                        child: Text(strings.smartRestoreLabel),
                      ),
                      if (_controller.missingItems.isNotEmpty)
                        TextButton(
                          key: const Key('cloud_shelf_select_all_button'),
                          onPressed: _controller.isRestoring
                              ? null
                              : _controller.selectAllMissing,
                          child: Text(strings.selectAllMissingLabel),
                        ),
                      if (hasSelection)
                        TextButton(
                          key: const Key('cloud_shelf_clear_selection_button'),
                          onPressed: _controller.isRestoring
                              ? null
                              : _controller.clearSelection,
                          child: Text(strings.clearSelectionLabel),
                        ),
                      if (!_controller.isRestoring)
                        FilledButton(
                          key: const Key('cloud_shelf_restore_button'),
                          onPressed: (!hasSelection || !diskOk)
                              ? null
                              : () {
                                  _controller.restoreSelected();
                                },
                          child: Text(strings.restoreSelectedLabel),
                        )
                      else
                        OutlinedButton(
                          key: const Key('cloud_shelf_cancel_restore_button'),
                          onPressed: _controller.cancelRestore,
                          child: Text(strings.cancelRestoreLabel),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildShelfItemRow({
    required CloudShelfItem item,
    required CloudShelfStrings strings,
    required ThemePaletteTokens palette,
  }) {
    final itemState = _controller.stateFor(item.key);
    final isInstalled = itemState == ShelfItemRestoreState.installed;
    final isSelected = _controller.selectedKeys.contains(item.key);
    final sizeBytes = item.uncompressedBytes > 0
        ? item.uncompressedBytes
        : item.compressedBytes;

    return CheckboxListTile(
      key: Key('cloud_shelf_item_${item.bookId}'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: isInstalled || isSelected,
      onChanged: (isInstalled || _controller.isRestoring)
          ? null
          : (_) => _controller.toggleSelection(item.key),
      title: Text('\u2068${item.displayTitle}\u2069'),
      subtitle: Text(
        sizeBytes > 0
            ? '${_statusLabel(itemState, strings)} • ${formatStorageSize(sizeBytes)}'
            : _statusLabel(itemState, strings),
        style: TextStyle(color: palette.textSecondary),
      ),
    );
  }
}
