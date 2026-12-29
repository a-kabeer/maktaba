/**
 * Shared TypeScript contracts for Maktabatul Kabeer (`MKB-42` / `S-01`).
 * Safe foundation package imported incrementally by `apps/desktop` and `apps/web`
 * without disrupting standalone Vite/Tauri or Next.js/Vercel root builds.
 */

export type UiLocale = 'ur' | 'ar' | 'en';

export type BookFormat =
  | 'unicode'
  | 'pdf_only'
  | 'hybrid_pdf_unicode'
  | 'pdf_with_toc_index';

export type SyncEntityType =
  | 'bookmark'
  | 'note'
  | 'highlight'
  | 'reading_progress'
  | 'workspace'
  | 'workspace_item'
  | 'search_scope'
  | 'reading_session'
  | 'ignored_book'
  | 'library_item';

export interface AccountPreferences {
  sync_annotations_enabled: boolean;
  sync_history_enabled: boolean;
  remember_downloads_enabled: boolean;
  wifi_only_default: boolean;
  auto_download_enabled: boolean;
  preferred_restore_format: 'unicode' | 'pdf' | 'both';
}

export type AccountExportStatus = 'queued' | 'ready' | 'failed' | 'expired';

export interface AccountExportRecord {
  export_id: string;
  status: AccountExportStatus;
  download_url: string | null;
  expires_at: string | null;
}

export interface Amd02VerificationInput {
  isPrintVerified: boolean;
  hasProvenance: boolean;
  manifestSignatureVerified: boolean;
  editionMatches: boolean;
  publisherRecorded: boolean;
  sourceHashVerified: boolean;
}

/**
 * Fail-closed 6-condition AMD-02 print verification check.
 * `موافق للمطبوع` may only be shown when this returns `true`.
 */
export function isStrictlyPrintVerified(input: Amd02VerificationInput): boolean {
  return (
    input.isPrintVerified &&
    input.hasProvenance &&
    input.manifestSignatureVerified &&
    input.editionMatches &&
    input.publisherRecorded &&
    input.sourceHashVerified
  );
}

export * from './v12_quran_hadith';
export * from './v12_grounded_ai';
