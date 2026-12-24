export type WebUiLang = 'ur' | 'ar' | 'en';

export interface WebUiStrings {
  readonly dir: 'rtl' | 'ltr';
  readonly uiFont: string;
  readonly accountButtonGuest: string;
  readonly accountButtonSignedIn: string;
  readonly accountButtonRevoked: string;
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
    devicesHeading: 'Connected devices',
    devicesEmpty: 'No connected devices found.',
    currentDeviceBadge: 'This browser',
    revokeDeviceButton: 'Sign out device',
    signOutButton: 'Sign out',
    errorGeneric: 'Could not complete the request. Please try again.',
    errorInvalidEmail: 'Please enter a valid email address.',
  },
};

export function getWebUiStrings(lang: WebUiLang): WebUiStrings {
  return STRINGS[lang] ?? STRINGS.ur;
}
