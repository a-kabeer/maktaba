/// Zero-jargon Urdu (`ur`), Arabic (`ar`), and English (`en`) copy for
/// Mobile Cloud Shelf (`میری الماری`) & Selective/Smart Restore UI.
class CloudShelfStrings {
  const CloudShelfStrings(this.localeCode);

  final String localeCode;

  String get shelfTitle => switch (localeCode) {
    'ur' => 'میری الماری',
    'ar' => 'مكتبتي السحابية',
    _ => 'My Cloud Shelf',
  };

  String get shelfSubtitle => switch (localeCode) {
    'ur' =>
        'اپنے اکاؤنٹ میں محفوظ کتب میں سے منتخب یا خودکار طور پر آلے پر بحال کریں۔',
    'ar' => 'استعد الكتب المحفوظة في حسابك انتقائياً أو بذكاء على هذا الجهاز.',
    _ => 'Selectively or smartly restore books saved in your cloud shelf to this device.',
  };

  String get emptyShelfMessage => switch (localeCode) {
    'ur' => 'آپ کی آن لائن الماری میں ابھی کوئی کتاب محفوظ نہیں۔',
    'ar' => 'لا توجد كتب محفوظة في مكتبتك السحابية حالياً.',
    _ => 'No books are saved in your cloud shelf yet.',
  };

  String get installedBadge => switch (localeCode) {
    'ur' => 'آلے پر موجود',
    'ar' => 'محفوظة على الجهاز',
    _ => 'On device',
  };

  String get cloudOnlyBadge => switch (localeCode) {
    'ur' => 'آن لائن محفوظ',
    'ar' => 'في السحابة',
    _ => 'In cloud',
  };

  String get restoringBadge => switch (localeCode) {
    'ur' => 'بحال ہو رہی ہے…',
    'ar' => 'جارٍ الاستعادة…',
    _ => 'Restoring…',
  };

  String get failedBadge => switch (localeCode) {
    'ur' => 'دوبارہ کوشش کریں',
    'ar' => 'أعد المحاولة',
    _ => 'Retry needed',
  };

  String get selectAllMissingLabel => switch (localeCode) {
    'ur' => 'تمام باقی منتخب کریں',
    'ar' => 'تحديد كل المتبقي',
    _ => 'Select all missing',
  };

  String get clearSelectionLabel => switch (localeCode) {
    'ur' => 'انتخاب صاف کریں',
    'ar' => 'مسح التحديد',
    _ => 'Clear selection',
  };

  String get smartRestoreLabel => switch (localeCode) {
    'ur' => 'سمارٹ انتخاب',
    'ar' => 'اختيار ذكي',
    _ => 'Smart select',
  };

  String get restoreSelectedLabel => switch (localeCode) {
    'ur' => 'منتخب کتب بحال کریں',
    'ar' => 'استعادة الكتب المحددة',
    _ => 'Restore selected',
  };

  String get cancelRestoreLabel => switch (localeCode) {
    'ur' => 'بحالی روکیں',
    'ar' => 'إيقاف الاستعادة',
    _ => 'Stop restore',
  };

  String get diskGuardInsufficientMessage => switch (localeCode) {
    'ur' =>
        'منتخب کتب کے لیے اس آلے میں کافی جگہ دستیاب نہیں۔ کم کتب منتخب کریں یا سمارٹ انتخاب استعمال کریں۔',
    'ar' =>
        'لا توجد مساحة كافية على هذا الجهاز للكتب المحددة. اختر كتباً أقل أو استخدم الاختيار الذكي.',
    _ =>
        'Not enough free space on this device for the selected books. Choose fewer books or use Smart select.',
  };

  String diskGuardSummary({
    required String requiredLabel,
    required String availableLabel,
  }) => switch (localeCode) {
    'ur' => 'درکار جگہ: $requiredLabel • دستیاب جگہ: $availableLabel',
    'ar' => 'المساحة المطلوبة: $requiredLabel • المتاحة: $availableLabel',
    _ => 'Needed: $requiredLabel • Available: $availableLabel',
  };

  String smartRestoreTrimmedMessage({
    required int selectedCount,
    required int skippedCount,
  }) => switch (localeCode) {
    'ur' =>
        'جگہ کے مطابق $selectedCount کتب منتخب کی گئیں ($skippedCount کتب جگہ کی کمی کے باعث باقی رہیں)۔',
    'ar' =>
        'تم تحديد $selectedCount كتاباً وفق المساحة المتاحة (تبقى $skippedCount لضيق المساحة).',
    _ =>
        'Selected $selectedCount books that fit available space ($skippedCount skipped due to space).',
  };

  String restoreCompletedMessage(int count) => switch (localeCode) {
    'ur' => '$count کتب کامیابی سے اس آلے پر بحال ہو گئیں۔',
    'ar' => 'تمت استعادة $count كتاباً على هذا الجهاز بنجاح.',
    _ => '$count books restored to this device.',
  };

  String get restoreCancelledMessage => switch (localeCode) {
    'ur' => 'بحالی روک دی گئی۔',
    'ar' => 'تم إيقاف الاستعادة.',
    _ => 'Restore stopped.',
  };

  List<String> allUserFacingStrings() => [
    shelfTitle,
    shelfSubtitle,
    emptyShelfMessage,
    installedBadge,
    cloudOnlyBadge,
    restoringBadge,
    failedBadge,
    selectAllMissingLabel,
    clearSelectionLabel,
    smartRestoreLabel,
    restoreSelectedLabel,
    cancelRestoreLabel,
    diskGuardInsufficientMessage,
    diskGuardSummary(requiredLabel: '520 MB', availableLabel: '1.2 GB'),
    smartRestoreTrimmedMessage(selectedCount: 2, skippedCount: 1),
    restoreCompletedMessage(2),
    restoreCancelledMessage,
  ];
}
