export type UiLocale = 'ur' | 'ar' | 'en';

export interface UiLocaleOption {
  code: UiLocale;
  label: string;
  dir: 'rtl' | 'ltr';
}

export interface UiStrings {
  dir: 'rtl' | 'ltr';
  appTitle: string;
  statusOnline: string;
  statusOffline: string;
  refreshLabel: string;
  themeLabel: string;
  uiLanguageLabel: string;
  tabLibrary: string;
  tabReader: string;
  tabNotes: string;
  searchAriaLabel: string;
  searchPlaceholder: string;
  catalogLoading: string;
  catalogUnavailable: string;
  catalogEmpty: string;
  lastReadSaved: string;
  lastReadPagePrefix: string;
  bookmark: string;
  bookmarkSaved: string;
  copyCitation: string;
  citationCopied: string;
  footnotesHeading: string;
  notesHeading: string;
  noteLanguageLabel: string;
  noteSave: string;
  noteSaveChanges: string;
  noteSavedToast: string;
  noteSaveError: string;
  noteLoadError: string;
  noteDeleteError: string;
  bookmarkDeleteError: string;
  savedNotesHeading: string;
  noSavedNotes: string;
  bookmarksHeading: string;
  noBookmarks: string;
  deleteLabel: string;
  deleteNoteAria: string;
  deleteBookmarkAria: string;
  savedReferenceFallback: string;
  advisoryUrduHint: string;
  switchToLabelPrefix: string;
}

export const UI_LOCALES: readonly UiLocaleOption[] = [
  { code: 'ur', label: 'اردو', dir: 'rtl' },
  { code: 'ar', label: 'العربية', dir: 'rtl' },
  { code: 'en', label: 'English', dir: 'ltr' },
];

const UI_LOCALE_STORAGE_KEY = 'mk_desktop_ui_locale_v1';

const STRINGS: Record<UiLocale, UiStrings> = {
  ur: {
    dir: 'rtl',
    appTitle: 'مکتبۃ الکبیر',
    statusOnline: 'متصل',
    statusOffline: 'آف لائن',
    refreshLabel: 'تازہ کریں',
    themeLabel: 'تھیم',
    uiLanguageLabel: 'ایپ کی زبان',
    tabLibrary: 'کتب خانہ',
    tabReader: 'مطالعہ',
    tabNotes: 'نوٹس',
    searchAriaLabel: 'کتابیں تلاش کریں',
    searchPlaceholder: 'کتاب، مصنف یا زبان تلاش کریں…',
    catalogLoading: 'فہرست لوڈ ہو رہی ہے…',
    catalogUnavailable: 'فہرست دستیاب نہیں ہے۔',
    catalogEmpty: 'کوئی کتاب نہیں ملی۔',
    lastReadSaved: 'آخری مطالعہ محفوظ',
    lastReadPagePrefix: 'آخری مطالعہ: ص ',
    bookmark: 'بک مارک',
    bookmarkSaved: 'بک مارک محفوظ',
    copyCitation: 'حوالہ کاپی کریں',
    citationCopied: 'حوالہ کاپی ہو گیا',
    footnotesHeading: 'حواشی',
    notesHeading: 'نوٹس اور بک مارکس',
    noteLanguageLabel: 'نوٹ کی زبان',
    noteSave: 'نوٹ محفوظ کریں',
    noteSaveChanges: 'تبدیلی محفوظ کریں',
    noteSavedToast: 'نوٹ محفوظ ہو گیا۔',
    noteSaveError: 'نوٹ محفوظ نہ ہو سکا۔',
    noteLoadError: 'محفوظ شدہ تفصیلات لوڈ نہ ہو سکیں۔',
    noteDeleteError: 'نوٹ حذف نہ ہو سکا۔',
    bookmarkDeleteError: 'بک مارک حذف نہ ہو سکا۔',
    savedNotesHeading: 'محفوظ نوٹس',
    noSavedNotes: 'ابھی کوئی نوٹ محفوظ نہیں ہے۔',
    bookmarksHeading: 'بک مارکس',
    noBookmarks: 'ابھی کوئی بک مارک نہیں ہے۔',
    deleteLabel: 'حذف کریں',
    deleteNoteAria: 'نوٹ حذف کریں',
    deleteBookmarkAria: 'بک مارک حذف کریں',
    savedReferenceFallback: 'محفوظ حوالہ',
    advisoryUrduHint: 'اس متن میں اردو حروف شامل ہیں۔',
    switchToLabelPrefix: 'میں بدلیں: ',
  },
  ar: {
    dir: 'rtl',
    appTitle: 'مكتبة الكبير',
    statusOnline: 'متصل',
    statusOffline: 'غير متصل',
    refreshLabel: 'تحديث',
    themeLabel: 'المظهر',
    uiLanguageLabel: 'لغة الواجهة',
    tabLibrary: 'المكتبة',
    tabReader: 'القارئ',
    tabNotes: 'الملاحظات',
    searchAriaLabel: 'البحث في الكتب',
    searchPlaceholder: 'ابحث عن كتاب أو مؤلف أو لغة…',
    catalogLoading: 'جاري تحميل الفهرس…',
    catalogUnavailable: 'الفهرس غير متاح.',
    catalogEmpty: 'لم يتم العثور على كتب.',
    lastReadSaved: 'تم حفظ موضع القراءة',
    lastReadPagePrefix: 'آخر قراءة: ص ',
    bookmark: 'علامة مرجعية',
    bookmarkSaved: 'تم حفظ العلامة',
    copyCitation: 'نسخ الإحالة',
    citationCopied: 'تم نسخ الإحالة',
    footnotesHeading: 'الحواشي',
    notesHeading: 'الملاحظات والعلامات',
    noteLanguageLabel: 'لغة الملاحظة',
    noteSave: 'حفظ الملاحظة',
    noteSaveChanges: 'حفظ التعديلات',
    noteSavedToast: 'تم حفظ الملاحظة.',
    noteSaveError: 'تعذّر حفظ الملاحظة.',
    noteLoadError: 'تعذّر تحميل البيانات المحفوظة.',
    noteDeleteError: 'تعذّر حذف الملاحظة.',
    bookmarkDeleteError: 'تعذّر حذف العلامة المرجعية.',
    savedNotesHeading: 'الملاحظات المحفوظة',
    noSavedNotes: 'لا توجد ملاحظات محفوظة بعد.',
    bookmarksHeading: 'العلامات المرجعية',
    noBookmarks: 'لا توجد علامات مرجعية بعد.',
    deleteLabel: 'حذف',
    deleteNoteAria: 'حذف الملاحظة',
    deleteBookmarkAria: 'حذف العلامة المرجعية',
    savedReferenceFallback: 'مرجع محفوظ',
    advisoryUrduHint: 'يحتوي هذا النص على أحرف أردية.',
    switchToLabelPrefix: 'التبديل إلى: ',
  },
  en: {
    dir: 'ltr',
    appTitle: 'Maktabatul Kabeer',
    statusOnline: 'Online',
    statusOffline: 'Offline',
    refreshLabel: 'Refresh',
    themeLabel: 'Theme',
    uiLanguageLabel: 'UI Language',
    tabLibrary: 'Library',
    tabReader: 'Reader',
    tabNotes: 'Notes',
    searchAriaLabel: 'Search books',
    searchPlaceholder: 'Search by title, author, or language…',
    catalogLoading: 'Loading catalog…',
    catalogUnavailable: 'Catalog unavailable.',
    catalogEmpty: 'No books found.',
    lastReadSaved: 'Reading position saved',
    lastReadPagePrefix: 'Last read: p. ',
    bookmark: 'Bookmark',
    bookmarkSaved: 'Bookmarked',
    copyCitation: 'Copy citation',
    citationCopied: 'Citation copied',
    footnotesHeading: 'Footnotes',
    notesHeading: 'Notes & Bookmarks',
    noteLanguageLabel: 'Note language',
    noteSave: 'Save note',
    noteSaveChanges: 'Save changes',
    noteSavedToast: 'Note saved.',
    noteSaveError: 'Could not save note.',
    noteLoadError: 'Could not load saved items.',
    noteDeleteError: 'Could not delete note.',
    bookmarkDeleteError: 'Could not delete bookmark.',
    savedNotesHeading: 'Saved notes',
    noSavedNotes: 'No saved notes yet.',
    bookmarksHeading: 'Bookmarks',
    noBookmarks: 'No bookmarks yet.',
    deleteLabel: 'Delete',
    deleteNoteAria: 'Delete note',
    deleteBookmarkAria: 'Delete bookmark',
    savedReferenceFallback: 'Saved reference',
    advisoryUrduHint: 'This text contains Urdu-specific letters.',
    switchToLabelPrefix: 'Switch to ',
  },
};

export function getUiStrings(locale: UiLocale): UiStrings {
  return STRINGS[locale];
}

export function getUiLocaleDir(locale: UiLocale): 'rtl' | 'ltr' {
  return STRINGS[locale].dir;
}

export function isUiLocale(value: unknown): value is UiLocale {
  return value === 'ur' || value === 'ar' || value === 'en';
}

export function loadUiLocale(storage?: Pick<Storage, 'getItem'>): UiLocale {
  const store = storage ?? (typeof localStorage !== 'undefined' ? localStorage : undefined);
  if (!store) return 'ur';
  try {
    const raw = store.getItem(UI_LOCALE_STORAGE_KEY);
    return isUiLocale(raw) ? raw : 'ur';
  } catch {
    return 'ur';
  }
}

export function saveUiLocale(
  locale: UiLocale,
  storage?: Pick<Storage, 'setItem'>,
): UiLocale {
  const store = storage ?? (typeof localStorage !== 'undefined' ? localStorage : undefined);
  if (store) {
    try {
      store.setItem(UI_LOCALE_STORAGE_KEY, locale);
    } catch {
      // Ignore storage quota or restricted runtime errors.
    }
  }
  return locale;
}
