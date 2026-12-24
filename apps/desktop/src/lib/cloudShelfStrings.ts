import type { UiLocale } from './uiLocale';

/**
 * Zero-jargon Urdu (`ur`), Arabic (`ar`), and English (`en`) copy for
 * Desktop Cloud Shelf (`میری الماری`) & Selective/Smart Restore UI.
 */
export interface CloudShelfStrings {
  shelfTitle: string;
  shelfSubtitle: string;
  emptyShelfMessage: string;
  installedBadge: string;
  cloudOnlyBadge: string;
  restoringBadge: string;
  failedBadge: string;
  selectAllMissingLabel: string;
  clearSelectionLabel: string;
  smartRestoreLabel: string;
  restoreSelectedLabel: string;
  cancelRestoreLabel: string;
  diskGuardInsufficientMessage: string;
  restoreCancelledMessage: string;
  diskGuardSummary: (requiredLabel: string, availableLabel: string) => string;
  smartRestoreTrimmedMessage: (selectedCount: number, skippedCount: number) => string;
  restoreCompletedMessage: (count: number) => string;
}

const CLOUD_SHELF_STRINGS: Record<UiLocale, CloudShelfStrings> = {
  ur: {
    shelfTitle: 'میری الماری',
    shelfSubtitle:
      'اپنے اکاؤنٹ میں محفوظ کتب میں سے منتخب یا خودکار طور پر اس کمپیوٹر پر بحال کریں۔',
    emptyShelfMessage: 'آپ کی آن لائن الماری میں ابھی کوئی کتاب محفوظ نہیں۔',
    installedBadge: 'کمپیوٹر پر موجود',
    cloudOnlyBadge: 'آن لائن محفوظ',
    restoringBadge: 'بحال ہو رہی ہے…',
    failedBadge: 'دوبارہ کوشش کریں',
    selectAllMissingLabel: 'تمام باقی منتخب کریں',
    clearSelectionLabel: 'انتخاب صاف کریں',
    smartRestoreLabel: 'سمارٹ انتخاب',
    restoreSelectedLabel: 'منتخب کتب بحال کریں',
    cancelRestoreLabel: 'بحالی روکیں',
    diskGuardInsufficientMessage:
      'منتخب کتب کے لیے اس کمپیوٹر میں کافی جگہ دستیاب نہیں۔ کم کتب منتخب کریں یا سمارٹ انتخاب استعمال کریں۔',
    restoreCancelledMessage: 'بحالی روک دی گئی۔',
    diskGuardSummary: (requiredLabel, availableLabel) =>
      `درکار جگہ: ${requiredLabel} • دستیاب جگہ: ${availableLabel}`,
    smartRestoreTrimmedMessage: (selectedCount, skippedCount) =>
      `جگہ کے مطابق ${selectedCount} کتب منتخب کی گئیں (${skippedCount} کتب جگہ کی کمی کے باعث باقی رہیں)۔`,
    restoreCompletedMessage: (count) =>
      `${count} کتب کامیابی سے اس کمپیوٹر پر بحال ہو گئیں۔`,
  },
  ar: {
    shelfTitle: 'مكتبتي السحابية',
    shelfSubtitle: 'استعد الكتب المحفوظة في حسابك انتقائياً أو بذكاء على هذا الجهاز.',
    emptyShelfMessage: 'لا توجد كتب محفوظة في مكتبتك السحابية حالياً.',
    installedBadge: 'محفوظة على الجهاز',
    cloudOnlyBadge: 'في السحابة',
    restoringBadge: 'جارٍ الاستعادة…',
    failedBadge: 'أعد المحاولة',
    selectAllMissingLabel: 'تحديد كل المتبقي',
    clearSelectionLabel: 'مسح التحديد',
    smartRestoreLabel: 'اختيار ذكي',
    restoreSelectedLabel: 'استعادة الكتب المحددة',
    cancelRestoreLabel: 'إيقاف الاستعادة',
    diskGuardInsufficientMessage:
      'لا توجد مساحة كافية على هذا الجهاز للكتب المحددة. اختر كتباً أقل أو استخدم الاختيار الذكي.',
    restoreCancelledMessage: 'تم إيقاف الاستعادة.',
    diskGuardSummary: (requiredLabel, availableLabel) =>
      `المساحة المطلوبة: ${requiredLabel} • المتاحة: ${availableLabel}`,
    smartRestoreTrimmedMessage: (selectedCount, skippedCount) =>
      `تم تحديد ${selectedCount} كتاباً وفق المساحة المتاحة (تبقى ${skippedCount} لضيق المساحة).`,
    restoreCompletedMessage: (count) =>
      `تمت استعادة ${count} كتاباً على هذا الجهاز بنجاح.`,
  },
  en: {
    shelfTitle: 'My Cloud Shelf',
    shelfSubtitle:
      'Selectively or smartly restore books saved in your cloud shelf to this computer.',
    emptyShelfMessage: 'No books are saved in your cloud shelf yet.',
    installedBadge: 'On this computer',
    cloudOnlyBadge: 'In cloud',
    restoringBadge: 'Restoring…',
    failedBadge: 'Retry needed',
    selectAllMissingLabel: 'Select all missing',
    clearSelectionLabel: 'Clear selection',
    smartRestoreLabel: 'Smart select',
    restoreSelectedLabel: 'Restore selected',
    cancelRestoreLabel: 'Stop restore',
    diskGuardInsufficientMessage:
      'Not enough free space on this computer for the selected books. Choose fewer books or use Smart select.',
    restoreCancelledMessage: 'Restore stopped.',
    diskGuardSummary: (requiredLabel, availableLabel) =>
      `Needed: ${requiredLabel} • Available: ${availableLabel}`,
    smartRestoreTrimmedMessage: (selectedCount, skippedCount) =>
      `Selected ${selectedCount} books that fit available space (${skippedCount} skipped due to space).`,
    restoreCompletedMessage: (count) =>
      `${count} books restored to this computer.`,
  },
};

export function getCloudShelfStrings(locale: UiLocale): CloudShelfStrings {
  return CLOUD_SHELF_STRINGS[locale] ?? CLOUD_SHELF_STRINGS.ur;
}

export function getAllCloudShelfUserStrings(locale: UiLocale): string[] {
  const s = getCloudShelfStrings(locale);
  return [
    s.shelfTitle,
    s.shelfSubtitle,
    s.emptyShelfMessage,
    s.installedBadge,
    s.cloudOnlyBadge,
    s.restoringBadge,
    s.failedBadge,
    s.selectAllMissingLabel,
    s.clearSelectionLabel,
    s.smartRestoreLabel,
    s.restoreSelectedLabel,
    s.cancelRestoreLabel,
    s.diskGuardInsufficientMessage,
    s.restoreCancelledMessage,
    s.diskGuardSummary('1.2 GB', '4.0 GB'),
    s.smartRestoreTrimmedMessage(2, 1),
    s.restoreCompletedMessage(2),
  ];
}
