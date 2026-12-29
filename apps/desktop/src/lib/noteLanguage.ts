export type NoteLanguage = 'ur' | 'ar';

export interface NoteTypographySpec {
  lang: NoteLanguage;
  dir: 'rtl';
  fontFamily: string;
  fontSize: number;
  lineHeight: number;
  textAlign: 'right';
  unicodeBidi: 'plaintext';
}

const NOTE_LANG_STORAGE_KEY = 'mk_desktop_note_languages_v1';

// Letters used distinctly in Urdu orthography (not standard Arabic letters).
// Includes Urdu Heh Goal (ہ U+06C1), distinct from Arabic ه (U+0647) / ة (U+0629).
const URDU_SPECIFIC_PATTERN = /[ٹڈڑںےپچگھہ]/;

export function getNoteTypography(lang: NoteLanguage): NoteTypographySpec {
  if (lang === 'ar') {
    return {
      lang: 'ar',
      dir: 'rtl',
      fontFamily: 'var(--font-arabic-body)',
      fontSize: 18,
      lineHeight: 1.8,
      textAlign: 'right',
      unicodeBidi: 'plaintext',
    };
  }

  return {
    lang: 'ur',
    dir: 'rtl',
    fontFamily: 'var(--font-urdu-body)',
    fontSize: 18,
    lineHeight: 2.05,
    textAlign: 'right',
    unicodeBidi: 'plaintext',
  };
}

export function getNoteLanguageLabel(lang: NoteLanguage): string {
  return lang === 'ar' ? 'عربی' : 'اردو';
}

/**
 * Advisory-only hint for the Notes composer.
 * Never silently overwrites the user's explicit language selection.
 * Returns null whenever the text is empty or ambiguous (shared Arabic/Urdu script).
 */
export function suggestNoteLanguage(text: string): NoteLanguage | null {
  const trimmed = text.trim();
  if (!trimmed) return null;
  if (URDU_SPECIFIC_PATTERN.test(trimmed)) return 'ur';
  return null;
}

export function loadNoteLanguageMap(storage?: Pick<Storage, 'getItem'>): Record<string, NoteLanguage> {
  const store = storage ?? (typeof localStorage !== 'undefined' ? localStorage : undefined);
  if (!store) return {};
  try {
    const raw = store.getItem(NOTE_LANG_STORAGE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw) as unknown;
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return {};
    const result: Record<string, NoteLanguage> = {};
    for (const [key, value] of Object.entries(parsed)) {
      if (value === 'ur' || value === 'ar') {
        result[key] = value;
      }
    }
    return result;
  } catch {
    return {};
  }
}

export function saveNoteLanguage(
  noteId: string,
  lang: NoteLanguage,
  storage?: Pick<Storage, 'getItem' | 'setItem'>,
): Record<string, NoteLanguage> {
  const current = loadNoteLanguageMap(storage);
  const next = { ...current, [noteId]: lang };
  const store = storage ?? (typeof localStorage !== 'undefined' ? localStorage : undefined);
  if (store) {
    try {
      store.setItem(NOTE_LANG_STORAGE_KEY, JSON.stringify(next));
    } catch {
      // Ignore storage quota or restricted runtime errors.
    }
  }
  return next;
}

export function removeNoteLanguage(
  noteId: string,
  storage?: Pick<Storage, 'getItem' | 'setItem'>,
): Record<string, NoteLanguage> {
  const current = loadNoteLanguageMap(storage);
  if (!(noteId in current)) return current;
  const next = { ...current };
  delete next[noteId];
  const store = storage ?? (typeof localStorage !== 'undefined' ? localStorage : undefined);
  if (store) {
    try {
      store.setItem(NOTE_LANG_STORAGE_KEY, JSON.stringify(next));
    } catch {
      // Ignore storage quota or restricted runtime errors.
    }
  }
  return next;
}
