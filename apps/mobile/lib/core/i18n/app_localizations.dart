import 'package:flutter/widgets.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';

/// Numeral style preference for citations (`حوالہ`) and UI counters (`T-019`).
enum CitationNumeralStyle { western, arabicIndic }

const _arabicIndicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

String formatNumerals(int value, CitationNumeralStyle style) {
  final western = value.toString();
  if (style == CitationNumeralStyle.western) return western;
  final buf = StringBuffer();
  for (final codeUnit in western.codeUnits) {
    if (codeUnit >= 48 && codeUnit <= 57) {
      buf.write(_arabicIndicDigits[codeUnit - 48]);
    } else {
      buf.writeCharCode(codeUnit);
    }
  }
  return buf.toString();
}

/// CLDR plural category resolution supporting Arabic's 6 forms (`zero`, `one`,
/// `two`, `few`, `many`, `other`) plus Urdu & English (`one`, `other`).
enum CldrPluralCategory { zero, one, two, few, many, other }

CldrPluralCategory resolveCldrPluralCategory(String localeCode, int count) {
  if (localeCode == 'ar') {
    if (count == 0) return CldrPluralCategory.zero;
    if (count == 1) return CldrPluralCategory.one;
    if (count == 2) return CldrPluralCategory.two;
    final mod100 = count % 100;
    if (mod100 >= 3 && mod100 <= 10) return CldrPluralCategory.few;
    if (mod100 >= 11 && mod100 <= 99) return CldrPluralCategory.many;
    return CldrPluralCategory.other;
  }
  return count == 1 ? CldrPluralCategory.one : CldrPluralCategory.other;
}

/// ICU-backed localization & logical direction helper (`T-019`, `M-02`).
class AppLocalizations {
  const AppLocalizations(this.localeCode);

  final String localeCode; // 'ar' | 'ur' | 'en'

  TextDirection get textDirection => (localeCode == 'ar' || localeCode == 'ur')
      ? TextDirection.rtl
      : TextDirection.ltr;

  String get appTitle => switch (localeCode) {
    'ur' => 'مکتبۃ الکبیر',
    'ar' => 'مكتبة الكبير',
    _ => 'Maktabatul Kabeer',
  };

  String get libraryLabel => switch (localeCode) {
    'ur' => 'مکتبہ',
    'ar' => 'المكتبة',
    _ => 'Library',
  };

  String get searchLabel => switch (localeCode) {
    'ur' => 'تلاش',
    'ar' => 'البحث',
    _ => 'Search',
  };

  String get readerLabel => switch (localeCode) {
    'ur' => 'مطالعہ',
    'ar' => 'القراءة',
    _ => 'Reader',
  };

  String get notesSettingsLabel => switch (localeCode) {
    'ur' => 'نوٹس و ترتیبات',
    'ar' => 'الملاحظات والإعدادات',
    _ => 'Notes / Settings',
  };

  String get savedItemsTitle => switch (localeCode) {
    'ur' => 'محفوظات',
    'ar' => 'المحفوظات',
    _ => 'Saved items',
  };

  String get notesTitle => switch (localeCode) {
    'ur' => 'نوٹس',
    'ar' => 'الملاحظات',
    _ => 'Notes',
  };

  String get highlightsTitle => switch (localeCode) {
    'ur' => 'نمایاں عبارات',
    'ar' => 'التمييزات',
    _ => 'Highlights',
  };

  String get recentReadingTitle => switch (localeCode) {
    'ur' => 'حالیہ مطالعہ',
    'ar' => 'القراءة الأخيرة',
    _ => 'Recent reading',
  };

  String get lastCitationTitle => switch (localeCode) {
    'ur' => 'آخری حوالہ',
    'ar' => 'آخر عزو',
    _ => 'Last citation',
  };

  String get autosaveSessionName => switch (localeCode) {
    'ur' => 'خودکار محفوظ نشست',
    'ar' => 'جلسة محفوظة تلقائياً',
    _ => 'Autosaved session',
  };

  String get unknownBookLabel => switch (localeCode) {
    'ur' => 'نامعلوم کتاب',
    'ar' => 'كتاب غير معروف',
    _ => 'Unknown book',
  };

  String get highlightFallbackLabel => switch (localeCode) {
    'ur' => 'نمایاں عبارت',
    'ar' => 'عبارة مميّزة',
    _ => 'Highlighted passage',
  };

  String get addNoteLabel => switch (localeCode) {
    'ur' => 'نوٹ لکھیں',
    'ar' => 'إضافة ملاحظة',
    _ => 'Add note',
  };

  String get addHighlightLabel => switch (localeCode) {
    'ur' => 'عبارت نمایاں کریں',
    'ar' => 'تمييز العبارة',
    _ => 'Highlight selection',
  };

  String get noteHint => switch (localeCode) {
    'ur' => 'اپنا نوٹ یہاں لکھیں…',
    'ar' => 'اكتب ملاحظتك هنا…',
    _ => 'Write your note…',
  };

  String get saveLabel => switch (localeCode) {
    'ur' => 'محفوظ کریں',
    'ar' => 'حفظ',
    _ => 'Save',
  };

  String get cancelLabel => switch (localeCode) {
    'ur' => 'منسوخ',
    'ar' => 'إلغاء',
    _ => 'Cancel',
  };

  String get deleteLabel => switch (localeCode) {
    'ur' => 'حذف کریں',
    'ar' => 'حذف',
    _ => 'Delete',
  };

  String get emptyBookmarksMessage => switch (localeCode) {
    'ur' => 'ابھی کوئی نشان زد مقام محفوظ نہیں۔',
    'ar' => 'لا توجد علامات محفوظّة بعد.',
    _ => 'No bookmarks yet.',
  };

  String get emptyNotesMessage => switch (localeCode) {
    'ur' => 'ابھی کوئی نوٹ محفوظ نہیں۔',
    'ar' => 'لا توجد ملاحظات بعد.',
    _ => 'No notes yet.',
  };

  String get emptyHighlightsMessage => switch (localeCode) {
    'ur' => 'ابھی کوئی عبارت نمایاں نہیں کی گئی۔',
    'ar' => 'لا توجد عبارات مميّزة بعد.',
    _ => 'No highlights yet.',
  };

  String get emptyReadingMessage => switch (localeCode) {
    'ur' => 'مطالعے کی کوئی نشست ابھی محفوظ نہیں۔',
    'ar' => 'لا توجد جلسة قراءة محفوظّة بعد.',
    _ => 'No reading session saved yet.',
  };

  String get noMatchingBooksMessage => switch (localeCode) {
    'ur' => 'کوئی نتیجہ نہیں ملا۔',
    'ar' => 'لم يتم العثور على نتائج.',
    _ => 'No matching results.',
  };

  String get noteSavedMessage => switch (localeCode) {
    'ur' => 'نوٹ محفوظ ہو گیا۔',
    'ar' => 'تم حفظ الملاحظة.',
    _ => 'Note saved.',
  };

  String get highlightSavedMessage => switch (localeCode) {
    'ur' => 'عبارت نمایاں کر دی گئی۔',
    'ar' => 'تم تمييز العبارة.',
    _ => 'Highlight saved.',
  };

  String get citationCopiedMessage => switch (localeCode) {
    'ur' => 'حوالہ کاپی ہو گیا۔',
    'ar' => 'تم نسخ العزو.',
    _ => 'Citation copied.',
  };

  String get resumeReadingLabel => switch (localeCode) {
    'ur' => 'مطالعہ جاری رکھیں',
    'ar' => 'متابعة القراءة',
    _ => 'Resume reading',
  };

  String get storageLoadingMessage => switch (localeCode) {
    'ur' => 'محفوظات کھولی جا رہی ہیں…',
    'ar' => 'جارٍ فتح المحفوظات…',
    _ => 'Opening saved items…',
  };

  String get storageFailedMessage => switch (localeCode) {
    'ur' => 'محفوظات نہیں کھل سکیں۔ ایپ دوبارہ کھولیں۔',
    'ar' => 'تعذر فتح المحفوظات. أعد تشغيل التطبيق.',
    _ => 'Saved items could not be opened. Please restart the app.',
  };

  String get searchHint => switch (localeCode) {
    'ur' => 'کتاب یا عبارت تلاش کریں…',
    'ar' => 'ابحث في الكتب أو النصوص…',
    _ => 'Search books or passages…',
  };

  String get exactSearchLabel => switch (localeCode) {
    'ur' => 'عین عبارت',
    'ar' => 'مطابقة تامة',
    _ => 'Exact',
  };

  String get broadSearchLabel => switch (localeCode) {
    'ur' => 'وسیع تلاش',
    'ar' => 'بحث موسعة',
    _ => 'Broad',
  };

  String get searchFailedMessage => switch (localeCode) {
    'ur' => 'تلاش مکمل نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
    'ar' => 'تعذر إكمال البحث. حاول مرة أخرى.',
    _ => 'Search could not be completed. Please try again.',
  };

  String get previousPageLabel => switch (localeCode) {
    'ur' => 'پچھلا صفحہ',
    'ar' => 'الصفحة السابقة',
    _ => 'Previous page',
  };

  String get nextPageLabel => switch (localeCode) {
    'ur' => 'اگلا صفحہ',
    'ar' => 'الصفحة التالية',
    _ => 'Next page',
  };

  String get zoomInLabel => switch (localeCode) {
    'ur' => 'بڑا کریں',
    'ar' => 'تكبير',
    _ => 'Zoom in',
  };

  String get zoomOutLabel => switch (localeCode) {
    'ur' => 'چھوٹا کریں',
    'ar' => 'تصغير',
    _ => 'Zoom out',
  };

  String get onlineLabel => switch (localeCode) {
    'ur' => 'آن لائن',
    'ar' => 'متصل',
    _ => 'Online',
  };

  String get offlineLabel => switch (localeCode) {
    'ur' => 'آف لائن',
    'ar' => 'غير متصل',
    _ => 'Offline',
  };

  String get refreshStatusLabel => switch (localeCode) {
    'ur' => 'تازہ کریں',
    'ar' => 'تحديث',
    _ => 'Refresh',
  };

  String get syncConflictMessage => switch (localeCode) {
    'ur' => 'دونوں تبدیلیاں محفوظ کر لی گئی ہیں',
    'ar' => 'تم حفظ كلا التعديلين',
    _ => 'Both versions have been saved',
  };

  String get safeSignOutUnsyncedMessage => switch (localeCode) {
    'ur' => 'کچھ تبدیلیاں ابھی محفوظ نہیں ہوئیں۔ پہلے آن لائن محفوظ کریں؟',
    'ar' => 'بعض التعديلات لم تُحفظ بعد. هل تريد الحفظ عبر الإنترنت أولاً؟',
    _ => 'Some changes are not backed up yet. Back up online first?',
  };

  String get safeSignOutCleanMessage => switch (localeCode) {
    'ur' => 'آپ کی تمام محفوظات اس آلے پر محفوظ ہیں۔',
    'ar' => 'جميع محفوظاتك بأمان على هذا الجهاز.',
    _ => 'All your saved items are safe on this device.',
  };

  String get offlineModeMessage => switch (localeCode) {
    'ur' => 'انٹرنیٹ دستیاب نہیں — محفوظ کتب بدستور دستیاب ہیں',
    'ar' => 'لا يتوفر اتصال بالإنترنت — الكتب المحفوظة متاحة كالمعتاد',
    _ => 'No internet connection — downloaded books remain available',
  };

  String get downloadFailedMessage => switch (localeCode) {
    'ur' => 'کتاب ڈاؤن لوڈ نہیں ہو سکی — دوبارہ کوشش کریں',
    'ar' => 'تعذر تنزيل الكتاب — حاول مرة أخرى',
    _ => 'Book could not be downloaded — please try again',
  };

  // Wave 2 Step 1: Account, Sync, Devices & Gate 1 Guest Migration copy (zero jargon)
  String get accountAndSyncTitle => switch (localeCode) {
    'ur' => 'اکاؤنٹ اور آن لائن محفوظات',
    'ar' => 'الحساب والمزامنة',
    _ => 'Account & Sync',
  };

  String get guestModeBadge => switch (localeCode) {
    'ur' => 'مہمان',
    'ar' => 'زائر',
    _ => 'Guest',
  };

  String get localOnlyAccountBadge => switch (localeCode) {
    'ur' => 'صرف مقامی',
    'ar' => 'محلي فقط',
    _ => 'Local only',
  };

  String get syncedAccountBadge => switch (localeCode) {
    'ur' => 'ہم آہنگ',
    'ar' => 'متزامن',
    _ => 'Synced',
  };

  String get signInDescription => switch (localeCode) {
    'ur' =>
        'اپنے نوٹس اور نشان زد مقامات دوسرے آلات پر محفوظ رکھنے کے لیے ای میل سے داخل ہوں۔',
    'ar' =>
        'سجّل الدخول بالبريد الإلكتروني لحفظ ملاحظاتك وعلاماتك عبر أجهزتك.',
    _ => 'Sign in with email to back up your notes and bookmarks across devices.',
  };

  String get signInWithEmailLabel => switch (localeCode) {
    'ur' => 'ای میل سے داخل ہوں',
    'ar' => 'تسجيل الدخول بالبريد الإلكتروني',
    _ => 'Sign in with email',
  };

  String get emailLabel => switch (localeCode) {
    'ur' => 'ای میل',
    'ar' => 'البريد الإلكتروني',
    _ => 'Email',
  };

  String get otpCodeLabel => switch (localeCode) {
    'ur' => 'چھ ہندسوں کا تصدیقی کوڈ',
    'ar' => 'رمز التحقق من 6 أرقام',
    _ => '6-digit verification code',
  };

  String get sendVerificationCodeLabel => switch (localeCode) {
    'ur' => 'تصدیقی کوڈ بھیجیں',
    'ar' => 'إرسال رمز التحقق',
    _ => 'Send verification code',
  };

  String get verifyCodeLabel => switch (localeCode) {
    'ur' => 'تصدیق کریں اور داخل ہوں',
    'ar' => 'تأكيد وتسجيل الدخول',
    _ => 'Verify & Sign in',
  };

  String get signOutLabel => switch (localeCode) {
    'ur' => 'سائن آؤٹ',
    'ar' => 'تسجيل الخروج',
    _ => 'Sign out',
  };

  String get guestMigrationTitle => switch (localeCode) {
    'ur' => 'مہمان محفوظات منتقل کریں؟',
    'ar' => 'نقل محفوظات الزائر؟',
    _ => 'Transfer guest items?',
  };

  String get resumeGuestMigrationTitle => switch (localeCode) {
    'ur' => 'ادھوری منتقلی مکمل کریں',
    'ar' => 'إكمال النقل المتوقف',
    _ => 'Resume interrupted transfer',
  };

  String guestMigrationDescription(
    int count, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final n = formatNumerals(count, numeralStyle);
    return switch (localeCode) {
      'ur' =>
          'اس آلے پر مہمان حالت میں $n محفوظات موجود ہیں۔ کیا آپ انہیں اپنے اکاؤنٹ میں منتقل کرنا چاہتے ہیں؟',
      'ar' =>
          'توجد $n محفوظات في وضع الزائر على هذا الجهاز. هل تريد نقلها إلى حسابك؟',
      _ =>
          'You have $n saved guest items on this device. Would you like to transfer them to your account?',
    };
  }

  String get resumeGuestMigrationDescription => switch (localeCode) {
    'ur' =>
        'پچھلی منتقلی مکمل نہیں ہو سکی تھی۔ محفوظ طریقے سے وہیں سے جاری رکھیں۔',
    'ar' => 'لم يكتمل النقل السابق. يمكنك استئنافه بأمان من حيث توقف.',
    _ => 'Your previous transfer was interrupted. Resume safely without duplicates.',
  };

  String get migrateGuestDataActionLabel => switch (localeCode) {
    'ur' => 'محفوظات منتقل کریں',
    'ar' => 'نقل المحفوظات',
    _ => 'Transfer items',
  };

  String get resumeMigrationActionLabel => switch (localeCode) {
    'ur' => 'منتقلی مکمل کریں',
    'ar' => 'إكمال النقل',
    _ => 'Resume transfer',
  };

  String get keepLocalOnlyActionLabel => switch (localeCode) {
    'ur' => 'ابھی الگ رکھیں',
    'ar' => 'إبقاؤها منفصلة حالياً',
    _ => 'Keep separate for now',
  };

  String migrationCompletedMessage(
    int count, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final n = formatNumerals(count, numeralStyle);
    return switch (localeCode) {
      'ur' => '$n محفوظات بحفاظت اکاؤنٹ میں منتقل ہو گئیں۔',
      'ar' => 'تم نقل $n من المحفوظات إلى حسابك بأمان.',
      _ => '$n items safely transferred to your account.',
    };
  }

  String get syncNowLabel => switch (localeCode) {
    'ur' => 'ابھی ہم آہنگ کریں',
    'ar' => 'مزامنة الآن',
    _ => 'Sync now',
  };

  String get syncReadyMessage => switch (localeCode) {
    'ur' => 'ہم آہنگی کے لیے تیار',
    'ar' => 'جاهز للمزامنة',
    _ => 'Ready to sync',
  };

  String get syncPushingMessage => switch (localeCode) {
    'ur' => 'تبدیلیاں بھیجی جا رہی ہیں…',
    'ar' => 'جارٍ رفع التغييرات…',
    _ => 'Sending changes…',
  };

  String get syncPullingMessage => switch (localeCode) {
    'ur' => 'نئی محفوظات حاصل کی جا رہی ہیں…',
    'ar' => 'جارٍ تنزيل التحديثات…',
    _ => 'Fetching updates…',
  };

  String get syncSnapshotRecoveryMessage => switch (localeCode) {
    'ur' => 'مکمل محفوظات تازہ کی جا رہی ہیں…',
    'ar' => 'جارٍ استعادة النسخة الكاملة…',
    _ => 'Refreshing full backup…',
  };

  String syncCompletedMessage(
    int revision, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final n = formatNumerals(revision, numeralStyle);
    return switch (localeCode) {
      'ur' => 'تمام محفوظات تازہ ہیں (نسخہ $n)',
      'ar' => 'تمت المزامنة بنجاح (الإصدار $n)',
      _ => 'All saved items are up to date (rev $n)',
    };
  }

  String get syncFailedMessage => switch (localeCode) {
    'ur' => 'ہم آہنگی مکمل نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
    'ar' => 'تعذرت المزامنة. حاول مرة أخرى.',
    _ => 'Sync could not be completed. Please try again.',
  };

  String get syncPausedLocalOnlyMessage => switch (localeCode) {
    'ur' => 'ہم آہنگی شروع کرنے کے لیے پہلے مہمان محفوظات کی منتقلی مکمل کریں۔',
    'ar' => 'أكمل نقل محفوظات الزائر أولاً لتفعيل المزامنة.',
    _ => 'Complete guest transfer first to enable online sync.',
  };

  String get deviceRevokedTitle => switch (localeCode) {
    'ur' => 'اس آلے کی رسائی منسوخ کر دی گئی ہے',
    'ar' => 'تم إلغاء صلاحية هذا الجهاز',
    _ => 'This device has been signed out remotely',
  };

  String get deviceRevokedMessage => switch (localeCode) {
    'ur' =>
        'آپ کی مقامی محفوظات اس آلے پر محفوظ ہیں۔ آن لائن ہم آہنگی کے لیے دوبارہ داخل ہوں۔',
    'ar' =>
        'محفوظاتك المحلية بأمان على هذا الجهاز. أعد تسجيل الدخول لاستئناف المزامنة.',
    _ =>
        'Your local saved items remain safe on this device. Sign in again to resume sync.',
  };

  String get connectedDevicesTitle => switch (localeCode) {
    'ur' => 'منسلک آلات',
    'ar' => 'الأجهزة المتصلة',
    _ => 'Connected devices',
  };

  String get emptyDevicesMessage => switch (localeCode) {
    'ur' => 'آلات کی فہرست دیکھنے کے لیے تازہ کریں۔',
    'ar' => 'اضغط تحديث لعرض الأجهزة المتصلة.',
    _ => 'Tap refresh to view connected devices.',
  };

  String get currentDeviceLabel => switch (localeCode) {
    'ur' => 'یہ آلہ',
    'ar' => 'هذا الجهاز',
    _ => 'This device',
  };

  String get revokedDeviceLabel => switch (localeCode) {
    'ur' => 'منسوخ شدہ',
    'ar' => 'ملغى',
    _ => 'Revoked',
  };

  String get revokeDeviceLabel => switch (localeCode) {
    'ur' => 'منسوخ کریں',
    'ar' => 'إلغاء الوصول',
    _ => 'Revoke',
  };

  String get invalidEmailMessage => switch (localeCode) {
    'ur' => 'درست ای میل درج کریں۔',
    'ar' => 'أدخل بريداً إلكترونياً صحيحاً.',
    _ => 'Please enter a valid email address.',
  };

  String get invalidOtpMessage => switch (localeCode) {
    'ur' => 'چھ ہندسوں کا درست کوڈ درج کریں۔',
    'ar' => 'أدخل رمزاً صحيحاً من 6 أرقام.',
    _ => 'Please enter a valid 6-digit code.',
  };

  String get rateLimitedMessage => switch (localeCode) {
    'ur' => 'براہ کرم تھوڑی دیر بعد دوبارہ کوشش کریں۔',
    'ar' => 'يرجى المحاولة مرة أخرى بعد قليل.',
    _ => 'Please wait a moment before requesting another code.',
  };

  String get themeLabel => switch (localeCode) {
    'ur' => 'مطالعے کا انداز',
    'ar' => 'مظهر القراءة',
    _ => 'Theme',
  };

  String themeName(ReaderThemeMode mode) => switch ((localeCode, mode)) {
    ('ur', ReaderThemeMode.light) => 'روشن',
    ('ur', ReaderThemeMode.sepia) => 'کاغذی',
    ('ur', ReaderThemeMode.dark) => 'گہرا',
    ('ur', ReaderThemeMode.amoled) => 'سیاہ',
    ('ar', ReaderThemeMode.light) => 'فاتح',
    ('ar', ReaderThemeMode.sepia) => 'ورقي',
    ('ar', ReaderThemeMode.dark) => 'داكن',
    ('ar', ReaderThemeMode.amoled) => 'أسود',
    (_, ReaderThemeMode.light) => 'Light',
    (_, ReaderThemeMode.sepia) => 'Sepia',
    (_, ReaderThemeMode.dark) => 'Dark',
    (_, ReaderThemeMode.amoled) => 'AMOLED',
  };

  String get languageLabel => switch (localeCode) {
    'ur' => 'زبان',
    'ar' => 'اللغة',
    _ => 'Language',
  };

  String languageName(String code) => switch ((localeCode, code)) {
    ('ur', 'ur') => 'اردو',
    ('ur', 'ar') => 'عربی',
    ('ur', 'en') => 'انگریزی',
    ('ar', 'ur') => 'الأردية',
    ('ar', 'ar') => 'العربية',
    ('ar', 'en') => 'الإنجليزية',
    (_, 'ur') => 'Urdu',
    (_, 'ar') => 'Arabic',
    _ => 'English',
  };

  String get hideHarakatLabel => switch (localeCode) {
    'ur' => 'اعراب چھپائیں',
    'ar' => 'إخفاء التشكيل',
    _ => 'Hide Harakat',
  };

  String get arabicIndicNumeralsLabel => switch (localeCode) {
    'ur' => 'عربی ہندسے (٠-٩)',
    'ar' => 'الأرقام العربية الهندية (٠-٩)',
    _ => 'Arabic-Indic Numerals (٠-٩)',
  };

  String bookmarksCount(
    int count, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final n = formatNumerals(count, numeralStyle);
    return switch (localeCode) {
      'ur' => 'نشان زد کتابیں: $n',
      'ar' => 'العلامات المرجعية: $n',
      _ => 'Bookmarks: $n',
    };
  }

  String pdfPageLabel(
    int page, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final n = formatNumerals(page, numeralStyle);
    return switch (localeCode) {
      'ur' => 'پی ڈی ایف صفحہ $n',
      'ar' => 'صفحة PDF $n',
      _ => 'PDF Page $n',
    };
  }

  String volumePageLabel(
    int volume,
    int page, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final v = formatNumerals(volume, numeralStyle);
    final p = formatNumerals(page, numeralStyle);
    return switch (localeCode) {
      'ur' => 'جلد $v · صفحہ $p',
      'ar' => 'ج $v · ص $p',
      _ => 'Vol. $v · p. $p',
    };
  }

  String get footnotesTitle => switch (localeCode) {
    'ur' => 'حواشی',
    'ar' => 'الحواشي',
    _ => 'Footnotes',
  };

  String get bookmarkLabel => switch (localeCode) {
    'ur' => 'نشان لگائیں',
    'ar' => 'علامة مرجعية',
    _ => 'Bookmark',
  };

  String get copyCitationLabel => switch (localeCode) {
    'ur' => 'حوالہ کے ساتھ کاپی کریں',
    'ar' => 'نسخ مع العزو',
    _ => 'Copy with Citation',
  };

  String get switchPdfLabel => switch (localeCode) {
    'ur' => 'پی ڈی ایف صفحہ دیکھیں',
    'ar' => 'عرض النسخة المصورة',
    _ => 'View PDF Page',
  };

  String get switchUnicodeLabel => switch (localeCode) {
    'ur' => 'متن دیکھیں',
    'ar' => 'عرض النص',
    _ => 'View Text',
  };

  /// Formats search result count using full CLDR plural rules (6 Arabic forms).
  String searchResultsCount(
    int count, {
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final n = formatNumerals(count, numeralStyle);
    final cat = resolveCldrPluralCategory(localeCode, count);
    return switch (localeCode) {
      'ar' => switch (cat) {
        CldrPluralCategory.zero => 'لا توجد نتائج',
        CldrPluralCategory.one => 'نتيجة واحدة',
        CldrPluralCategory.two => 'نتيجتان',
        CldrPluralCategory.few => '$n نتائج',
        CldrPluralCategory.many => '$n نتيجةً',
        CldrPluralCategory.other => '$n نتيجة',
      },
      'ur' => switch (cat) {
        CldrPluralCategory.one => '$n نتیجہ',
        _ => '$n نتائج',
      },
      _ => switch (cat) {
        CldrPluralCategory.one => '$n result',
        _ => '$n results',
      },
    };
  }

  /// Copy-with-Citation (`حوالہ`) respecting `AMD-02` (never claims print-verified
  /// unless `attestation.canDisplayPrintVerifiedBadge` is true) and numeral toggle.
  String formatHawalaCitation({
    required String bookTitle,
    required String quoteText,
    required BookPrintAttestation attestation,
    int? volumeNo,
    int? printedPageNo,
    String? authorName,
    CitationNumeralStyle numeralStyle = CitationNumeralStyle.western,
  }) {
    final parts = <String>[quoteText.trim(), '—', bidiIsolate(bookTitle)];
    if (authorName != null && authorName.trim().isNotEmpty) {
      parts.add('(${bidiIsolate(authorName.trim())})');
    }
    if (volumeNo != null) {
      final v = formatNumerals(volumeNo, numeralStyle);
      parts.add(switch (localeCode) {
        'ur' => 'جلد $v',
        'ar' => 'ج $v',
        _ => 'Vol. $v',
      });
    }
    if (printedPageNo != null) {
      final p = formatNumerals(printedPageNo, numeralStyle);
      parts.add(switch (localeCode) {
        'ur' => 'ص $p',
        'ar' => 'ص $p',
        _ => 'p. $p',
      });
    }
    if (attestation.canDisplayPrintVerifiedBadge) {
      parts.add(
        '[${bidiIsolate('موافق للمطبوع')} · ${bidiIsolate(attestation.editionLabel!)}]',
      );
    }
    return parts.join(' ');
  }
}
