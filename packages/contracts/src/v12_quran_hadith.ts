/**
 * Headless v1.2 domain contracts for Quran Mushaf, Multi-Tafsir, and Hadith
 * Knowledge Graph (`MKB-17`).
 *
 * SCOPE GUARDRAIL (`docs/09_feature_acceptance_tickets.md`):
 * Zero menu entries or UI stubs are added to v1.0 / v1.1 applications.
 */

export type QuranScriptMode = 'uthmani' | 'imlai';

export interface QuranAyahRef {
  surah: number; // 1..114
  ayah: number; // >= 1
  juz?: number; // 1..30
  hizb?: number; // 1..60
  page?: number; // 1..604 (Madani Mushaf)
}

export interface TafsirPreference {
  bookId: string;
  editionId: string;
  enabled: boolean;
  order: number;
}

export interface RawiBiography {
  rawiId: string;
  displayName: string;
  summary: string;
  jarhWaTadeel: string[];
  teachers: string[];
  students: string[];
  narrations: string[];
}

export interface SanadNode {
  rawiId: string;
  displayName: string;
  children: SanadNode[];
}

export interface TakhrijLink {
  sourceBookId: string;
  editionId: string;
  hadithNumber: string;
  volumeNo: number;
  printedPageNo: number;
}

export function isValidQuranAyahRef(ref: QuranAyahRef): boolean {
  if (!Number.isInteger(ref.surah) || ref.surah < 1 || ref.surah > 114) return false;
  if (!Number.isInteger(ref.ayah) || ref.ayah < 1) return false;
  if (ref.juz !== undefined && (!Number.isInteger(ref.juz) || ref.juz < 1 || ref.juz > 30)) {
    return false;
  }
  if (ref.hizb !== undefined && (!Number.isInteger(ref.hizb) || ref.hizb < 1 || ref.hizb > 60)) {
    return false;
  }
  if (ref.page !== undefined && (!Number.isInteger(ref.page) || ref.page < 1 || ref.page > 604)) {
    return false;
  }
  return true;
}

export function formatQuranCitationKey(ref: QuranAyahRef): string {
  if (!isValidQuranAyahRef(ref)) {
    throw new Error('Invalid Quran ayah reference');
  }
  const s = String(ref.surah).padStart(3, '0');
  const a = String(ref.ayah).padStart(3, '0');
  return `Q:${s}:${a}`;
}
