import type {
  AccountExportRecord,
  AccountPreferences,
  AuthSession,
  AuthStorageLike,
  DesktopAuthSyncClient,
  DeviceRecord,
  SnapshotItemRecord,
  SyncConflictRecord,
  SyncOperationPayload,
  SyncPullOperation,
} from './authSyncClient';
import type { CloudShelfItem, ShelfPreferredFormat } from './cloudShelfRestore';
import type { DesktopLocalRepository, SessionTabCoord } from './localPersistence';

export type AccountSyncMode = 'guest' | 'authenticatedLocalOnly' | 'authenticatedSynced';

export type GuestMigrationStatus = 'notNeeded' | 'pendingChoice' | 'inProgress' | 'completed';

export type SyncPhase = 'idle' | 'pushing' | 'pulling' | 'recoveringSnapshot' | 'synced' | 'error';

export type AccountSyncErrorKind =
  | null
  | 'invalidInput'
  | 'authFailed'
  | 'deviceRevoked'
  | 'accountDeleted'
  | 'reauthRequired'
  | 'networkError'
  | 'syncFailed';

export interface AccountSyncState {
  mode: AccountSyncMode;
  email: string | null;
  userId: string | null;
  deviceId: string | null;
  otpRequested: boolean;
  otpEmail: string;
  otpCooldownSeconds: number;
  busy: boolean;
  pendingGuestItemCount: number;
  migrationStatus: GuestMigrationStatus;
  migratedCount: number;
  totalMigrationCount: number;
  syncPhase: SyncPhase;
  cursor: string | null;
  lastSyncedAt: string | null;
  lastConflictCount: number;
  deviceRevoked: boolean;
  accountDeleted: boolean;
  devices: DeviceRecord[];
  cloudShelf: CloudShelfItem[];
  preferences: AccountPreferences;
  exportRecord: AccountExportRecord | null;
  exportBusy: boolean;
  deleteReauthRequired: boolean;
  deleteReauthOtpSent: boolean;
  deleteBusy: boolean;
  errorKind: AccountSyncErrorKind;
}

interface GuestMigrationJournal {
  userId: string;
  status: 'in_progress' | 'completed';
  migratedIds: string[];
  totalCount: number;
  updatedAt: string;
}

export interface DesktopAccountSyncEngineOptions {
  client: DesktopAuthSyncClient;
  repo: DesktopLocalRepository;
  storage?: AuthStorageLike | null;
  chunkSize?: number;
  nowIso?: () => string;
  onLocalDataApplied?: () => void;
  onAccountDeletedCleanup?: (userId: string) => void | Promise<void>;
}

const SYNC_CURSOR_STORAGE_KEY = 'mk_desktop_sync_cursor_v1';
const GUEST_MIGRATION_JOURNAL_KEY = 'mk_desktop_guest_migration_v1';
const DEFAULT_PRIVACY_PREFERENCES: AccountPreferences = {
  sync_annotations_enabled: true,
  sync_history_enabled: true,
  remember_downloads_enabled: true,
  wifi_only_default: true,
  auto_download_enabled: false,
  preferred_restore_format: 'unicode',
};

function resolveStorage(storage?: AuthStorageLike | null): AuthStorageLike | null {
  if (storage !== undefined) return storage;
  try {
    return globalThis.localStorage ?? null;
  } catch {
    return null;
  }
}

function getApiErrorCode(err: unknown): string | null {
  if (err && typeof err === 'object' && 'code' in err) {
    return String((err as { code?: unknown }).code ?? '');
  }
  return null;
}

function asString(value: unknown): string | null {
  return typeof value === 'string' && value.length > 0 ? value : null;
}

function asNumber(value: unknown): number | null {
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

function shelfItemKey(bookId: string, editionId: string): string {
  return `${bookId}::${editionId}`;
}

export class DesktopAccountSyncEngine {
  private readonly client: DesktopAuthSyncClient;
  private readonly repo: DesktopLocalRepository;
  private readonly storage: AuthStorageLike | null;
  private readonly chunkSize: number;
  private readonly nowIso: () => string;
  private readonly onLocalDataApplied?: () => void;
  private readonly onAccountDeletedCleanup?: (userId: string) => void | Promise<void>;
  private readonly listeners = new Set<(state: AccountSyncState) => void>();
  private readonly cloudShelfMap = new Map<string, CloudShelfItem>();
  private state: AccountSyncState;

  constructor(options: DesktopAccountSyncEngineOptions) {
    this.client = options.client;
    this.repo = options.repo;
    this.storage = resolveStorage(options.storage);
    this.chunkSize = Math.max(1, options.chunkSize ?? 25);
    this.nowIso = options.nowIso ?? (() => new Date().toISOString());
    this.onLocalDataApplied = options.onLocalDataApplied;
    this.onAccountDeletedCleanup = options.onAccountDeletedCleanup;

    const existingSession = this.client.getSession();
    this.state = {
      mode: existingSession ? 'authenticatedLocalOnly' : 'guest',
      email: existingSession?.email ?? null,
      userId: existingSession?.userId ?? null,
      deviceId: existingSession?.deviceId ?? null,
      otpRequested: false,
      otpEmail: existingSession?.email ?? '',
      otpCooldownSeconds: 0,
      busy: false,
      pendingGuestItemCount: 0,
      migrationStatus: 'notNeeded',
      migratedCount: 0,
      totalMigrationCount: 0,
      syncPhase: 'idle',
      cursor: existingSession ? this.loadCursor(existingSession.userId) : null,
      lastSyncedAt: null,
      lastConflictCount: 0,
      deviceRevoked: false,
      accountDeleted: false,
      devices: [],
      cloudShelf: [],
      preferences: { ...DEFAULT_PRIVACY_PREFERENCES },
      exportRecord: null,
      exportBusy: false,
      deleteReauthRequired: false,
      deleteReauthOtpSent: false,
      deleteBusy: false,
      errorKind: null,
    };
  }

  getState(): AccountSyncState {
    return this.state;
  }

  subscribe(listener: (state: AccountSyncState) => void): () => void {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  }

  upsertCloudShelfItem(item: CloudShelfItem): void {
    this.cloudShelfMap.set(shelfItemKey(item.bookId, item.editionId), item);
    this.setState({ cloudShelf: Array.from(this.cloudShelfMap.values()) });
  }

  removeCloudShelfItem(bookId: string, editionId = 'ed-1'): void {
    this.cloudShelfMap.delete(shelfItemKey(bookId, editionId));
    this.setState({ cloudShelf: Array.from(this.cloudShelfMap.values()) });
  }

  private setState(patch: Partial<AccountSyncState>): void {
    this.state = { ...this.state, ...patch };
    for (const listener of this.listeners) {
      listener(this.state);
    }
  }

  private loadCursor(userId: string): string | null {
    if (!this.storage) return null;
    try {
      const raw = this.storage.getItem(SYNC_CURSOR_STORAGE_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw) as Record<string, string>;
      return typeof parsed[userId] === 'string' ? parsed[userId] : null;
    } catch {
      return null;
    }
  }

  private saveCursor(userId: string, cursor: string): void {
    if (!this.storage) return;
    try {
      const raw = this.storage.getItem(SYNC_CURSOR_STORAGE_KEY);
      const parsed = raw ? (JSON.parse(raw) as Record<string, string>) : {};
      parsed[userId] = cursor;
      this.storage.setItem(SYNC_CURSOR_STORAGE_KEY, JSON.stringify(parsed));
    } catch {
      // Ignore storage errors.
    }
  }

  private loadMigrationJournal(): GuestMigrationJournal | null {
    if (!this.storage) return null;
    try {
      const raw = this.storage.getItem(GUEST_MIGRATION_JOURNAL_KEY);
      if (!raw) return null;
      const parsed = JSON.parse(raw) as Partial<GuestMigrationJournal>;
      if (
        typeof parsed.userId === 'string' &&
        (parsed.status === 'in_progress' || parsed.status === 'completed') &&
        Array.isArray(parsed.migratedIds)
      ) {
        return {
          userId: parsed.userId,
          status: parsed.status,
          migratedIds: parsed.migratedIds.map(String),
          totalCount: typeof parsed.totalCount === 'number' ? parsed.totalCount : 0,
          updatedAt: typeof parsed.updatedAt === 'string' ? parsed.updatedAt : '',
        };
      }
      return null;
    } catch {
      return null;
    }
  }

  private saveMigrationJournal(journal: GuestMigrationJournal): void {
    if (!this.storage) return;
    try {
      this.storage.setItem(GUEST_MIGRATION_JOURNAL_KEY, JSON.stringify(journal));
    } catch {
      // Ignore storage errors.
    }
  }

  async initialize(): Promise<AccountSyncState> {
    const session = this.client.getSession();
    if (!session) {
      this.setState({ mode: 'guest', migrationStatus: 'notNeeded' });
      return this.state;
    }
    await this.evaluateGate1AfterAuth(session);
    return this.state;
  }

  async requestOtp(email: string): Promise<boolean> {
    const clean = email.trim().toLowerCase();
    if (!clean || !clean.includes('@')) {
      this.setState({ errorKind: 'invalidInput' });
      return false;
    }
    this.setState({ busy: true, errorKind: null });
    try {
      const res = await this.client.requestOtp(clean);
      this.setState({
        busy: false,
        otpRequested: res.accepted,
        otpEmail: clean,
        otpCooldownSeconds: res.cooldownSeconds,
        deviceRevoked: false,
        accountDeleted: false,
      });
      return res.accepted;
    } catch (err) {
      this.handleError(err, 'authFailed');
      return false;
    }
  }

  async verifyOtp(email: string, otp: string): Promise<boolean> {
    const cleanEmail = email.trim().toLowerCase();
    const cleanOtp = otp.trim();
    if (!cleanEmail || !cleanEmail.includes('@') || cleanOtp.length < 4) {
      this.setState({ errorKind: 'invalidInput' });
      return false;
    }
    this.setState({ busy: true, errorKind: null });
    try {
      const session = await this.client.verifyOtp(cleanEmail, cleanOtp);
      this.setState({
        busy: false,
        email: session.email,
        userId: session.userId,
        deviceId: session.deviceId,
        otpRequested: false,
        deviceRevoked: false,
        accountDeleted: false,
        cursor: this.loadCursor(session.userId),
      });
      await this.evaluateGate1AfterAuth(session);
      return true;
    } catch (err) {
      this.handleError(err, 'authFailed');
      return false;
    }
  }

  private async collectLocalOperations(): Promise<SyncOperationPayload[]> {
    const [bookmarks, notes, autosave, ignoredBooks] = await Promise.all([
      this.repo.listBookmarks(null),
      this.repo.listNotes(null),
      this.repo.getLatestAutosaveSession(),
      this.repo.listIgnoredBooks(),
    ]);

    const ops: SyncOperationPayload[] = [];
    if (this.state.preferences.sync_annotations_enabled) {
      for (const bm of bookmarks) {
        ops.push({
          op_id: `bookmark:${bm.id}:${bm.updated_at}`,
          entity_type: 'bookmarks',
          entity_id: bm.id,
          op_type: bm.deleted_at ? 'delete' : 'upsert',
          payload: {
            book_id: bm.book_id,
            edition_id: bm.edition_id,
            passage_id: bm.passage_id,
            pdf_page_no: bm.pdf_page_no,
            label: bm.label,
          },
          client_updated_at: bm.updated_at,
        });
      }

      for (const note of notes) {
        ops.push({
          op_id: `note:${note.id}:${note.updated_at}`,
          entity_type: 'notes',
          entity_id: note.id,
          op_type: note.deleted_at ? 'delete' : 'upsert',
          payload: {
            book_id: note.book_id,
            edition_id: note.edition_id,
            passage_id: note.passage_id,
            pdf_page_no: note.pdf_page_no,
            body_markdown: note.body_markdown,
            conflict_of_id: note.conflict_of_id,
          },
          client_updated_at: note.updated_at,
        });
      }
    }

    if (autosave && this.state.preferences.sync_history_enabled) {
      ops.push({
        op_id: `reading_session:${autosave.record.id}:${autosave.record.updated_at}`,
        entity_type: 'reading_sessions',
        entity_id: autosave.record.id,
        op_type: 'upsert',
        payload: {
          name: autosave.record.name,
          tabs_json: autosave.record.tabs_json,
          active_tab_idx: autosave.record.active_tab_idx,
          is_autosave: autosave.record.is_autosave,
        },
        client_updated_at: autosave.record.updated_at,
      });
    }

    for (const ignored of ignoredBooks) {
      const entityId = `${ignored.book_id}::${ignored.edition_id}`;
      ops.push({
        op_id: `ignored_book:${entityId}:${ignored.updated_at}`,
        entity_type: 'ignored_books',
        entity_id: entityId,
        op_type: ignored.deleted_at ? 'delete' : 'upsert',
        payload: {
          book_id: ignored.book_id,
          edition_id: ignored.edition_id,
        },
        client_updated_at: ignored.updated_at,
      });
    }

    return ops;
  }

  /**
   * Gate 1 (F-115): Strictly forbids silent merge of local guest records on sign-in.
   */
  private async evaluateGate1AfterAuth(session: AuthSession): Promise<void> {
    const journal = this.loadMigrationJournal();
    const localOps = await this.collectLocalOperations();

    if (journal && journal.userId === session.userId && journal.status === 'completed') {
      this.setState({
        mode: 'authenticatedSynced',
        pendingGuestItemCount: 0,
        migrationStatus: 'completed',
        migratedCount: journal.migratedIds.length,
        totalMigrationCount: journal.totalCount,
      });
      return;
    }

    if (journal && journal.userId === session.userId && journal.status === 'in_progress') {
      const remaining = localOps.filter((op) => !journal.migratedIds.includes(op.entity_id)).length;
      this.setState({
        mode: 'authenticatedLocalOnly',
        pendingGuestItemCount: remaining > 0 ? remaining : localOps.length,
        migrationStatus: 'inProgress',
        migratedCount: journal.migratedIds.length,
        totalMigrationCount: Math.max(journal.totalCount, localOps.length),
      });
      return;
    }

    if (localOps.length > 0) {
      this.setState({
        mode: 'authenticatedLocalOnly',
        pendingGuestItemCount: localOps.length,
        migrationStatus: 'pendingChoice',
        migratedCount: 0,
        totalMigrationCount: localOps.length,
      });
      return;
    }

    this.setState({
      mode: 'authenticatedSynced',
      pendingGuestItemCount: 0,
      migrationStatus: 'notNeeded',
      migratedCount: 0,
      totalMigrationCount: 0,
    });
  }

  keepGuestDataSeparate(): void {
    if (!this.client.getSession()) return;
    this.setState({
      mode: 'authenticatedLocalOnly',
      migrationStatus: 'pendingChoice',
      syncPhase: 'idle',
      errorKind: null,
    });
  }

  /**
   * Executes or resumes explicit Gate 1 guest migration in idempotent chunks,
   * recording durable progress after every chunk before enabling cloud sync.
   */
  async migrateGuestData(): Promise<boolean> {
    const session = this.client.getSession();
    if (!session) {
      this.setState({ errorKind: 'authFailed' });
      return false;
    }

    this.setState({
      busy: true,
      migrationStatus: 'inProgress',
      errorKind: null,
    });

    try {
      const allOps = await this.collectLocalOperations();
      const existingJournal = this.loadMigrationJournal();
      const migratedSet = new Set<string>(
        existingJournal && existingJournal.userId === session.userId
          ? existingJournal.migratedIds
          : [],
      );
      const pendingOps = allOps.filter((op) => !migratedSet.has(op.entity_id));
      const totalCount = allOps.length;

      this.setState({
        migratedCount: migratedSet.size,
        totalMigrationCount: totalCount,
      });

      for (let i = 0; i < pendingOps.length; i += this.chunkSize) {
        const chunk = pendingOps.slice(i, i + this.chunkSize);
        const res = await this.client.pushSync(chunk);
        await this.persistConflictsNonDestructively(res.conflicts);

        for (const op of chunk) {
          migratedSet.add(op.entity_id);
        }
        if (res.newCursor) {
          this.saveCursor(session.userId, res.newCursor);
        }
        this.saveMigrationJournal({
          userId: session.userId,
          status: 'in_progress',
          migratedIds: Array.from(migratedSet),
          totalCount,
          updatedAt: this.nowIso(),
        });
        this.setState({
          migratedCount: migratedSet.size,
          pendingGuestItemCount: Math.max(0, totalCount - migratedSet.size),
          cursor: res.newCursor || this.state.cursor,
        });
      }

      this.saveMigrationJournal({
        userId: session.userId,
        status: 'completed',
        migratedIds: Array.from(migratedSet),
        totalCount,
        updatedAt: this.nowIso(),
      });

      this.setState({
        busy: false,
        mode: 'authenticatedSynced',
        migrationStatus: 'completed',
        pendingGuestItemCount: 0,
        migratedCount: migratedSet.size,
        totalMigrationCount: totalCount,
      });

      return await this.syncNow();
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return false;
    }
  }

  /**
   * Runs a full push -> pull sync cycle, automatically recovering via
   * snapshot/init + snapshot/page on HTTP 410 RESYNC_REQUIRED.
   */
  async syncNow(): Promise<boolean> {
    const session = this.client.getSession();
    if (!session || this.state.mode !== 'authenticatedSynced' || this.state.deviceRevoked) {
      return false;
    }

    this.setState({ busy: true, syncPhase: 'pushing', errorKind: null });

    try {
      const localOps = await this.collectLocalOperations();
      let conflictCount = 0;
      let cursor = this.state.cursor ?? this.loadCursor(session.userId);

      if (localOps.length > 0) {
        const pushRes = await this.client.pushSync(localOps);
        conflictCount = pushRes.conflicts.length;
        await this.persistConflictsNonDestructively(pushRes.conflicts);
        if (pushRes.newCursor) {
          cursor = pushRes.newCursor;
          this.saveCursor(session.userId, cursor);
        }
      }

      this.setState({ syncPhase: 'pulling', cursor, lastConflictCount: conflictCount });
      let hasMore = true;
      let appliedAny = false;
      while (hasMore) {
        const pullRes = await this.client.pullSync(cursor);
        for (const op of pullRes.operations) {
          await this.applyRemoteOperation(op);
          appliedAny = true;
        }
        if (pullRes.nextCursor) {
          cursor = pullRes.nextCursor;
          this.saveCursor(session.userId, cursor);
        }
        hasMore = pullRes.hasMore;
      }

      if (appliedAny || conflictCount > 0) {
        this.onLocalDataApplied?.();
      }

      this.setState({
        busy: false,
        syncPhase: 'synced',
        cursor,
        lastSyncedAt: this.nowIso(),
        lastConflictCount: conflictCount,
        cloudShelf: Array.from(this.cloudShelfMap.values()),
      });
      return true;
    } catch (err) {
      if (getApiErrorCode(err) === 'RESYNC_REQUIRED') {
        return await this.recoverFromSnapshot(session);
      }
      this.handleError(err, 'syncFailed');
      return false;
    }
  }

  private async recoverFromSnapshot(session: AuthSession): Promise<boolean> {
    this.setState({ busy: true, syncPhase: 'recoveringSnapshot', errorKind: null });
    try {
      const init = await this.client.initSnapshot();
      let pageToken = init.nextPageToken;
      let serverCursor = init.serverCursor;
      let hasMore = true;
      let appliedAny = false;

      while (hasMore) {
        const page = await this.client.fetchSnapshotPage(init.snapshotId, pageToken);
        for (const item of page.items) {
          await this.applySnapshotItem(item);
          appliedAny = true;
        }
        if (page.serverCursor) {
          serverCursor = page.serverCursor;
        }
        pageToken = page.nextPageToken;
        hasMore = page.hasMore && pageToken !== null;
      }

      if (serverCursor) {
        this.saveCursor(session.userId, serverCursor);
      }
      if (appliedAny) {
        this.onLocalDataApplied?.();
      }

      this.setState({
        busy: false,
        syncPhase: 'synced',
        cursor: serverCursor || this.state.cursor,
        lastSyncedAt: this.nowIso(),
        cloudShelf: Array.from(this.cloudShelfMap.values()),
      });
      return true;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return false;
    }
  }

  private async persistConflictsNonDestructively(conflicts: SyncConflictRecord[]): Promise<void> {
    for (const conflict of conflicts) {
      if (conflict.entity_type !== 'note') continue;
      const serverBody = asString(conflict.server_payload?.body_markdown);
      if (!serverBody) continue;
      const bookId = asString(conflict.server_payload?.book_id) ?? 'sample-ar-001';
      const editionId = asString(conflict.server_payload?.edition_id) ?? 'ed-synth-1';
      await this.repo.saveNote({
        id: `${conflict.entity_id}-conflict-${conflict.op_id}`,
        bookId,
        editionId,
        passageId: asString(conflict.server_payload?.passage_id),
        pdfPageNo: asNumber(conflict.server_payload?.pdf_page_no),
        bodyMarkdown: `[تضاد نقل] ${serverBody}`,
      });
    }
  }

  private async applyRemoteOperation(op: SyncPullOperation): Promise<void> {
    const payload = op.payload ?? {};

    if (op.entity_type === 'library_item') {
      const bookId = asString(payload.book_id)?.trim() || op.entity_id;
      const editionId = asString(payload.edition_id)?.trim() || 'ed-1';
      const key = shelfItemKey(bookId, editionId);

      if (op.op_type === 'delete' || payload.deleted_at != null) {
        this.cloudShelfMap.delete(key);
        return;
      }

      const rawFormat = asString(payload.preferred_format);
      const preferredFormat: ShelfPreferredFormat =
        rawFormat === 'pdf' || rawFormat === 'both' ? rawFormat : 'unicode';

      this.cloudShelfMap.set(key, {
        bookId,
        editionId,
        title: asString(payload.title),
        preferredFormat,
        addedAt: asString(payload.added_at),
        compressedBytes: Math.max(0, Math.floor(asNumber(payload.compressed_bytes) ?? 0)),
        uncompressedBytes: Math.max(0, Math.floor(asNumber(payload.uncompressed_bytes) ?? 0)),
        isUnicode:
          typeof payload.is_unicode === 'boolean'
            ? payload.is_unicode
            : preferredFormat !== 'pdf',
        revision: Math.max(0, Math.floor(asNumber(payload.revision) ?? 0)),
      });
      return;
    }

    if (op.entity_type === 'bookmark') {
      if (op.op_type === 'delete') {
        await this.repo.deleteBookmark(op.entity_id);
        return;
      }
      await this.repo.saveBookmark({
        id: op.entity_id,
        bookId: asString(payload.book_id) ?? 'sample-ar-001',
        editionId: asString(payload.edition_id) ?? 'ed-synth-1',
        passageId: asString(payload.passage_id),
        pdfPageNo: asNumber(payload.pdf_page_no),
        label: asString(payload.label),
      });
      return;
    }

    if (op.entity_type === 'note') {
      if (op.op_type === 'delete') {
        await this.repo.deleteNote(op.entity_id);
        return;
      }
      const body = asString(payload.body_markdown);
      if (!body) return;
      await this.repo.saveNote({
        id: op.entity_id,
        bookId: asString(payload.book_id) ?? 'sample-ar-001',
        editionId: asString(payload.edition_id) ?? 'ed-synth-1',
        passageId: asString(payload.passage_id),
        pdfPageNo: asNumber(payload.pdf_page_no),
        bodyMarkdown: body,
      });
      return;
    }

    if (op.entity_type === 'reading_progress' && op.op_type === 'upsert') {
      const bookId = asString(payload.book_id);
      const editionId = asString(payload.edition_id);
      if (!bookId || !editionId) return;
      await this.repo.saveReadingProgress({
        bookId,
        editionId,
        passageId: asString(payload.passage_id),
        pdfPageNo: asNumber(payload.pdf_page_no),
        activeMode: payload.active_mode === 'pdf' ? 'pdf' : 'unicode',
        scrollRatio: asNumber(payload.scroll_ratio) ?? 0,
      });
      return;
    }

    if (op.entity_type === 'reading_session' && op.op_type === 'upsert') {
      const tabsRaw = asString(payload.tabs_json);
      if (!tabsRaw) return;
      try {
        const parsed = JSON.parse(tabsRaw) as unknown;
        if (Array.isArray(parsed)) {
          await this.repo.saveAutosaveSession(
            parsed as SessionTabCoord[],
            asNumber(payload.active_tab_idx) ?? 0,
          );
        }
      } catch {
        // Ignore malformed remote session payload.
      }
      return;
    }

    if (op.entity_type === 'ignored_book') {
      const bookId = asString(payload.book_id);
      const editionId = asString(payload.edition_id);
      if (!bookId || !editionId) return;
      await this.repo.setIgnoredBook(bookId, editionId, op.op_type !== 'delete');
    }
  }

  private async applySnapshotItem(item: SnapshotItemRecord): Promise<void> {
    await this.applyRemoteOperation({
      op_id: `snapshot:${item.entity_type}:${item.entity_id}`,
      entity_type: item.entity_type,
      entity_id: item.entity_id,
      op_type: item.deleted_at ? 'delete' : 'upsert',
      payload: item.payload,
      updated_at: item.updated_at,
    });
  }

  async refreshPreferences(): Promise<AccountPreferences | null> {
    if (!this.client.getSession() || this.state.deviceRevoked) {
      return null;
    }
    try {
      const preferences = await this.client.getPreferences();
      this.setState({ preferences });
      return preferences;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return null;
    }
  }

  async updatePrivacyPreference(
    patch: Partial<AccountPreferences>,
  ): Promise<boolean> {
    if (!this.client.getSession() || this.state.deviceRevoked) {
      return false;
    }
    this.setState({ busy: true, errorKind: null });
    try {
      const updated = await this.client.updatePreferences(patch);
      this.setState({ busy: false, preferences: updated });
      return true;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return false;
    }
  }

  async refreshDevices(): Promise<DeviceRecord[]> {
    if (!this.client.getSession() || this.state.deviceRevoked) {
      return [];
    }
    this.setState({ busy: true, errorKind: null });
    try {
      const devices = await this.client.listDevices();
      this.setState({ busy: false, devices });
      return devices;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return [];
    }
  }

  async revokeDevice(deviceId: string): Promise<boolean> {
    const session = this.client.getSession();
    if (!session || this.state.deviceRevoked) return false;
    this.setState({ busy: true, errorKind: null });
    try {
      await this.client.revokeDevice(deviceId);
      if (deviceId === session.deviceId) {
        this.client.clearSession();
        this.handleDeviceRevoked();
        return true;
      }
      const remaining = this.state.devices.filter((d) => d.device_id !== deviceId);
      this.setState({ busy: false, devices: remaining });
      return true;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return false;
    }
  }

  async requestDataExport(): Promise<AccountExportRecord | null> {
    if (!this.client.getSession() || this.state.deviceRevoked) {
      return null;
    }
    this.setState({ exportBusy: true, errorKind: null });
    try {
      const record = await this.client.createAccountExport();
      this.setState({ exportBusy: false, exportRecord: record });
      return record;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return null;
    }
  }

  async refreshDataExportStatus(): Promise<AccountExportRecord | null> {
    const exportId = this.state.exportRecord?.export_id;
    if (!this.client.getSession() || this.state.deviceRevoked || !exportId) {
      return null;
    }
    this.setState({ exportBusy: true, errorKind: null });
    try {
      const record = await this.client.getAccountExport(exportId);
      this.setState({ exportBusy: false, exportRecord: record });
      return record;
    } catch (err) {
      this.handleError(err, 'syncFailed');
      return null;
    }
  }

  async deleteAccount(): Promise<'deleted' | 'reauth_required' | 'failed'> {
    if (!this.client.getSession() || this.state.deviceRevoked) {
      return 'failed';
    }
    this.setState({ deleteBusy: true, errorKind: null });
    try {
      await this.client.deleteAccount();
      this.completeAccountDeletion(false);
      return 'deleted';
    } catch (err) {
      if (getApiErrorCode(err) === 'REAUTH_REQUIRED') {
        this.setState({
          deleteBusy: false,
          deleteReauthRequired: true,
          deleteReauthOtpSent: false,
          errorKind: 'reauthRequired',
        });
        return 'reauth_required';
      }
      this.handleError(err, 'syncFailed');
      return 'failed';
    }
  }

  async requestDeleteReauthCode(): Promise<boolean> {
    const session = this.client.getSession();
    if (!session?.email) {
      return false;
    }
    this.setState({ deleteBusy: true, errorKind: null });
    try {
      const res = await this.client.requestOtp(session.email);
      this.setState({
        deleteBusy: false,
        deleteReauthRequired: true,
        deleteReauthOtpSent: res.accepted,
      });
      return res.accepted;
    } catch (err) {
      this.handleError(err, 'authFailed');
      return false;
    }
  }

  async verifyDeleteReauthAndDelete(otp: string): Promise<boolean> {
    const session = this.client.getSession();
    const cleanOtp = otp.trim();
    if (!session?.email) {
      return false;
    }
    if (cleanOtp.length < 4) {
      this.setState({ errorKind: 'invalidInput' });
      return false;
    }
    this.setState({ deleteBusy: true, errorKind: null });
    try {
      await this.client.verifyOtp(session.email, cleanOtp);
      await this.client.deleteAccount();
      this.completeAccountDeletion(false);
      return true;
    } catch (err) {
      this.handleError(err, 'authFailed');
      return false;
    }
  }

  cancelDeleteReauth(): void {
    this.setState({
      deleteReauthRequired: false,
      deleteReauthOtpSent: false,
      deleteBusy: false,
      errorKind: this.state.errorKind === 'reauthRequired' ? null : this.state.errorKind,
    });
  }

  dismissAccountDeletedNotice(): void {
    this.setState({
      accountDeleted: false,
      errorKind: this.state.errorKind === 'accountDeleted' ? null : this.state.errorKind,
    });
  }

  async signOut(): Promise<void> {
    this.setState({ busy: true, errorKind: null });
    await this.client.logout();
    this.cloudShelfMap.clear();
    this.setState({
      busy: false,
      mode: 'guest',
      email: null,
      userId: null,
      deviceId: null,
      otpRequested: false,
      devices: [],
      cloudShelf: [],
      preferences: { ...DEFAULT_PRIVACY_PREFERENCES },
      exportRecord: null,
      exportBusy: false,
      deleteReauthRequired: false,
      deleteReauthOtpSent: false,
      deleteBusy: false,
      syncPhase: 'idle',
      deviceRevoked: false,
      accountDeleted: false,
      errorKind: null,
    });
  }

  private completeAccountDeletion(fromRemoteError: boolean): void {
    // Wipe only the deleted user's isolated metadata/cursor/migration journal;
    // books/, catalog.db, and user_data_guest.db are strictly preserved.
    const deletedUserId = this.state.userId ?? this.client.getSession()?.userId ?? null;
    if (deletedUserId) {
      this.clearUserStorageMetadata(deletedUserId);
      try {
        const res = this.onAccountDeletedCleanup?.(deletedUserId);
        if (res && typeof (res as Promise<void>).catch === 'function') {
          void (res as Promise<void>).catch(() => {});
        }
      } catch {
        // Never block session teardown if host DB cleanup fails.
      }
    }
    this.client.clearSession();
    this.cloudShelfMap.clear();
    this.setState({
      busy: false,
      exportBusy: false,
      deleteBusy: false,
      mode: 'guest',
      email: null,
      userId: null,
      deviceId: null,
      otpRequested: false,
      otpEmail: '',
      devices: [],
      cloudShelf: [],
      preferences: { ...DEFAULT_PRIVACY_PREFERENCES },
      exportRecord: null,
      deleteReauthRequired: false,
      deleteReauthOtpSent: false,
      cursor: null,
      lastSyncedAt: null,
      syncPhase: 'idle',
      deviceRevoked: false,
      accountDeleted: true,
      errorKind: fromRemoteError ? 'accountDeleted' : null,
    });
  }

  private clearUserStorageMetadata(userId: string): void {
    if (!this.storage) return;
    try {
      const rawCursor = this.storage.getItem(SYNC_CURSOR_STORAGE_KEY);
      if (rawCursor) {
        const parsed = JSON.parse(rawCursor) as Record<string, string>;
        if (userId in parsed) {
          delete parsed[userId];
          this.storage.setItem(SYNC_CURSOR_STORAGE_KEY, JSON.stringify(parsed));
        }
      }
    } catch {
      // Ignore storage errors.
    }
    try {
      const rawJournal = this.storage.getItem(GUEST_MIGRATION_JOURNAL_KEY);
      if (rawJournal) {
        const parsed = JSON.parse(rawJournal) as Partial<GuestMigrationJournal>;
        if (parsed.userId === userId) {
          if (typeof this.storage.removeItem === 'function') {
            this.storage.removeItem(GUEST_MIGRATION_JOURNAL_KEY);
          } else {
            this.storage.setItem(GUEST_MIGRATION_JOURNAL_KEY, '');
          }
        }
      }
    } catch {
      // Ignore storage errors.
    }
  }

  private handleDeviceRevoked(): void {
    // Fail-closed: auth tokens are cleared and sync is locked, while all local data remains intact.
    this.cloudShelfMap.clear();
    this.setState({
      busy: false,
      exportBusy: false,
      deleteBusy: false,
      mode: 'guest',
      email: null,
      userId: null,
      deviceId: null,
      otpRequested: false,
      devices: [],
      cloudShelf: [],
      preferences: { ...DEFAULT_PRIVACY_PREFERENCES },
      exportRecord: null,
      deleteReauthRequired: false,
      deleteReauthOtpSent: false,
      syncPhase: 'error',
      deviceRevoked: true,
      errorKind: 'deviceRevoked',
    });
  }

  private handleError(err: unknown, fallback: AccountSyncErrorKind): void {
    const code = getApiErrorCode(err);
    if (code === 'DEVICE_REVOKED') {
      this.handleDeviceRevoked();
      return;
    }
    if (code === 'ACCOUNT_DELETED') {
      this.completeAccountDeletion(true);
      return;
    }
    if (code === 'NETWORK_ERROR') {
      this.setState({
        busy: false,
        exportBusy: false,
        deleteBusy: false,
        syncPhase: 'error',
        errorKind: 'networkError',
      });
      return;
    }
    this.setState({
      busy: false,
      exportBusy: false,
      deleteBusy: false,
      syncPhase: 'error',
      errorKind: fallback,
    });
  }
}
