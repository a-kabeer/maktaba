import type {
  WebAccountExportRecord,
  WebAccountPreferences,
  WebAuthSession,
  WebAuthSyncClient,
  WebDeviceRecord,
  WebSyncChangeItem,
  WebSyncEntityType,
} from './webAuthSyncClient';

export type WebAuthStatus = 'guest' | 'signed_in' | 'revoked' | 'deleted';

export interface WebCloudShelfItem {
  readonly bookId: string;
  readonly editionId: string;
  readonly preferredFormat: 'unicode' | 'pdf' | 'both';
  readonly addedAt: string | null;
  readonly readOnly: true;
}

export interface WebSyncedAnnotationItem {
  readonly id: string;
  readonly entityType: 'bookmark' | 'note' | 'highlight';
  readonly bookId: string;
  readonly editionId: string;
  readonly label: string;
  readonly updatedAt: string | null;
}

export interface WebAccountStateSnapshot {
  readonly status: WebAuthStatus;
  readonly session: WebAuthSession | null;
  readonly pendingChallengeId: string | null;
  readonly pendingEmail: string;
  readonly busy: boolean;
  readonly syncInProgress: boolean;
  readonly lastPulledRevision: number;
  readonly lastSyncedAt: string | null;
  readonly resyncRecoveredCount: number;
  readonly cloudShelfReadOnly: true;
  readonly cloudShelf: readonly WebCloudShelfItem[];
  readonly syncedAnnotations: readonly WebSyncedAnnotationItem[];
  readonly preferences: WebAccountPreferences;
  readonly devices: readonly WebDeviceRecord[];
  readonly exportRecord: WebAccountExportRecord | null;
  readonly exportBusy: boolean;
  readonly deleteReauthRequired: boolean;
  readonly deleteReauthChallengeId: string | null;
  readonly deleteBusy: boolean;
  readonly lastErrorCode: string | null;
}

export type WebAccountStateListener = (snapshot: WebAccountStateSnapshot) => void;

const DEFAULT_PREFERENCES: WebAccountPreferences = {
  sync_annotations_enabled: true,
  sync_history_enabled: true,
  remember_downloads_enabled: true,
  wifi_only_default: true,
  auto_download_enabled: false,
  preferred_restore_format: 'unicode',
};

const ENTITY_MAP: Record<string, WebSyncEntityType> = {
  bookmark: 'bookmark',
  bookmarks: 'bookmark',
  note: 'note',
  notes: 'note',
  highlight: 'highlight',
  highlights: 'highlight',
  reading_progress: 'reading_progress',
  workspace: 'workspace',
  workspaces: 'workspace',
  research_workspace: 'workspace',
  research_workspaces: 'workspace',
  workspace_item: 'workspace_item',
  workspace_items: 'workspace_item',
  search_scope: 'search_scope',
  search_scopes: 'search_scope',
  reading_session: 'reading_session',
  reading_sessions: 'reading_session',
  ignored_book: 'ignored_book',
  ignored_books: 'ignored_book',
  library_item: 'library_item',
  library_items: 'library_item',
  user_library_item: 'library_item',
  user_library_items: 'library_item',
};

function normalizeEntity(raw: string): WebSyncEntityType | null {
  return ENTITY_MAP[raw.trim().toLowerCase()] ?? null;
}

function readString(rec: Record<string, unknown>, key: string, fallback = ''): string {
  const val = rec[key];
  return typeof val === 'string' ? val : fallback;
}

function extractApiError(err: unknown): { status: number; code: string } {
  if (err && typeof err === 'object') {
    const rec = err as Record<string, unknown>;
    const status = typeof rec.status === 'number' ? rec.status : 0;
    const code = typeof rec.code === 'string' ? rec.code : 'UNKNOWN_ERROR';
    return { status, code };
  }
  return { status: 0, code: 'UNKNOWN_ERROR' };
}

/**
 * Online-only Web Account & Sync Controller.
 *
 * Architectural boundaries enforced by design:
 * - No local SQLite database and no Gate 1 guest SQLite migration on Web.
 * - Cloud Shelf (`میری الماری`) is strictly read-only (`cloudShelfReadOnly = true`;
 *   zero add/remove/restore/download mutation methods exist on this controller).
 * - Fail-closed on `401 DEVICE_REVOKED` and `401 ACCOUNT_DELETED`: clears in-memory session & user data immediately.
 * - Supports Account Data Export (`POST`/`GET /api/v1/account/export`) and Account Deletion
 *   (`DELETE /api/v1/account`) with inline 5-minute fresh verification (`403 REAUTH_REQUIRED`).
 * - Handles `410 RESYNC_REQUIRED` via pinned `snapshot/init` -> `snapshot/page` -> incremental `pull`.
 */
export class WebAccountSyncController {
  readonly cloudShelfReadOnly = true as const;

  private readonly client: WebAuthSyncClient;
  private readonly listeners = new Set<WebAccountStateListener>();

  private status: WebAuthStatus = 'guest';
  private session: WebAuthSession | null = null;
  private pendingChallengeId: string | null = null;
  private pendingEmail = '';
  private busy = false;
  private syncInProgress = false;
  private lastPulledRevision = 0;
  private lastSyncedAt: string | null = null;
  private resyncRecoveredCount = 0;
  private preferences: WebAccountPreferences = { ...DEFAULT_PREFERENCES };
  private devices: WebDeviceRecord[] = [];
  private exportRecord: WebAccountExportRecord | null = null;
  private exportBusy = false;
  private deleteReauthRequired = false;
  private deleteReauthChallengeId: string | null = null;
  private deleteBusy = false;
  private lastErrorCode: string | null = null;

  private readonly shelfMap = new Map<string, WebCloudShelfItem>();
  private readonly annotationMap = new Map<string, WebSyncedAnnotationItem>();

  constructor(client: WebAuthSyncClient) {
    this.client = client;
  }

  subscribe(listener: WebAccountStateListener): () => void {
    this.listeners.add(listener);
    listener(this.getState());
    return () => {
      this.listeners.delete(listener);
    };
  }

  getState(): WebAccountStateSnapshot {
    return {
      status: this.status,
      session: this.session ? { ...this.session } : null,
      pendingChallengeId: this.pendingChallengeId,
      pendingEmail: this.pendingEmail,
      busy: this.busy,
      syncInProgress: this.syncInProgress,
      lastPulledRevision: this.lastPulledRevision,
      lastSyncedAt: this.lastSyncedAt,
      resyncRecoveredCount: this.resyncRecoveredCount,
      cloudShelfReadOnly: true,
      cloudShelf: Array.from(this.shelfMap.values()),
      syncedAnnotations: Array.from(this.annotationMap.values()),
      preferences: { ...this.preferences },
      devices: this.devices.map((d) => ({ ...d })),
      exportRecord: this.exportRecord ? { ...this.exportRecord } : null,
      exportBusy: this.exportBusy,
      deleteReauthRequired: this.deleteReauthRequired,
      deleteReauthChallengeId: this.deleteReauthChallengeId,
      deleteBusy: this.deleteBusy,
      lastErrorCode: this.lastErrorCode,
    };
  }

  handleDeviceRevoked(): void {
    this.clearUserMemoryState();
    this.status = 'revoked';
    this.lastErrorCode = 'DEVICE_REVOKED';
    this.emit();
  }

  handleAccountDeleted(): void {
    this.clearUserMemoryState();
    this.pendingEmail = '';
    this.status = 'deleted';
    this.lastErrorCode = 'ACCOUNT_DELETED';
    this.emit();
  }

  resetRevokedToGuest(): void {
    if (this.status === 'revoked' || this.status === 'deleted') {
      this.status = 'guest';
      this.lastErrorCode = null;
      this.emit();
    }
  }

  resetDeletedToGuest(): void {
    if (this.status === 'deleted') {
      this.status = 'guest';
      this.lastErrorCode = null;
      this.emit();
    }
  }

  async requestEmailOtp(email: string): Promise<boolean> {
    const trimmed = email.trim();
    if (!trimmed) {
      this.lastErrorCode = 'INVALID_EMAIL';
      this.emit();
      return false;
    }
    this.busy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const res = await this.client.requestOtp(trimmed);
      this.pendingEmail = trimmed;
      this.pendingChallengeId = res.challengeId;
      this.busy = false;
      this.emit();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  async verifyEmailOtp(code: string, deviceName = 'Web Browser'): Promise<boolean> {
    if (!this.pendingEmail) {
      this.lastErrorCode = 'MISSING_CHALLENGE';
      this.emit();
      return false;
    }
    this.busy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const session = await this.client.verifyOtp({
        challengeId: this.pendingChallengeId ?? undefined,
        email: this.pendingEmail,
        code: code.trim(),
        deviceName,
      });
      this.session = session;
      this.status = 'signed_in';
      this.pendingChallengeId = null;
      this.busy = false;
      this.emit();

      await this.syncNow();
      await this.refreshAccountMetadata();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  async syncNow(): Promise<boolean> {
    if (this.status !== 'signed_in') {
      return false;
    }
    this.syncInProgress = true;
    this.lastErrorCode = null;
    this.emit();

    try {
      await this.pullIncrementalLoop(this.lastPulledRevision);
      this.lastSyncedAt = new Date().toISOString();
      this.syncInProgress = false;
      this.emit();
      return true;
    } catch (err) {
      const { status, code } = extractApiError(err);
      if (status === 410 || code === 'RESYNC_REQUIRED') {
        return this.recoverFromPinnedSnapshot();
      }
      this.handleError(err);
      return false;
    }
  }

  async refreshAccountMetadata(): Promise<void> {
    if (this.status !== 'signed_in') {
      return;
    }
    try {
      const [prefs, devices] = await Promise.all([
        this.client.getPreferences(),
        this.client.listDevices(),
      ]);
      this.preferences = prefs;
      this.devices = devices;
      this.emit();
    } catch (err) {
      this.handleError(err);
    }
  }

  async updatePrivacyPreference(
    patch: Partial<WebAccountPreferences>,
  ): Promise<boolean> {
    if (this.status !== 'signed_in') {
      return false;
    }
    this.busy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const updated = await this.client.updatePreferences(patch);
      this.preferences = updated;
      this.busy = false;
      this.emit();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  async revokeDevice(deviceId: string): Promise<boolean> {
    if (this.status !== 'signed_in') {
      return false;
    }
    this.busy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      await this.client.revokeDevice(deviceId);
      if (this.session && this.session.deviceId === deviceId) {
        this.handleDeviceRevoked();
        return true;
      }
      this.devices = await this.client.listDevices();
      this.busy = false;
      this.emit();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  async requestDataExport(): Promise<WebAccountExportRecord | null> {
    if (this.status !== 'signed_in') {
      return null;
    }
    this.exportBusy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const record = await this.client.createAccountExport();
      this.exportRecord = record;
      this.exportBusy = false;
      this.emit();
      return record;
    } catch (err) {
      this.handleError(err);
      return null;
    }
  }

  async refreshDataExportStatus(): Promise<WebAccountExportRecord | null> {
    if (this.status !== 'signed_in' || !this.exportRecord?.export_id) {
      return null;
    }
    this.exportBusy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const record = await this.client.getAccountExport(this.exportRecord.export_id);
      this.exportRecord = record;
      this.exportBusy = false;
      this.emit();
      return record;
    } catch (err) {
      this.handleError(err);
      return null;
    }
  }

  async downloadDataExport(): Promise<{ blob: Blob; filename: string } | null> {
    const url = this.exportRecord?.download_url;
    if (this.status !== 'signed_in' || !url) {
      return null;
    }
    this.exportBusy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const file = await this.client.downloadAccountExport(url);
      this.exportBusy = false;
      this.emit();
      return file;
    } catch (err) {
      this.handleError(err);
      return null;
    }
  }

  async deleteAccount(): Promise<'deleted' | 'reauth_required' | 'failed'> {
    if (this.status !== 'signed_in') {
      return 'failed';
    }
    this.deleteBusy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      await this.client.deleteAccount();
      this.completeAccountDeletion();
      return 'deleted';
    } catch (err) {
      const { status, code } = extractApiError(err);
      if (status === 403 && code === 'REAUTH_REQUIRED') {
        this.deleteBusy = false;
        this.deleteReauthRequired = true;
        this.deleteReauthChallengeId = null;
        this.lastErrorCode = 'REAUTH_REQUIRED';
        this.emit();
        return 'reauth_required';
      }
      this.handleError(err);
      return 'failed';
    }
  }

  async requestDeleteReauthCode(): Promise<boolean> {
    if (this.status !== 'signed_in' || !this.session?.email) {
      return false;
    }
    this.deleteBusy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const res = await this.client.requestOtp(this.session.email);
      this.deleteReauthRequired = true;
      this.deleteReauthChallengeId = res.challengeId;
      this.deleteBusy = false;
      this.emit();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  async verifyDeleteReauthAndDelete(code: string): Promise<boolean> {
    if (
      this.status !== 'signed_in' ||
      !this.session?.email ||
      !this.deleteReauthRequired
    ) {
      this.lastErrorCode = 'MISSING_CHALLENGE';
      this.emit();
      return false;
    }
    this.deleteBusy = true;
    this.lastErrorCode = null;
    this.emit();
    try {
      const freshSession = await this.client.verifyOtp({
        challengeId: this.deleteReauthChallengeId ?? undefined,
        email: this.session.email,
        code: code.trim(),
        deviceId: this.session.deviceId || undefined,
        deviceName: this.session.deviceName || 'Web Browser',
      });
      this.session = freshSession;
      await this.client.deleteAccount();
      this.completeAccountDeletion();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  cancelDeleteReauth(): void {
    this.deleteReauthRequired = false;
    this.deleteReauthChallengeId = null;
    this.deleteBusy = false;
    if (this.lastErrorCode === 'REAUTH_REQUIRED') {
      this.lastErrorCode = null;
    }
    this.emit();
  }

  async signOut(): Promise<void> {
    this.busy = true;
    this.emit();
    try {
      await this.client.logout();
    } catch {
      // Clear local web memory state even if the remote session already expired.
    } finally {
      this.clearUserMemoryState();
      this.pendingEmail = '';
      this.preferences = { ...DEFAULT_PREFERENCES };
      this.lastSyncedAt = null;
      this.status = 'guest';
      this.lastErrorCode = null;
      this.emit();
    }
  }

  private completeAccountDeletion(): void {
    this.clearUserMemoryState();
    this.pendingEmail = '';
    this.preferences = { ...DEFAULT_PREFERENCES };
    this.lastSyncedAt = null;
    this.status = 'deleted';
    this.lastErrorCode = null;
    this.emit();
  }

  private clearUserMemoryState(): void {
    this.client.clearMemorySession();
    this.session = null;
    this.pendingChallengeId = null;
    this.shelfMap.clear();
    this.annotationMap.clear();
    this.devices = [];
    this.exportRecord = null;
    this.exportBusy = false;
    this.deleteReauthRequired = false;
    this.deleteReauthChallengeId = null;
    this.deleteBusy = false;
    this.lastPulledRevision = 0;
    this.syncInProgress = false;
    this.busy = false;
  }

  private async pullIncrementalLoop(startCursor: number): Promise<void> {
    let cursor = startCursor;
    let guard = 0;
    while (guard < 50) {
      guard += 1;
      const page = await this.client.pullChanges(cursor, 200);
      for (const change of page.changes) {
        this.applyChange(change);
      }
      cursor = Math.max(cursor, page.next_cursor);
      this.lastPulledRevision = cursor;
      if (!page.has_more) {
        break;
      }
    }
  }

  private async recoverFromPinnedSnapshot(): Promise<boolean> {
    try {
      const init = await this.client.initSnapshot();
      const snapshotRev = init.snapshot_revision;

      this.shelfMap.clear();
      this.annotationMap.clear();

      let afterId: string | null = null;
      let guard = 0;
      while (guard < 100) {
        guard += 1;
        const page = await this.client.getSnapshotPage(snapshotRev, afterId, 200);
        for (const item of page.items) {
          this.applyChange({
            revision: item.revision ?? snapshotRev,
            change_id: `snap-${item.id}`,
            entity_type: item.entity_type,
            entity_id: item.entity_id,
            operation: 'upsert',
            payload: item.payload,
          });
        }
        if (!page.has_more || !page.next_after_id) {
          break;
        }
        afterId = page.next_after_id;
      }

      this.lastPulledRevision = snapshotRev;
      await this.pullIncrementalLoop(snapshotRev);
      this.resyncRecoveredCount += 1;
      this.lastSyncedAt = new Date().toISOString();
      this.syncInProgress = false;
      this.lastErrorCode = null;
      this.emit();
      return true;
    } catch (err) {
      this.handleError(err);
      return false;
    }
  }

  private applyChange(change: WebSyncChangeItem): void {
    const normalized = normalizeEntity(change.entity_type);
    if (!normalized) {
      return;
    }
    const payload = change.payload ?? {};

    if (normalized === 'library_item') {
      const bookId = readString(payload, 'book_id', change.entity_id);
      const editionId = readString(payload, 'edition_id', 'ed-1');
      const key = `${bookId}::${editionId}`;
      if (change.operation === 'delete' || payload.deleted_at) {
        this.shelfMap.delete(key);
        return;
      }
      const rawFmt = readString(payload, 'preferred_format', 'unicode');
      const preferredFormat: 'unicode' | 'pdf' | 'both' =
        rawFmt === 'pdf' || rawFmt === 'both' ? rawFmt : 'unicode';
      this.shelfMap.set(key, {
        bookId,
        editionId,
        preferredFormat,
        addedAt: readString(payload, 'added_at') || null,
        readOnly: true,
      });
      return;
    }

    if (
      normalized === 'bookmark' ||
      normalized === 'note' ||
      normalized === 'highlight'
    ) {
      const key = `${normalized}::${change.entity_id}`;
      if (change.operation === 'delete' || payload.deleted_at) {
        this.annotationMap.delete(key);
        return;
      }
      const bookId = readString(payload, 'book_id', 'unknown');
      const editionId = readString(payload, 'edition_id', 'ed-1');
      const label =
        readString(payload, 'label') ||
        readString(payload, 'body_markdown') ||
        readString(payload, 'passage_id') ||
        bookId;
      this.annotationMap.set(key, {
        id: change.entity_id,
        entityType: normalized,
        bookId,
        editionId,
        label,
        updatedAt: readString(payload, 'updated_at') || null,
      });
    }
  }

  private handleError(err: unknown): void {
    const { status, code } = extractApiError(err);
    this.busy = false;
    this.syncInProgress = false;
    this.exportBusy = false;
    this.deleteBusy = false;
    if (status === 401 && code === 'DEVICE_REVOKED') {
      this.handleDeviceRevoked();
      return;
    }
    if (status === 401 && code === 'ACCOUNT_DELETED') {
      this.handleAccountDeleted();
      return;
    }
    this.lastErrorCode = code;
    this.emit();
  }

  private emit(): void {
    const snap = this.getState();
    for (const listener of this.listeners) {
      listener(snap);
    }
  }
}
