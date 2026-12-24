/// Zero-jargon Urdu (`ur`), Arabic (`ar`), and English (`en`) copy for
/// Mobile Account Data Export and Permanent Account Deletion (ADR-001 v1.3).
class AccountLifecycleStrings {
  const AccountLifecycleStrings(this.localeCode);

  final String localeCode;

  String get exportTitle => switch (localeCode) {
    'ur' => 'ذاتی محفوظات کی نقل',
    'ar' => 'تصدير بيانات الحساب',
    _ => 'Export your data',
  };

  String get exportDescription => switch (localeCode) {
    'ur' =>
        'اپنے تمام آن لائن نوٹس، نشان زد مقامات اور مطالعے کی فہرست کی نقل تیار کریں۔',
    'ar' => 'أنشئ نسخة من جميع ملاحظاتك وعلاماتك وقوائم القراءة السحابية.',
    _ => 'Prepare a downloadable copy of your cloud notes, bookmarks, and reading lists.',
  };

  String get exportRequestLabel => switch (localeCode) {
    'ur' => 'نقل تیار کریں',
    'ar' => 'طلب نسخة البيانات',
    _ => 'Request export',
  };

  String get exportRefreshLabel => switch (localeCode) {
    'ur' => 'صورتحال تازہ کریں',
    'ar' => 'تحديث الحالة',
    _ => 'Check status',
  };

  String get exportDownloadReadyLabel => switch (localeCode) {
    'ur' => 'ڈاؤن لوڈ لنک تیار ہے:',
    'ar' => 'رابط التنزيل جاهز:',
    _ => 'Download link ready:',
  };

  String get exportCopyLinkLabel => switch (localeCode) {
    'ur' => 'لنک نقل کریں',
    'ar' => 'نسخ الرابط',
    _ => 'Copy link',
  };

  String get exportLinkCopiedMessage => switch (localeCode) {
    'ur' => 'ڈاؤن لوڈ لنک نقل کر لیا گیا۔',
    'ar' => 'تم نسخ رابط التنزيل.',
    _ => 'Download link copied.',
  };

  String exportStatusLabel(String status) {
    return switch (status) {
      'ready' => switch (localeCode) {
        'ur' => 'نقل ڈاؤن لوڈ کے لیے تیار ہے',
        'ar' => 'النسخة جاهزة للتنزيل',
        _ => 'Export is ready to download',
      },
      'failed' => switch (localeCode) {
        'ur' => 'نقل تیار نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
        'ar' => 'تعذر تجهيز النسخة. يرجى المحاولة مرة أخرى.',
        _ => 'Export could not be prepared. Please try again.',
      },
      'expired' => switch (localeCode) {
        'ur' => 'اس نقل کی میعاد ختم ہو چکی ہے۔ نئی نقل تیار کریں۔',
        'ar' => 'انتهت صلاحية هذه النسخة. اطلب نسخة جديدة.',
        _ => 'This export link has expired. Request a new copy.',
      },
      _ => switch (localeCode) {
        'ur' => 'آپ کی نقل تیار کی جا رہی ہے…',
        'ar' => 'جارٍ تجهيز نسخة بياناتك…',
        _ => 'Preparing your export…',
      },
    };
  }

  String get exportFailedMessage => switch (localeCode) {
    'ur' => 'محفوظات کی نقل کی درخواست مکمل نہیں ہو سکی۔ دوبارہ کوشش کریں۔',
    'ar' => 'تعذر إرسال طلب تصدير البيانات. حاول مرة أخرى.',
    _ => 'Could not request your data export. Please try again.',
  };

  String get deleteTitle => switch (localeCode) {
    'ur' => 'اکاؤنٹ مستقل طور پر حذف کریں',
    'ar' => 'حذف الحساب نهائياً',
    _ => 'Delete account permanently',
  };

  /// Mandatory ADR-001 v1.3 disclosure: live cloud data removed within 24h,
  /// encrypted backups expire within 30 days, and local offline data on this
  /// device stays safe.
  String get deleteDisclosure => switch (localeCode) {
    'ur' =>
        'اکاؤنٹ مستقل طور پر حذف ہو جائے گا۔ آپ کا آن لائن ڈیٹا 24 گھنٹوں میں ہٹا دیا جائے گا اور محفوظ بیک اپ 30 دنوں میں خودکار طور پر ختم ہو جائیں گے۔ اس آلے پر موجود آپ کے مقامی نوٹس اور نشان زد مقامات محفوظ رہیں گے۔',
    'ar' =>
        'سيتم حذف حسابك نهائياً. تُزال بياناتك السحابية خلال 24 ساعة، وتنتهي النسخ الاحتياطية المشفّرة تلقائياً خلال 30 يوماً. تبقى ملاحظاتك وعلاماتك المحلية على هذا الجهاز بأمان.',
    _ =>
        'Your account will be permanently deleted. Live cloud data is removed within 24 hours, and encrypted backups expire automatically within 30 days. Your local notes and bookmarks on this device remain safe.',
  };

  String get deleteConfirmCheckboxLabel => switch (localeCode) {
    'ur' => 'میں سمجھتا ہوں کہ میرا آن لائن اکاؤنٹ مستقل طور پر حذف ہو جائے گا',
    'ar' => 'أفهم أنه سيتم حذف حسابي السحابي نهائياً',
    _ => 'I understand my cloud account will be permanently deleted',
  };

  String get deleteActionLabel => switch (localeCode) {
    'ur' => 'اکاؤنٹ حذف کریں',
    'ar' => 'حذف الحساب',
    _ => 'Delete account',
  };

  String get deleteReauthPrompt => switch (localeCode) {
    'ur' =>
        'حفاظت کے لیے اکاؤنٹ حذف کرنے سے پہلے اپنے ای میل پر نیا تصدیقی کوڈ منگوا کر تصدیق کریں۔',
    'ar' =>
        'لحماية حسابك، أرسل رمز تحقق جديد إلى بريدك الإلكتروني وأكّده قبل الحذف النهائي.',
    _ =>
        'For your security, verify a fresh code sent to your email before deleting your account.',
  };

  String get deleteReauthSendCodeLabel => switch (localeCode) {
    'ur' => 'نیا تصدیقی کوڈ بھیجیں',
    'ar' => 'إرسال رمز تحقق جديد',
    _ => 'Send fresh verification code',
  };

  String get deleteReauthCodeLabel => switch (localeCode) {
    'ur' => 'چھ ہندسوں کا نیا تصدیقی کوڈ',
    'ar' => 'رمز التحقق الجديد من 6 أرقام',
    _ => 'Fresh 6-digit verification code',
  };

  String get deleteReauthConfirmLabel => switch (localeCode) {
    'ur' => 'تصدیق کریں اور اکاؤنٹ حذف کریں',
    'ar' => 'تأكيد وحذف الحساب نهائياً',
    _ => 'Verify & delete permanently',
  };

  String get deleteFailedMessage => switch (localeCode) {
    'ur' => 'اکاؤنٹ حذف نہیں ہو سکا۔ براہ کرم دوبارہ کوشش کریں۔',
    'ar' => 'تعذر حذف الحساب. يرجى المحاولة مرة أخرى.',
    _ => 'Account could not be deleted. Please try again.',
  };

  String get accountDeletedTitle => switch (localeCode) {
    'ur' => 'آپ کا اکاؤنٹ حذف کر دیا گیا ہے',
    'ar' => 'تم حذف حسابك',
    _ => 'Your account has been deleted',
  };

  String get accountDeletedMessage => switch (localeCode) {
    'ur' =>
        'آن لائن ہم آہنگی بند کر دی گئی ہے۔ اس آلے پر موجود آپ کے مقامی نوٹس اور نشان زد مقامات بدستور محفوظ ہیں۔',
    'ar' =>
        'تم إيقاف المزامنة السحابية. تبقى ملاحظاتك وعلاماتك المحلية على هذا الجهاز بأمان.',
    _ =>
        'Cloud sync has been turned off. Your local notes and bookmarks on this device remain safe.',
  };

  String get dismissLabel => switch (localeCode) {
    'ur' => 'بند کریں',
    'ar' => 'إغلاق',
    _ => 'Dismiss',
  };

  /// Exposes every user-facing string in this locale for zero-jargon and
  /// disclosure compliance tests.
  List<String> allUserFacingStrings() => [
    exportTitle,
    exportDescription,
    exportRequestLabel,
    exportRefreshLabel,
    exportDownloadReadyLabel,
    exportCopyLinkLabel,
    exportLinkCopiedMessage,
    exportStatusLabel('queued'),
    exportStatusLabel('ready'),
    exportStatusLabel('failed'),
    exportStatusLabel('expired'),
    exportFailedMessage,
    deleteTitle,
    deleteDisclosure,
    deleteConfirmCheckboxLabel,
    deleteActionLabel,
    deleteReauthPrompt,
    deleteReauthSendCodeLabel,
    deleteReauthCodeLabel,
    deleteReauthConfirmLabel,
    deleteFailedMessage,
    accountDeletedTitle,
    accountDeletedMessage,
    dismissLabel,
  ];
}
