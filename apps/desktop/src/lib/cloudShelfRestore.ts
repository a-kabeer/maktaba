/**
 * Desktop Cloud Shelf (`میری الماری`) Selective & Smart Restore controller
 * with canonical ADR-001 Section 5.3 concurrency-aware disk guard (`K = 4`,
 * `alpha = 0.75`, `1 GiB` OS safety margin).
 */

export type ShelfPreferredFormat = 'unicode' | 'pdf' | 'both';

export interface CloudShelfItem {
  bookId: string;
  editionId: string;
  title: string | null;
  preferredFormat: ShelfPreferredFormat;
  addedAt: string | null;
  compressedBytes: number;
  uncompressedBytes: number;
  isUnicode: boolean;
  revision: number;
}

export type ShelfItemRestoreState =
  | 'cloudOnly'
  | 'queued'
  | 'restoring'
  | 'installed'
  | 'failed';

export interface RestoreArtifactSize {
  compressedBytes: number;
  uncompressedBytes: number;
  isUnicode: boolean;
}

export interface DiskGuardFormulaOptions {
  items: RestoreArtifactSize[];
  concurrencyK?: number;
  indexOverheadAlpha?: number;
  osSafetyMarginBytes?: number;
}

export interface SmartRestorePlan {
  selectedKeys: string[];
  skippedForSpaceKeys: string[];
  requiredFreeBytes: number;
  availableFreeBytes: number;
  fitsDiskGuard: boolean;
}

export type ShelfBookRestoreExecutor = (item: CloudShelfItem) => Promise<boolean>;

export interface DesktopCloudShelfRestoreOptions {
  availableFreeDiskBytes: number;
  installedBookKeys?: Iterable<string>;
  restoreExecutor?: ShelfBookRestoreExecutor;
  concurrencyK?: number;
  indexOverheadAlpha?: number;
  osSafetyMarginBytes?: number;
}

export interface DesktopCloudShelfSnapshot {
  items: CloudShelfItem[];
  selectedKeys: string[];
  installedKeys: string[];
  itemStates: Record<string, ShelfItemRestoreState>;
  availableFreeDiskBytes: number;
  requiredFreeDiskBytes: number;
  hasEnoughDiskSpace: boolean;
  shortfallBytes: number;
  isRestoring: boolean;
  blockedByDiskGuard: boolean;
  lastRestoredCount: number;
  lastSmartSkippedCount: number;
  lastRestoreCancelled: boolean;
  installedCount: number;
  missingCount: number;
}

export const DESKTOP_CONCURRENCY_K = 4;
export const DESKTOP_INDEX_OVERHEAD_ALPHA = 0.75;
export const DESKTOP_OS_SAFETY_MARGIN_BYTES = 1024 * 1024 * 1024; // 1 GiB

export function cloudShelfKey(bookId: string, editionId = 'ed-1'): string {
  return `${bookId}::${editionId}`;
}

export function cloudShelfDisplayTitle(item: CloudShelfItem): string {
  return item.title && item.title.trim().length > 0 ? item.title.trim() : item.bookId;
}

function toRestoreArtifactSize(item: CloudShelfItem): RestoreArtifactSize {
  return {
    compressedBytes: Math.max(0, Math.floor(item.compressedBytes)),
    uncompressedBytes: Math.max(0, Math.floor(item.uncompressedBytes)),
    isUnicode: item.isUnicode && item.preferredFormat !== 'pdf',
  };
}

/**
 * Canonical ADR-001 Section 5.3 concurrency-aware disk guard formula:
 * RequiredFreeDiskBytes(S, K) =
 *   sum(uncompressed_i for i in S)
 * + sum(compressed_i + uncompressed_i for i in TopK(S, K))
 * + ceil(alpha * sum(uncompressed_i for i in S_unicode))
 * + OS_Safety_Margin
 */
export function computeRequiredFreeDiskBytes(options: DiskGuardFormulaOptions): number {
  const { items } = options;
  if (!items || items.length === 0) return 0;

  const k = Math.max(1, Math.floor(options.concurrencyK ?? DESKTOP_CONCURRENCY_K));
  const alpha = Math.max(0, options.indexOverheadAlpha ?? DESKTOP_INDEX_OVERHEAD_ALPHA);
  const osMargin = Math.max(0, Math.floor(options.osSafetyMarginBytes ?? DESKTOP_OS_SAFETY_MARGIN_BYTES));

  let baseUncompressed = 0;
  let unicodeUncompressed = 0;
  const peakCosts: number[] = [];

  for (const item of items) {
    const comp = Math.max(0, Math.floor(item.compressedBytes));
    const uncomp = Math.max(0, Math.floor(item.uncompressedBytes));
    baseUncompressed += uncomp;
    if (item.isUnicode) {
      unicodeUncompressed += uncomp;
    }
    peakCosts.push(comp + uncomp);
  }

  peakCosts.sort((a, b) => b - a);
  const topCount = Math.min(k, peakCosts.length);
  let topKPeak = 0;
  for (let i = 0; i < topCount; i += 1) {
    topKPeak += peakCosts[i];
  }

  const indexOverhead = Math.ceil(alpha * unicodeUncompressed);
  return baseUncompressed + topKPeak + indexOverhead + osMargin;
}

export function formatStorageSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return '0 MB';
  const mb = 1024 * 1024;
  const gb = 1024 * 1024 * 1024;
  if (bytes >= gb) {
    return `${(bytes / gb).toFixed(1)} GB`;
  }
  return `${Math.ceil(bytes / mb)} MB`;
}

export class DesktopCloudShelfRestoreController {
  private readonly restoreExecutor: ShelfBookRestoreExecutor;
  readonly concurrencyK: number;
  readonly indexOverheadAlpha: number;
  readonly osSafetyMarginBytes: number;

  private availableFreeDiskBytesValue: number;
  private itemsList: CloudShelfItem[] = [];
  private readonly installedKeySet: Set<string>;
  private readonly selectedKeySet = new Set<string>();
  private readonly itemStateMap = new Map<string, ShelfItemRestoreState>();
  private readonly listeners = new Set<(snapshot: DesktopCloudShelfSnapshot) => void>();

  private restoring = false;
  private cancelRequested = false;
  private blockedByDiskGuardFlag = false;
  private lastRestoredCountValue = 0;
  private lastSmartSkippedCountValue = 0;
  private lastRestoreCancelledFlag = false;

  constructor(options: DesktopCloudShelfRestoreOptions) {
    this.availableFreeDiskBytesValue = Math.max(0, Math.floor(options.availableFreeDiskBytes));
    this.installedKeySet = new Set(options.installedBookKeys ?? []);
    this.restoreExecutor = options.restoreExecutor ?? (async () => true);
    this.concurrencyK = Math.max(1, Math.floor(options.concurrencyK ?? DESKTOP_CONCURRENCY_K));
    this.indexOverheadAlpha = options.indexOverheadAlpha ?? DESKTOP_INDEX_OVERHEAD_ALPHA;
    this.osSafetyMarginBytes = Math.max(
      0,
      Math.floor(options.osSafetyMarginBytes ?? DESKTOP_OS_SAFETY_MARGIN_BYTES),
    );
  }

  subscribe(listener: (snapshot: DesktopCloudShelfSnapshot) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  private emit(): void {
    const snap = this.getSnapshot();
    for (const listener of this.listeners) {
      listener(snap);
    }
  }

  get availableFreeDiskBytes(): number {
    return this.availableFreeDiskBytesValue;
  }

  get items(): CloudShelfItem[] {
    return this.itemsList;
  }

  get selectedItems(): CloudShelfItem[] {
    return this.itemsList.filter((item) =>
      this.selectedKeySet.has(cloudShelfKey(item.bookId, item.editionId)),
    );
  }

  get missingItems(): CloudShelfItem[] {
    return this.itemsList.filter(
      (item) => !this.installedKeySet.has(cloudShelfKey(item.bookId, item.editionId)),
    );
  }

  get requiredFreeDiskBytes(): number {
    const chosen = this.selectedItems;
    if (chosen.length === 0) return 0;
    return computeRequiredFreeDiskBytes({
      items: chosen.map(toRestoreArtifactSize),
      concurrencyK: this.concurrencyK,
      indexOverheadAlpha: this.indexOverheadAlpha,
      osSafetyMarginBytes: this.osSafetyMarginBytes,
    });
  }

  get hasEnoughDiskSpace(): boolean {
    return (
      this.selectedItems.length === 0 ||
      this.availableFreeDiskBytesValue >= this.requiredFreeDiskBytes
    );
  }

  get shortfallBytes(): number {
    const diff = this.requiredFreeDiskBytes - this.availableFreeDiskBytesValue;
    return diff > 0 ? diff : 0;
  }

  stateFor(key: string): ShelfItemRestoreState {
    if (this.installedKeySet.has(key)) return 'installed';
    return this.itemStateMap.get(key) ?? 'cloudOnly';
  }

  getSnapshot(): DesktopCloudShelfSnapshot {
    const itemStates: Record<string, ShelfItemRestoreState> = {};
    let installedCount = 0;
    for (const item of this.itemsList) {
      const key = cloudShelfKey(item.bookId, item.editionId);
      const st = this.stateFor(key);
      itemStates[key] = st;
      if (st === 'installed') {
        installedCount += 1;
      }
    }
    const req = this.requiredFreeDiskBytes;
    const hasSpace = this.selectedKeySet.size === 0 || this.availableFreeDiskBytesValue >= req;
    const shortfall = req > this.availableFreeDiskBytesValue ? req - this.availableFreeDiskBytesValue : 0;

    return {
      items: [...this.itemsList],
      selectedKeys: Array.from(this.selectedKeySet),
      installedKeys: Array.from(this.installedKeySet),
      itemStates,
      availableFreeDiskBytes: this.availableFreeDiskBytesValue,
      requiredFreeDiskBytes: req,
      hasEnoughDiskSpace: hasSpace,
      shortfallBytes: shortfall,
      isRestoring: this.restoring,
      blockedByDiskGuard: this.blockedByDiskGuardFlag,
      lastRestoredCount: this.lastRestoredCountValue,
      lastSmartSkippedCount: this.lastSmartSkippedCountValue,
      lastRestoreCancelled: this.lastRestoreCancelledFlag,
      installedCount,
      missingCount: Math.max(0, this.itemsList.length - installedCount),
    };
  }

  updateAvailableDiskBytes(bytes: number): void {
    const sanitized = Math.max(0, Math.floor(bytes));
    if (this.availableFreeDiskBytesValue === sanitized) return;
    this.availableFreeDiskBytesValue = sanitized;
    if (this.hasEnoughDiskSpace) {
      this.blockedByDiskGuardFlag = false;
    }
    this.emit();
  }

  syncShelfItems(
    shelfItems: CloudShelfItem[],
    options?: { installedKeysOverride?: Iterable<string>; notify?: boolean },
  ): void {
    this.itemsList = [...shelfItems];
    if (options?.installedKeysOverride) {
      this.installedKeySet.clear();
      for (const key of options.installedKeysOverride) {
        this.installedKeySet.add(key);
      }
    }
    const validKeys = new Set(
      this.itemsList.map((item) => cloudShelfKey(item.bookId, item.editionId)),
    );
    for (const key of Array.from(this.selectedKeySet)) {
      if (!validKeys.has(key) || this.installedKeySet.has(key)) {
        this.selectedKeySet.delete(key);
      }
    }
    if (options?.notify !== false) {
      this.emit();
    }
  }

  toggleSelection(key: string): void {
    if (this.restoring || this.installedKeySet.has(key)) return;
    if (this.selectedKeySet.has(key)) {
      this.selectedKeySet.delete(key);
    } else {
      this.selectedKeySet.add(key);
    }
    this.blockedByDiskGuardFlag = false;
    this.lastSmartSkippedCountValue = 0;
    this.emit();
  }

  selectAllMissing(): void {
    if (this.restoring) return;
    this.selectedKeySet.clear();
    for (const item of this.missingItems) {
      this.selectedKeySet.add(cloudShelfKey(item.bookId, item.editionId));
    }
    this.blockedByDiskGuardFlag = false;
    this.lastSmartSkippedCountValue = 0;
    this.emit();
  }

  clearSelection(): void {
    if (this.restoring) return;
    this.selectedKeySet.clear();
    this.blockedByDiskGuardFlag = false;
    this.lastSmartSkippedCountValue = 0;
    this.emit();
  }

  /**
   * Smart Restore planner: greedily selects the maximum number of missing
   * cloud shelf books that fit within `availableFreeDiskBytes` under the
   * Desktop concurrency-aware disk guard (`K = 4`).
   */
  planSmartRestore(): SmartRestorePlan {
    const candidates = [...this.missingItems].sort((a, b) => {
      const sizeA = a.compressedBytes + a.uncompressedBytes;
      const sizeB = b.compressedBytes + b.uncompressedBytes;
      return sizeA - sizeB;
    });

    const chosen: CloudShelfItem[] = [];
    const skipped: string[] = [];
    let required = 0;

    for (const candidate of candidates) {
      const trial = [...chosen, candidate];
      const trialRequired = computeRequiredFreeDiskBytes({
        items: trial.map(toRestoreArtifactSize),
        concurrencyK: this.concurrencyK,
        indexOverheadAlpha: this.indexOverheadAlpha,
        osSafetyMarginBytes: this.osSafetyMarginBytes,
      });
      if (trialRequired <= this.availableFreeDiskBytesValue) {
        chosen.push(candidate);
        required = trialRequired;
      } else {
        skipped.push(cloudShelfKey(candidate.bookId, candidate.editionId));
      }
    }

    this.selectedKeySet.clear();
    for (const item of chosen) {
      this.selectedKeySet.add(cloudShelfKey(item.bookId, item.editionId));
    }
    this.lastSmartSkippedCountValue = skipped.length;
    this.blockedByDiskGuardFlag = chosen.length === 0 && skipped.length > 0;
    this.emit();

    return {
      selectedKeys: chosen.map((item) => cloudShelfKey(item.bookId, item.editionId)),
      skippedForSpaceKeys: skipped,
      requiredFreeBytes: required,
      availableFreeBytes: this.availableFreeDiskBytesValue,
      fitsDiskGuard: this.availableFreeDiskBytesValue >= required,
    };
  }

  /**
   * Restores currently selected books after enforcing the concurrency-aware
   * pre-flight disk guard. Returns the number of books successfully restored.
   */
  async restoreSelected(): Promise<number> {
    if (this.restoring) return 0;
    const batch = this.selectedItems;
    if (batch.length === 0) return 0;

    if (!this.hasEnoughDiskSpace) {
      this.blockedByDiskGuardFlag = true;
      this.emit();
      return 0;
    }

    this.restoring = true;
    this.cancelRequested = false;
    this.blockedByDiskGuardFlag = false;
    this.lastRestoredCountValue = 0;
    this.lastRestoreCancelledFlag = false;
    for (const item of batch) {
      this.itemStateMap.set(cloudShelfKey(item.bookId, item.editionId), 'queued');
    }
    this.emit();

    let restored = 0;
    try {
      for (const item of batch) {
        const key = cloudShelfKey(item.bookId, item.editionId);
        if (this.cancelRequested) {
          this.lastRestoreCancelledFlag = true;
          break;
        }
        this.itemStateMap.set(key, 'restoring');
        this.emit();

        const ok = await this.restoreExecutor(item);
        if (ok) {
          this.installedKeySet.add(key);
          this.selectedKeySet.delete(key);
          this.itemStateMap.set(key, 'installed');
          const consumed =
            item.uncompressedBytes > 0 ? item.uncompressedBytes : item.compressedBytes;
          if (this.availableFreeDiskBytesValue >= consumed) {
            this.availableFreeDiskBytesValue -= consumed;
          }
          restored += 1;
          this.lastRestoredCountValue = restored;
        } else {
          this.itemStateMap.set(key, 'failed');
        }
        this.emit();
      }

      for (const item of batch) {
        const key = cloudShelfKey(item.bookId, item.editionId);
        if (this.itemStateMap.get(key) === 'queued') {
          this.itemStateMap.set(key, 'cloudOnly');
        }
      }
      return restored;
    } finally {
      this.restoring = false;
      this.cancelRequested = false;
      this.emit();
    }
  }

  cancelRestore(): void {
    if (!this.restoring) return;
    this.cancelRequested = true;
    this.emit();
  }
}
