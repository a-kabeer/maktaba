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
  // Wave 2 Account, Sync & Gate 1 Guest Migration copy (zero technical jargon)
  accountButtonLabel: string;
  accountPanelTitle: string;
  closeLabel: string;
  modeGuest: string;
  modeLocalOnly: string;
  modeSynced: string;
  modeSignInNeeded: string;
  signInTitle: string;
  signInDescription: string;
  emailLabel: string;
  emailPlaceholder: string;
  sendCodeButton: string;
  verificationCodeLabel: string;
  verificationCodePlaceholder: string;
  verifyAndSignInButton: string;
  changeEmailButton: string;
  signOutButton: string;
  guestMigrationTitle: string;
  guestMigrationDescriptionPrefix: string;
  guestMigrationDescriptionSuffix: string;
  guestMigrationMoveButton: string;
  guestMigrationResumeButton: string;
  guestMigrationKeepSeparateButton: string;
  guestMigrationProgressPrefix: string;
  syncHeading: string;
  syncNowButton: string;
  syncPhaseIdle: string;
  syncPhasePushing: string;
  syncPhasePulling: string;
  syncPhaseRecovering: string;
  syncPhaseSynced: string;
  syncPhaseError: string;
  syncConflictNoticePrefix: string;
  syncConflictNoticeSuffix: string;
  deviceRevokedTitle: string;
  deviceRevokedBody: string;
  devicesHeading: string;
  devicesRefreshButton: string;
  devicesEmpty: string;
  deviceCurrentBadge: string;
  deviceRevokeButton: string;
  // Account Export & Permanent Deletion copy (ADR-001 v1.3, zero jargon)
  accountDeletedTitle: string;
  accountDeletedBody: string;
  accountDeletedDismissButton: string;
  exportSectionTitle: string;
  exportSectionDesc: string;
  exportRequestButton: string;
  exportRefreshButton: string;
  exportDownloadButton: string;
  exportStatusQueued: string;
  exportStatusReady: string;
  exportStatusFailed: string;
  exportStatusExpired: string;
  exportExpiresPrefix: string;
  deleteSectionTitle: string;
  deleteDisclosureBody: string;
  deleteConfirmCheckbox: string;
  deleteAccountButton: string;
  deleteReauthNotice: string;
  deleteSendCodeButton: string;
  deleteCodeLabel: string;
  deleteConfirmWithCodeButton: string;
  deleteCancelButton: string;
  errorInvalidInput: string;
  errorAuthFailed: string;
  errorNetwork: string;
  errorSyncFailed: string;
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
    accountButtonLabel: 'اکاؤنٹ',
    accountPanelTitle: 'اکاؤنٹ اور ہم آہنگی',
    closeLabel: 'بند کریں',
    modeGuest: 'مہمان',
    modeLocalOnly: 'مقامی محفوظ',
    modeSynced: 'ہم آہنگ',
    modeSignInNeeded: 'دوبارہ داخل ہوں',
    signInTitle: 'ای میل سے داخل ہوں',
    signInDescription:
      'اپنے نوٹس اور بک مارکس دیگر آلات پر محفوظ رکھنے کے لیے ای میل سے داخل ہوں۔ آپ بغیر اکاؤنٹ کے بھی مطالعہ جاری رکھ سکتے ہیں۔',
    emailLabel: 'ای میل پتہ',
    emailPlaceholder: 'name@example.com',
    sendCodeButton: 'تصدیقی کوڈ بھیجیں',
    verificationCodeLabel: 'تصدیقی کوڈ',
    verificationCodePlaceholder: '6 ہندسوں کا کوڈ',
    verifyAndSignInButton: 'تصدیق کریں اور داخل ہوں',
    changeEmailButton: 'ای میل تبدیل کریں',
    signOutButton: 'باہر نکلیں',
    guestMigrationTitle: 'اس کمپیوٹر پر محفوظ مواد موجود ہے',
    guestMigrationDescriptionPrefix: 'اس کمپیوٹر پر آپ کے ',
    guestMigrationDescriptionSuffix:
      ' مقامی نوٹس یا بک مارکس موجود ہیں۔ آپ کی اجازت کے بغیر کچھ بھی اکاؤنٹ میں شامل نہیں کیا جائے گا۔',
    guestMigrationMoveButton: 'اکاؤنٹ میں منتقل کریں',
    guestMigrationResumeButton: 'منتقلی جاری رکھیں',
    guestMigrationKeepSeparateButton: 'ابھی الگ رکھیں',
    guestMigrationProgressPrefix: 'منتقل شدہ: ',
    syncHeading: 'مواد کی ہم آہنگی',
    syncNowButton: 'ابھی ہم آہنگ کریں',
    syncPhaseIdle: 'ہم آہنگی کے لیے تیار',
    syncPhasePushing: 'تبدیلیاں محفوظ کی جا رہی ہیں…',
    syncPhasePulling: 'نئی تبدیلیاں حاصل کی جا رہی ہیں…',
    syncPhaseRecovering: 'مکمل فہرست تازہ کی جا رہی ہے…',
    syncPhaseSynced: 'تمام مواد تازہ اور محفوظ ہے',
    syncPhaseError: 'ہم آہنگی مکمل نہ ہو سکی',
    syncConflictNoticePrefix: 'محفوظ شدہ الگ نقول: ',
    syncConflictNoticeSuffix: ' نوٹس محفوظ رکھے گئے ہیں تاکہ کوئی تحریر ضائع نہ ہو۔',
    deviceRevokedTitle: 'اس آلے تک رسائی ختم کر دی گئی ہے',
    deviceRevokedBody:
      'آپ کے مقامی نوٹس اور بک مارکس اس کمپیوٹر پر محفوظ ہیں۔ ہم آہنگی دوبارہ شروع کرنے کے لیے دوبارہ داخل ہوں۔',
    devicesHeading: 'منسلک آلات',
    devicesRefreshButton: 'فہرست تازہ کریں',
    devicesEmpty: 'کوئی منسلک آلہ نہیں ملا۔',
    deviceCurrentBadge: 'یہ آلہ',
    deviceRevokeButton: 'رسائی ختم کریں',
    accountDeletedTitle: 'آپ کا اکاؤنٹ مستقل طور پر حذف کر دیا گیا ہے',
    accountDeletedBody:
      'آپ کا تمام کلاؤڈ ڈیٹا 24 گھنٹوں کے اندر ختم ہو جائے گا اور محفوظ بیک اپ 30 دن کے اندر خودکار طور پر مٹ جائیں گے۔ اس کمپیوٹر پر آپ کے مقامی نوٹس اور بک مارکس محفوظ ہیں۔',
    accountDeletedDismissButton: 'بطور مہمان جاری رکھیں',
    exportSectionTitle: 'اپنا ڈیٹا ڈاؤن لوڈ کریں',
    exportSectionDesc:
      'اپنے بُک مارکس، نوٹس، ہائی لائٹس اور محفوظ الماری کی فہرست کی نقل حاصل کریں۔',
    exportRequestButton: 'ڈیٹا کی نقل تیار کریں',
    exportRefreshButton: 'حالت تازہ کریں',
    exportDownloadButton: 'فائل ڈاؤن لوڈ کریں',
    exportStatusQueued: 'آپ کے ڈیٹا کی نقل تیار کی جا رہی ہے…',
    exportStatusReady: 'آپ کے ڈیٹا کی فائل ڈاؤن لوڈ کے لیے تیار ہے۔',
    exportStatusFailed: 'ڈیٹا کی نقل تیار نہ ہو سکی۔ براہِ کرم دوبارہ کوشش کریں۔',
    exportStatusExpired: 'یہ ڈاؤن لوڈ لنک ختم ہو چکا ہے۔ نئی درخواست بھیجیں۔',
    exportExpiresPrefix: 'میعاد ختم ہونے کا وقت:',
    deleteSectionTitle: 'اکاؤنٹ مستقل طور پر حذف کریں',
    deleteDisclosureBody:
      'اکاؤنٹ حذف کرنے کا عمل ناقابلِ واپسی ہے۔ آپ کا تمام کلاؤڈ ڈیٹا 24 گھنٹوں کے اندر حذف کر دیا جائے گا، جبکہ محفوظ بیک اپ 30 دن کے اندر خودکار طور پر ختم ہو جائیں گے۔ اس کمپیوٹر پر آپ کے مقامی نوٹس اور بک مارکس محفوظ رہیں گے۔',
    deleteConfirmCheckbox: 'میں سمجھتا/سمجھتی ہوں کہ یہ عمل مستقل ہے اور واپس نہیں ہو سکتا۔',
    deleteAccountButton: 'میرا اکاؤنٹ حذف کریں',
    deleteReauthNotice:
      'سیکیورٹی کے لیے گزشتہ 5 منٹ میں تازہ تصدیق ضروری ہے۔ اکاؤنٹ حذف کرنے کے لیے اپنی ای میل پر نیا تصدیقی کوڈ حاصل کریں۔',
    deleteSendCodeButton: 'تصدیقی کوڈ بھیجیں',
    deleteCodeLabel: '6 ہندسوں کا تصدیقی کوڈ درج کریں',
    deleteConfirmWithCodeButton: 'تصدیق کریں اور اکاؤنٹ حذف کریں',
    deleteCancelButton: 'منسوخ کریں',
    errorInvalidInput: 'براہِ کرم درست ای میل یا تصدیقی کوڈ درج کریں۔',
    errorAuthFailed: 'تصدیق مکمل نہ ہو سکی۔ براہِ کرم کوڈ چیک کریں اور دوبارہ کوشش کریں۔',
    errorNetwork: 'سرور سے رابطہ نہ ہو سکا۔ آپ آف لائن مطالعہ جاری رکھ سکتے ہیں۔',
    errorSyncFailed: 'ہم آہنگی کے دوران مسئلہ پیش آیا۔ براہِ کرم دوبارہ کوشش کریں۔',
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
    accountButtonLabel: 'الحساب',
    accountPanelTitle: 'الحساب والمزامنة',
    closeLabel: 'إغلاق',
    modeGuest: 'ضيف',
    modeLocalOnly: 'محفوظ محلياً',
    modeSynced: 'متزامن',
    modeSignInNeeded: 'يلزم الدخول مجدداً',
    signInTitle: 'الدخول بالبريد الإلكتروني',
    signInDescription:
      'سجّل دخولك لمزامنة ملاحظاتك وعلاماتك المرجعية عبر أجهزتك. يمكنك متابعة القراءة دون حساب.',
    emailLabel: 'البريد الإلكتروني',
    emailPlaceholder: 'name@example.com',
    sendCodeButton: 'إرسال رمز التحقق',
    verificationCodeLabel: 'رمز التحقق',
    verificationCodePlaceholder: 'رمز من 6 أرقام',
    verifyAndSignInButton: 'تحقق وسجّل الدخول',
    changeEmailButton: 'تغيير البريد',
    signOutButton: 'تسجيل الخروج',
    guestMigrationTitle: 'توجد بيانات محفوظة على هذا الجهاز',
    guestMigrationDescriptionPrefix: 'يحتوي هذا الجهاز على ',
    guestMigrationDescriptionSuffix:
      ' عنصر من الملاحظات أو العلامات المحلية. لن يُنقل أي شيء إلى حسابك دون موافقتك.',
    guestMigrationMoveButton: 'نقل إلى الحساب',
    guestMigrationResumeButton: 'استئناف النقل',
    guestMigrationKeepSeparateButton: 'إبقاؤها منفصلة حالياً',
    guestMigrationProgressPrefix: 'تم نقل: ',
    syncHeading: 'مزامنة البيانات',
    syncNowButton: 'مزامنة الآن',
    syncPhaseIdle: 'جاهز للمزامنة',
    syncPhasePushing: 'جاري حفظ التعديلات…',
    syncPhasePulling: 'جاري جلب التحديثات…',
    syncPhaseRecovering: 'جاري تحديث النسخة الكاملة…',
    syncPhaseSynced: 'جميع بياناتك محدّثة ومحفوظة',
    syncPhaseError: 'تعذّرت المزامنة',
    syncConflictNoticePrefix: 'تم حفظ نسخة مستقلة لـ ',
    syncConflictNoticeSuffix: ' ملاحظات حتى لا يضيع أي نص.',
    deviceRevokedTitle: 'تم إيقاف وصول هذا الجهاز',
    deviceRevokedBody:
      'ملاحظاتك وعلاماتك المحلية محفوظة على هذا الجهاز. سجّل دخولك مجدداً لاستئناف المزامنة.',
    devicesHeading: 'الأجهزة المرتبطة',
    devicesRefreshButton: 'تحديث القائمة',
    devicesEmpty: 'لا توجد أجهزة مرتبطة.',
    deviceCurrentBadge: 'هذا الجهاز',
    deviceRevokeButton: 'إلغاء الوصول',
    accountDeletedTitle: 'تم حذف حسابك نهائياً',
    accountDeletedBody:
      'ستُزال جميع بياناتك السحابية خلال 24 ساعة، وتنتهي النسخ الاحتياطية المشفّرة تلقائياً خلال 30 يوماً. تبقى ملاحظاتك وعلاماتك المحلية محفوظة على هذا الجهاز.',
    accountDeletedDismissButton: 'المتابعة كضيف',
    exportSectionTitle: 'تصدير بياناتك',
    exportSectionDesc:
      'اطلب نسخة من إشاراتك وملاحظاتك وتظليلاتك وقائمة مكتبتك المحفوظة.',
    exportRequestButton: 'طلب نسخة البيانات',
    exportRefreshButton: 'تحديث الحالة',
    exportDownloadButton: 'تنزيل الملف',
    exportStatusQueued: 'جارٍ تجهيز نسخة بياناتك…',
    exportStatusReady: 'ملف بياناتك جاهز للتنزيل.',
    exportStatusFailed: 'تعذر تجهيز ملف البيانات. يرجى المحاولة مجدداً.',
    exportStatusExpired: 'انتهت صلاحية رابط التنزيل. يرجى تقديم طلب جديد.',
    exportExpiresPrefix: 'تنتهي الصلاحية في:',
    deleteSectionTitle: 'حذف الحساب نهائياً',
    deleteDisclosureBody:
      'حذف الحساب إجراء دائم لا يمكن التراجع عنه. تُزال جميع بياناتك السحابية خلال 24 ساعة، وتنتهي النسخ الاحتياطية المشفّرة تلقائياً خلال 30 يوماً. تبقى ملاحظاتك وعلاماتك المحلية محفوظة على هذا الجهاز.',
    deleteConfirmCheckbox: 'أدرك أن هذا الإجراء دائم ولا يمكن التراجع عنه.',
    deleteAccountButton: 'حذف حسابي',
    deleteReauthNotice:
      'لأمان حسابك، يلزم تحقق حديث خلال آخر 5 دقائق. أرسل رمز تحقق جديداً إلى بريدك الإلكتروني لإتمام الحذف.',
    deleteSendCodeButton: 'إرسال رمز التحقق',
    deleteCodeLabel: 'أدخل رمز التحقق المكوّن من 6 أرقام',
    deleteConfirmWithCodeButton: 'تحقق واحذف الحساب نهائياً',
    deleteCancelButton: 'إلغاء',
    errorInvalidInput: 'يرجى إدخال بريد إلكتروني ورمز تحقق صحيحين.',
    errorAuthFailed: 'تعذّر التحقق. يرجى مراجعة الرمز والمحاولة مجدداً.',
    errorNetwork: 'تعذّر الاتصال بالخادم. يمكنك متابعة القراءة دون اتصال.',
    errorSyncFailed: 'حدث خطأ أثناء المزامنة. يرجى المحاولة مجدداً.',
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
    accountButtonLabel: 'Account',
    accountPanelTitle: 'Account & Sync',
    closeLabel: 'Close',
    modeGuest: 'Guest',
    modeLocalOnly: 'Local only',
    modeSynced: 'Synced',
    modeSignInNeeded: 'Sign in again',
    signInTitle: 'Sign in with email',
    signInDescription:
      'Sign in to keep your notes and bookmarks across devices. You can continue reading offline without an account.',
    emailLabel: 'Email address',
    emailPlaceholder: 'name@example.com',
    sendCodeButton: 'Send verification code',
    verificationCodeLabel: 'Verification code',
    verificationCodePlaceholder: '6-digit code',
    verifyAndSignInButton: 'Verify & sign in',
    changeEmailButton: 'Change email',
    signOutButton: 'Sign out',
    guestMigrationTitle: 'Local items found on this computer',
    guestMigrationDescriptionPrefix: 'You have ',
    guestMigrationDescriptionSuffix:
      ' local notes or bookmarks saved here. Nothing will be uploaded to your account without your choice.',
    guestMigrationMoveButton: 'Move to account',
    guestMigrationResumeButton: 'Resume transfer',
    guestMigrationKeepSeparateButton: 'Keep separate for now',
    guestMigrationProgressPrefix: 'Transferred: ',
    syncHeading: 'Cloud sync',
    syncNowButton: 'Sync now',
    syncPhaseIdle: 'Ready to sync',
    syncPhasePushing: 'Saving your changes…',
    syncPhasePulling: 'Checking for updates…',
    syncPhaseRecovering: 'Refreshing full library state…',
    syncPhaseSynced: 'Everything is up to date',
    syncPhaseError: 'Sync could not finish',
    syncConflictNoticePrefix: 'Kept a separate copy for ',
    syncConflictNoticeSuffix: ' conflicting note(s) so nothing was lost.',
    deviceRevokedTitle: 'Access for this device was revoked',
    deviceRevokedBody:
      'Your local notes and bookmarks remain safe on this computer. Sign in again to resume syncing.',
    devicesHeading: 'Connected devices',
    devicesRefreshButton: 'Refresh list',
    devicesEmpty: 'No connected devices found.',
    deviceCurrentBadge: 'This device',
    deviceRevokeButton: 'Revoke access',
    accountDeletedTitle: 'Your account has been permanently deleted',
    accountDeletedBody:
      'Your live cloud data is removed within 24 hours, and encrypted rolling backups expire automatically within 30 days. Your local notes and bookmarks on this computer remain safe.',
    accountDeletedDismissButton: 'Continue as guest',
    exportSectionTitle: 'Export your data',
    exportSectionDesc:
      'Download a copy of your bookmarks, notes, highlights, and saved shelf list.',
    exportRequestButton: 'Request data export',
    exportRefreshButton: 'Refresh status',
    exportDownloadButton: 'Download file',
    exportStatusQueued: 'Preparing your data export…',
    exportStatusReady: 'Your data export is ready to download.',
    exportStatusFailed: 'Could not prepare your export. Please try again.',
    exportStatusExpired: 'This download link has expired. Request a new export.',
    exportExpiresPrefix: 'Expires at:',
    deleteSectionTitle: 'Delete account permanently',
    deleteDisclosureBody:
      'Account deletion is permanent and cannot be undone. Your live cloud data is removed within 24 hours, and encrypted rolling backups expire within 30 days. Your local notes and bookmarks on this computer will remain safe.',
    deleteConfirmCheckbox: 'I understand this action is permanent and cannot be undone.',
    deleteAccountButton: 'Delete my account',
    deleteReauthNotice:
      'For your security, a fresh verification within the last 5 minutes is required before deleting your account. Send a new code to your email to confirm.',
    deleteSendCodeButton: 'Send verification code',
    deleteCodeLabel: 'Enter 6-digit verification code',
    deleteConfirmWithCodeButton: 'Verify & delete permanently',
    deleteCancelButton: 'Cancel',
    errorInvalidInput: 'Please enter a valid email address and verification code.',
    errorAuthFailed: 'Verification failed. Please check your code and try again.',
    errorNetwork: 'Could not reach the server. You can continue reading offline.',
    errorSyncFailed: 'Sync ran into a problem. Please try again.',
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
