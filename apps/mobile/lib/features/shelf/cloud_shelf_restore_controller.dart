import 'package:flutter/foundation.dart';
import 'package:maktabatul_kabeer/core/downloads/resumable_installer.dart';

/// A book recorded in the user's synced Cloud Shelf (`میری الماری` / `library_item`).
class CloudShelfItem {
  const CloudShelfItem({
    required this.bookId,
    this.editionId = 'ed-1',
    this.title,
    this.preferredFormat = 'unicode',
    this.addedAt,
    this.compressedBytes = 0,
    this.uncompressedBytes = 0,
    this.isUnicode = true,
    this.revision = 0,
  });

  final String bookId;
  final String editionId;
  final String? title;
  final String preferredFormat; // 'unicode' | 'pdf' | 'both'
  final String? addedAt;
  final int compressedBytes;
  final int uncompressedBytes;
  final bool isUnicode;
  final int revision;

  String get key => '$bookId::$editionId';
  String get displayTitle =>
      (title != null && title!.trim().isNotEmpty) ? title!.trim() : bookId;

  RestoreArtifactSize toRestoreArtifactSize() {
    return RestoreArtifactSize(
      compressedBytes: compressedBytes,
      uncompressedBytes: uncompressedBytes,
      isUnicode: isUnicode && preferredFormat != 'pdf',
    );
  }
}

/// Per-book restore progress state in the Cloud Shelf UI.
enum ShelfItemRestoreState {
  cloudOnly,
  queued,
  restoring,
  installed,
  failed,
}

/// Result of a Smart Restore space-fitting calculation.
class SmartRestorePlan {
  const SmartRestorePlan({
    required this.selectedKeys,
    required this.skippedForSpaceKeys,
    required this.requiredFreeBytes,
    required this.availableFreeBytes,
  });

  final List<String> selectedKeys;
  final List<String> skippedForSpaceKeys;
  final int requiredFreeBytes;
  final int availableFreeBytes;

  bool get fitsDiskGuard => availableFreeBytes >= requiredFreeBytes;
}

/// Callback that restores (downloads + verifies + indexes) a single [CloudShelfItem].
typedef ShelfBookRestoreExecutor = Future<bool> Function(CloudShelfItem item);

/// Coordinates Mobile Cloud Shelf (`میری الماری`) selective & smart restore
/// with the canonical concurrency-aware disk guard (`K = 2` on Mobile).
class CloudShelfRestoreController extends ChangeNotifier {
  CloudShelfRestoreController({
    required int availableFreeDiskBytes,
    Set<String> installedBookKeys = const {},
    ShelfBookRestoreExecutor? restoreExecutor,
    this.concurrencyK = 2,
    this.indexOverheadAlpha = 0.75,
    this.osSafetyMarginBytes = 500 * 1024 * 1024,
  }) : _availableFreeDiskBytes =
           availableFreeDiskBytes < 0 ? 0 : availableFreeDiskBytes,
       _installedKeys = Set<String>.from(installedBookKeys),
       _restoreExecutor = restoreExecutor ?? _defaultNoopExecutor;

  static Future<bool> _defaultNoopExecutor(CloudShelfItem _) async => true;

  final ShelfBookRestoreExecutor _restoreExecutor;
  final int concurrencyK;
  final double indexOverheadAlpha;
  final int osSafetyMarginBytes;

  int _availableFreeDiskBytes;
  int get availableFreeDiskBytes => _availableFreeDiskBytes;

  List<CloudShelfItem> _items = const [];
  List<CloudShelfItem> get items => _items;

  final Set<String> _installedKeys;
  final Set<String> _selectedKeys = <String>{};
  final Map<String, ShelfItemRestoreState> _itemStates =
      <String, ShelfItemRestoreState>{};

  bool _isRestoring = false;
  bool get isRestoring => _isRestoring;

  bool _cancelRequested = false;

  int _lastRestoredCount = 0;
  int get lastRestoredCount => _lastRestoredCount;

  int _lastSmartSkippedCount = 0;
  int get lastSmartSkippedCount => _lastSmartSkippedCount;

  bool _lastRestoreCancelled = false;
  bool get lastRestoreCancelled => _lastRestoreCancelled;

  bool _blockedByDiskGuard = false;
  bool get blockedByDiskGuard => _blockedByDiskGuard;

  Set<String> get selectedKeys => Set.unmodifiable(_selectedKeys);
  Set<String> get installedKeys => Set.unmodifiable(_installedKeys);

  List<CloudShelfItem> get selectedItems =>
      _items.where((i) => _selectedKeys.contains(i.key)).toList(growable: false);

  List<CloudShelfItem> get missingItems =>
      _items.where((i) => !_installedKeys.contains(i.key)).toList(growable: false);

  int get installedCount =>
      _items.where((i) => _installedKeys.contains(i.key)).length;

  ShelfItemRestoreState stateFor(String key) {
    if (_installedKeys.contains(key)) return ShelfItemRestoreState.installed;
    return _itemStates[key] ?? ShelfItemRestoreState.cloudOnly;
  }

  /// Canonical concurrency-aware `RequiredFreeDiskBytes(S, K)` for currently
  /// selected books (`0` when nothing is selected).
  int get requiredFreeDiskBytes {
    final chosen = selectedItems;
    if (chosen.isEmpty) return 0;
    return computeRequiredFreeDiskBytes(
      items: chosen.map((e) => e.toRestoreArtifactSize()).toList(growable: false),
      concurrencyK: concurrencyK,
      indexOverheadAlpha: indexOverheadAlpha,
      osSafetyMarginBytes: osSafetyMarginBytes,
    );
  }

  bool get hasEnoughDiskSpace =>
      selectedItems.isEmpty || _availableFreeDiskBytes >= requiredFreeDiskBytes;

  int get shortfallBytes {
    final diff = requiredFreeDiskBytes - _availableFreeDiskBytes;
    return diff > 0 ? diff : 0;
  }

  void updateAvailableDiskBytes(int bytes) {
    final sanitized = bytes < 0 ? 0 : bytes;
    if (_availableFreeDiskBytes == sanitized) return;
    _availableFreeDiskBytes = sanitized;
    if (hasEnoughDiskSpace) {
      _blockedByDiskGuard = false;
    }
    notifyListeners();
  }

  void syncShelfItems(
    List<CloudShelfItem> shelfItems, {
    Set<String>? installedKeysOverride,
    bool notify = true,
  }) {
    _items = List.unmodifiable(shelfItems);
    if (installedKeysOverride != null) {
      _installedKeys
        ..clear()
        ..addAll(installedKeysOverride);
    }
    final validKeys = _items.map((e) => e.key).toSet();
    _selectedKeys.removeWhere(
      (k) => !validKeys.contains(k) || _installedKeys.contains(k),
    );
    if (notify) {
      notifyListeners();
    }
  }

  void toggleSelection(String key) {
    if (_isRestoring || _installedKeys.contains(key)) return;
    if (_selectedKeys.contains(key)) {
      _selectedKeys.remove(key);
    } else {
      _selectedKeys.add(key);
    }
    _blockedByDiskGuard = false;
    _lastSmartSkippedCount = 0;
    notifyListeners();
  }

  void selectAllMissing() {
    if (_isRestoring) return;
    _selectedKeys
      ..clear()
      ..addAll(missingItems.map((e) => e.key));
    _blockedByDiskGuard = false;
    _lastSmartSkippedCount = 0;
    notifyListeners();
  }

  void clearSelection() {
    if (_isRestoring) return;
    _selectedKeys.clear();
    _blockedByDiskGuard = false;
    _lastSmartSkippedCount = 0;
    notifyListeners();
  }

  /// Smart Restore planner: greedily selects the maximum number of missing
  /// cloud shelf books that fit within [availableFreeDiskBytes] under the
  /// concurrency-aware disk guard (`K = 2`).
  SmartRestorePlan planSmartRestore() {
    final candidates = List<CloudShelfItem>.from(missingItems)
      ..sort((a, b) {
        final sizeA = a.compressedBytes + a.uncompressedBytes;
        final sizeB = b.compressedBytes + b.uncompressedBytes;
        return sizeA.compareTo(sizeB);
      });

    final chosen = <CloudShelfItem>[];
    final skipped = <String>[];
    var required = 0;

    for (final candidate in candidates) {
      final trial = [...chosen, candidate];
      final trialRequired = computeRequiredFreeDiskBytes(
        items: trial.map((e) => e.toRestoreArtifactSize()).toList(growable: false),
        concurrencyK: concurrencyK,
        indexOverheadAlpha: indexOverheadAlpha,
        osSafetyMarginBytes: osSafetyMarginBytes,
      );
      if (trialRequired <= _availableFreeDiskBytes) {
        chosen.add(candidate);
        required = trialRequired;
      } else {
        skipped.add(candidate.key);
      }
    }

    _selectedKeys
      ..clear()
      ..addAll(chosen.map((e) => e.key));
    _lastSmartSkippedCount = skipped.length;
    _blockedByDiskGuard = chosen.isEmpty && skipped.isNotEmpty;
    notifyListeners();

    return SmartRestorePlan(
      selectedKeys: chosen.map((e) => e.key).toList(growable: false),
      skippedForSpaceKeys: skipped,
      requiredFreeBytes: required,
      availableFreeBytes: _availableFreeDiskBytes,
    );
  }

  /// Restores currently selected books after enforcing the concurrency-aware
  /// pre-flight disk guard. Returns the number of books successfully restored.
  Future<int> restoreSelected() async {
    if (_isRestoring) return 0;
    final batch = selectedItems;
    if (batch.isEmpty) return 0;

    if (!hasEnoughDiskSpace) {
      _blockedByDiskGuard = true;
      notifyListeners();
      return 0;
    }

    _isRestoring = true;
    _cancelRequested = false;
    _blockedByDiskGuard = false;
    _lastRestoredCount = 0;
    _lastRestoreCancelled = false;
    for (final item in batch) {
      _itemStates[item.key] = ShelfItemRestoreState.queued;
    }
    notifyListeners();

    var restored = 0;
    try {
      for (final item in batch) {
        if (_cancelRequested) {
          _lastRestoreCancelled = true;
          break;
        }
        _itemStates[item.key] = ShelfItemRestoreState.restoring;
        notifyListeners();

        final ok = await _restoreExecutor(item);
        if (ok) {
          _installedKeys.add(item.key);
          _selectedKeys.remove(item.key);
          _itemStates[item.key] = ShelfItemRestoreState.installed;
          final consumed = item.uncompressedBytes > 0
              ? item.uncompressedBytes
              : item.compressedBytes;
          if (_availableFreeDiskBytes >= consumed) {
            _availableFreeDiskBytes -= consumed;
          }
          restored++;
          _lastRestoredCount = restored;
        } else {
          _itemStates[item.key] = ShelfItemRestoreState.failed;
        }
        notifyListeners();
      }
      // Reset any remaining queued items back to cloudOnly on cancellation.
      for (final item in batch) {
        if (_itemStates[item.key] == ShelfItemRestoreState.queued) {
          _itemStates[item.key] = ShelfItemRestoreState.cloudOnly;
        }
      }
      return restored;
    } finally {
      _isRestoring = false;
      _cancelRequested = false;
      notifyListeners();
    }
  }

  void cancelRestore() {
    if (!_isRestoring) return;
    _cancelRequested = true;
    notifyListeners();
  }
}

/// Formats a byte count into a clean human-readable MB/GB label for UI copy.
String formatStorageSize(int bytes) {
  if (bytes <= 0) return '0 MB';
  const mb = 1024 * 1024;
  const gb = 1024 * 1024 * 1024;
  if (bytes >= gb) {
    return '${(bytes / gb).toStringAsFixed(1)} GB';
  }
  final mbs = (bytes / mb).ceil();
  return '$mbs MB';
}
