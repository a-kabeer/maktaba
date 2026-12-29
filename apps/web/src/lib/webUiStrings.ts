export type WebUiLang = 'ur' | 'ar' | 'en';

export interface WebUiStrings {
  readonly dir: 'rtl' | 'ltr';
  readonly uiFont: string;
  readonly accountButtonGuest: string;
  readonly accountButtonSignedIn: string;
  readonly accountButtonRevoked: string;
  readonly accountButtonDeleted: string;
  readonly drawerTitle: string;
  readonly closeLabel: string;
  readonly onlineOnlyNotice: string;
  readonly guestHeading: string;
  readonly guestSubtitle: string;
  readonly emailLabel: string;
  readonly emailPlaceholder: string;
  readonly sendCodeButton: string;
  readonly codeLabel: string;
  readonly codePlaceholder: string;
  readonly verifySignInButton: string;
  readonly changeEmailButton: string;
  readonly revokedTitle: string;
  readonly revokedBody: string;
  readonly signInAgainButton: string;
  readonly deletedTitle: string;
  readonly deletedBody: string;
  readonly deletedBackToGuestButton: string;
  readonly tabShelf: string;
  readonly tabPrivacy: string;
  readonly tabDevices: string;
  readonly syncNowButton: string;
  readonly syncingLabel: string;
  readonly syncedStatusPrefix: string;
  readonly shelfReadOnlyBanner: string;
  readonly shelfEmpty: string;
  readonly openReaderLabel: string;
  readonly annotationsHeading: string;
  readonly annotationsEmpty: string;
  readonly privacyAnnotationsTitle: string;
  readonly privacyAnnotationsDesc: string;
  readonly privacyHistoryTitle: string;
  readonly privacyHistoryDesc: string;
  readonly privacyDownloadsTitle: string;
  readonly privacyDownloadsDesc: string;
  readonly exportSectionTitle: string;
  readonly exportSectionDesc: string;
  readonly exportRequestButton: string;
  readonly exportRefreshButton: string;
  readonly exportDownloadButton: string;
  readonly exportStatusQueued: string;
  readonly exportStatusReady: string;
  readonly exportStatusFailed: string;
  readonly exportStatusExpired: string;
  readonly exportExpiresPrefix: string;
  readonly deleteSectionTitle: string;
  readonly deleteDisclosureBody: string;
  readonly deleteConfirmCheckbox: string;
  readonly deleteAccountButton: string;
  readonly deleteReauthNotice: string;
  readonly deleteSendCodeButton: string;
  readonly deleteCodeLabel: string;
  readonly deleteConfirmWithCodeButton: string;
  readonly deleteCancelButton: string;
  readonly devicesHeading: string;
  readonly devicesEmpty: string;
  readonly currentDeviceBadge: string;
  readonly revokeDeviceButton: string;
  readonly signOutButton: string;
  readonly errorGeneric: string;
  readonly errorInvalidEmail: string;
}

const STRINGS: Record<WebUiLang, WebUiStrings> = {
  ur: {
    dir: 'rtl',
    uiFont: 'var(--mk-font-arabic-ui)',
    accountButtonGuest: 'اکاؤنٹ',
    accountButtonSignedIn: 'میرا اکاؤنٹ',
    accountButtonRevoked: 'دوبارہ لاگ ان کریں',
    accountButtonDeleted: 'اکاؤنٹ حذف ہوگیا',
    drawerTitle: 'اکاؤنٹ اور ہم آہنگی',
    closeLabel: 'بند کریں',
    onlineOnlyNotice: 'ویب ورژن صرف آن لائن مطالعے کے لیے ہے۔',
    guestHeading: 'اپنے اکاؤنٹ میں لاگ ان کریں',
    guestSubtitle: 'اپنی محفوظ الماری، بُک مارکس اور نوٹس دوسرے آلات کے ساتھ ہم آہنگ دیکھیں۔',
    emailLabel: 'ای میل پتہ',
    emailPlaceholder: 'name@example.com',
    sendCodeButton: 'تصدیقی کوڈ بھیجیں',
    codeLabel: '6 ہندسوں کا تصدیقی کوڈ',
    codePlaceholder: '123456',
    verifySignInButton: 'تصدیق کریں اور لاگ ان ہوں',
    changeEmailButton: 'ای میل تبدیل کریں',
    revokedTitle: 'اس براؤزر کا سیشن ختم کر دیا گیا ہے',
    revokedBody: 'سیکیورٹی کے لیے آپ کا سیشن دوسرے آلے سے بند کر دیا گیا ہے۔ جاری رکھنے کے لیے دوبارہ لاگ ان کریں۔',
    signInAgainButton: 'دوبارہ لاگ ان کریں',
    deletedTitle: 'آپ کا اکاؤنٹ مستقل طور پر حذف کر دیا گیا ہے',
    deletedBody:
      'آپ کا تمام کلاؤڈ ڈیٹا 24 گھنٹوں کے اندر ختم ہو جائے گا اور محفوظ بیک اپ 30 دن کے اندر خودکار طور پر مٹ جائیں گے۔ آپ بطور مہمان مطالعہ جاری رکھ سکتے ہیں۔',
    deletedBackToGuestButton: 'بطور مہمان جاری رکھیں',
    tabShelf: 'میری الماری',
    tabPrivacy: 'رازداری',
    tabDevices: 'آلات',
    syncNowButton: 'ابھی تازہ کریں',
    syncingLabel: 'تازہ کاری جاری ہے…',
    syncedStatusPrefix: 'آخری تازہ کاری:',
    shelfReadOnlyBanner:
      'ویب پر میری الماری صرف دیکھنے کے لیے ہے۔ کتابیں شامل یا حذف کرنے کے لیے موبائل یا ڈیسک ٹاپ ایپ استعمال کریں۔',
    shelfEmpty: 'آپ کی الماری میں ابھی کوئی کتاب محفوظ نہیں۔',
    openReaderLabel: 'مطالعہ',
    annotationsHeading: 'ہم آہنگ بُک مارکس اور نوٹس',
    annotationsEmpty: 'ابھی کوئی بُک مارک یا نوٹ موجود نہیں۔',
    privacyAnnotationsTitle: 'نوٹس اور بُک مارکس کی ہم آہنگی',
    privacyAnnotationsDesc: 'آپ کے بُک مارکس، ہائی لائٹس اور نوٹس تمام آلات پر محفوظ رہیں۔',
    privacyHistoryTitle: 'مطالعے کی جگہ یاد رکھیں',
    privacyHistoryDesc: 'آخری پڑھا ہوا صفحہ دوسرے آلات پر خودکار طور پر کھلے۔',
    privacyDownloadsTitle: 'ڈاؤن لوڈ فہرست یاد رکھیں',
    privacyDownloadsDesc: 'نئے آلے پر پرانی کتابیں آسانی سے بحال کرنے کے لیے فہرست محفوظ رہے۔',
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
      'اکاؤنٹ حذف کرنے کا عمل ناقابلِ واپسی ہے۔ آپ کا تمام کلاؤڈ ڈیٹا 24 گھنٹوں کے اندر حذف کر دیا جائے گا، جبکہ محفوظ بیک اپ 30 دن کے اندر خودکار طور پر ختم ہو جائیں گے۔',
    deleteConfirmCheckbox: 'میں سمجھتا/سمجھتی ہوں کہ یہ عمل مستقل ہے اور واپس نہیں ہو سکتا۔',
    deleteAccountButton: 'میرا اکاؤنٹ حذف کریں',
    deleteReauthNotice:
      'سیکیورٹی کے لیے گزشتہ 5 منٹ میں تازہ تصدیق ضروری ہے۔ اکاؤنٹ حذف کرنے کے لیے اپنی ای میل پر نیا تصدیقی کوڈ حاصل کریں۔',
    deleteSendCodeButton: 'تصدیقی کوڈ بھیجیں',
    deleteCodeLabel: '6 ہندسوں کا تصدیقی کوڈ درج کریں',
    deleteConfirmWithCodeButton: 'تصدیق کریں اور اکاؤنٹ حذف کریں',
    deleteCancelButton: 'منسوخ کریں',
    devicesHeading: 'منسلک آلات',
    devicesEmpty: 'کوئی منسلک آلہ نہیں ملا۔',
    currentDeviceBadge: 'یہ براؤزر',
    revokeDeviceButton: 'لاگ آؤٹ کروائیں',
    signOutButton: 'لاگ آؤٹ کریں',
    errorGeneric: 'کارروائی مکمل نہ ہو سکی۔ براہِ کرم دوبارہ کوشش کریں۔',
    errorInvalidEmail: 'براہِ کرم درست ای میل پتہ درج کریں۔',
  },
  ar: {
    dir: 'rtl',
    uiFont: 'var(--mk-font-arabic-ui)',
    accountButtonGuest: 'الحساب',
    accountButtonSignedIn: 'حسابي',
    accountButtonRevoked: 'أعد تسجيل الدخول',
    accountButtonDeleted: 'تم حذف الحساب',
    drawerTitle: 'الحساب والمزامنة',
    closeLabel: 'إغلاق',
    onlineOnlyNotice: 'نسخة الويب مخصصة للقراءة عبر الإنترنت فقط.',
    guestHeading: 'تسجيل الدخول إلى حسابك',
    guestSubtitle: 'اعرض مكتبتك السحابية وإشاراتك وملاحظاتك المتزامنة عبر أجهزتك.',
    emailLabel: 'البريد الإلكتروني',
    emailPlaceholder: 'name@example.com',
    sendCodeButton: 'إرسال رمز التحقق',
    codeLabel: 'رمز التحقق المكوّن من 6 أرقام',
    codePlaceholder: '123456',
    verifySignInButton: 'تحقق وسجّل الدخول',
    changeEmailButton: 'تغيير البريد الإلكتروني',
    revokedTitle: 'تم إنهاء جلسة هذا المتصفح',
    revokedBody: 'تم تسجيل خروج هذا المتصفح من جهاز آخر حفاظاً على أمان حسابك. يرجى تسجيل الدخول مجدداً.',
    signInAgainButton: 'تسجيل الدخول مجدداً',
    deletedTitle: 'تم حذف حسابك نهائياً',
    deletedBody:
      'ستُزال جميع بياناتك السحابية خلال 24 ساعة، وتنتهي النسخ الاحتياطية المشفّرة تلقائياً خلال 30 يوماً. يمكنك متابعة القراءة كضيف.',
    deletedBackToGuestButton: 'المتابعة كضيف',
    tabShelf: 'مكتبتي',
    tabPrivacy: 'الخصوصية',
    tabDevices: 'الأجهزة',
    syncNowButton: 'مزامنة الآن',
    syncingLabel: 'جارٍ التحديث…',
    syncedStatusPrefix: 'آخر تحديث:',
    shelfReadOnlyBanner:
      'المكتبة السحابية على الويب للعرض فقط. لإضافة الكتب أو إزالتها استخدم تطبيق الهاتف أو سطح المكتب.',
    shelfEmpty: 'لا توجد كتب محفوظة في مكتبتك حالياً.',
    openReaderLabel: 'قراءة',
    annotationsHeading: 'الإشارات والملاحظات المتزامنة',
    annotationsEmpty: 'لا توجد إشارات أو ملاحظات بعد.',
    privacyAnnotationsTitle: 'مزامنة الملاحظات والإشارات',
    privacyAnnotationsDesc: 'حفظ الإشارات والتظليلات والملاحظات عبر أجهزتك.',
    privacyHistoryTitle: 'مزامنة موضع القراءة',
    privacyHistoryDesc: 'متابعة القراءة من آخر صفحة توقفت عندها.',
    privacyDownloadsTitle: 'تذكّر قائمة التنزيلات',
    privacyDownloadsDesc: 'الاحتفاظ بقائمة الكتب لتسهيل الاستعادة على جهاز جديد.',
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
      'حذف الحساب إجراء دائم لا يمكن التراجع عنه. تُزال جميع بياناتك السحابية خلال 24 ساعة، وتنتهي النسخ الاحتياطية المشفّرة تلقائياً خلال 30 يوماً.',
    deleteConfirmCheckbox: 'أدرك أن هذا الإجراء دائم ولا يمكن التراجع عنه.',
    deleteAccountButton: 'حذف حسابي',
    deleteReauthNotice:
      'لأمان حسابك، يلزم تحقق حديث خلال آخر 5 دقائق. أرسل رمز تحقق جديداً إلى بريدك الإلكتروني لإتمام الحذف.',
    deleteSendCodeButton: 'إرسال رمز التحقق',
    deleteCodeLabel: 'أدخل رمز التحقق المكوّن من 6 أرقام',
    deleteConfirmWithCodeButton: 'تحقق واحذف الحساب نهائياً',
    deleteCancelButton: 'إلغاء',
    devicesHeading: 'الأجهزة المتصلة',
    devicesEmpty: 'لم يتم العثور على أجهزة متصلة.',
    currentDeviceBadge: 'هذا المتصفح',
    revokeDeviceButton: 'تسجيل الخروج',
    signOutButton: 'تسجيل الخروج',
    errorGeneric: 'تعذر إتمام الطلب. يرجى المحاولة مرة أخرى.',
    errorInvalidEmail: 'يرجى إدخال بريد إلكتروني صحيح.',
  },
  en: {
    dir: 'ltr',
    uiFont: 'var(--mk-font-english)',
    accountButtonGuest: 'Account',
    accountButtonSignedIn: 'My Account',
    accountButtonRevoked: 'Sign in again',
    accountButtonDeleted: 'Account deleted',
    drawerTitle: 'Account & Sync',
    closeLabel: 'Close',
    onlineOnlyNotice: 'Web edition is online-only.',
    guestHeading: 'Sign in to your account',
    guestSubtitle: 'View your synced Cloud Shelf, bookmarks, and notes across your devices.',
    emailLabel: 'Email address',
    emailPlaceholder: 'name@example.com',
    sendCodeButton: 'Send verification code',
    codeLabel: '6-digit verification code',
    codePlaceholder: '123456',
    verifySignInButton: 'Verify & sign in',
    changeEmailButton: 'Use a different email',
    revokedTitle: 'This browser session was ended',
    revokedBody: 'This browser was signed out from another device. Please sign in again to continue.',
    signInAgainButton: 'Sign in again',
    deletedTitle: 'Your account has been permanently deleted',
    deletedBody:
      'Your live cloud data is removed within 24 hours, and encrypted rolling backups expire automatically within 30 days. You can continue reading as a guest.',
    deletedBackToGuestButton: 'Continue as guest',
    tabShelf: 'My Shelf',
    tabPrivacy: 'Privacy',
    tabDevices: 'Devices',
    syncNowButton: 'Sync now',
    syncingLabel: 'Syncing…',
    syncedStatusPrefix: 'Last synced:',
    shelfReadOnlyBanner:
      'Cloud Shelf is view-only on the web. Use the mobile or desktop app to add or remove books.',
    shelfEmpty: 'No books are saved to your shelf yet.',
    openReaderLabel: 'Read',
    annotationsHeading: 'Synced bookmarks & notes',
    annotationsEmpty: 'No synced bookmarks or notes yet.',
    privacyAnnotationsTitle: 'Sync bookmarks & notes',
    privacyAnnotationsDesc: 'Keep your bookmarks, highlights, and notes synced across devices.',
    privacyHistoryTitle: 'Sync reading progress',
    privacyHistoryDesc: 'Continue from your last read page on any device.',
    privacyDownloadsTitle: 'Remember download list',
    privacyDownloadsDesc: 'Keep your downloaded book list to make restoring on a new device easier.',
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
      'Account deletion is permanent and cannot be undone. Your live cloud data is removed within 24 hours, and encrypted rolling backups expire within 30 days.',
    deleteConfirmCheckbox: 'I understand this action is permanent and cannot be undone.',
    deleteAccountButton: 'Delete my account',
    deleteReauthNotice:
      'For your security, a fresh verification within the last 5 minutes is required before deleting your account. Send a new code to your email to confirm.',
    deleteSendCodeButton: 'Send verification code',
    deleteCodeLabel: 'Enter 6-digit verification code',
    deleteConfirmWithCodeButton: 'Verify & delete permanently',
    deleteCancelButton: 'Cancel',
    devicesHeading: 'Connected devices',
    devicesEmpty: 'No connected devices found.',
    currentDeviceBadge: 'This browser',
    revokeDeviceButton: 'Sign out device',
    signOutButton: 'Sign out',
    errorGeneric: 'Could not complete the request. Please try again.',
    errorInvalidEmail: 'Please enter a valid email address.',
  },
};

export const WEB_UI_LANG_STORAGE_KEY = 'mk-ui-lang';

export function isWebUiLang(value: string | null | undefined): value is WebUiLang {
  return value === 'ur' || value === 'ar' || value === 'en';
}

export function readStoredWebUiLang(): WebUiLang {
  if (typeof window === 'undefined') return 'ur';
  try {
    const raw = window.localStorage.getItem(WEB_UI_LANG_STORAGE_KEY);
    return isWebUiLang(raw) ? raw : 'ur';
  } catch {
    return 'ur';
  }
}

export function writeStoredWebUiLang(lang: WebUiLang): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.setItem(WEB_UI_LANG_STORAGE_KEY, lang);
  } catch {
    // Ignore storage quota/privacy-mode errors.
  }
}

export function getWebUiStrings(lang: WebUiLang): WebUiStrings {
  return STRINGS[lang] ?? STRINGS.ur;
}
