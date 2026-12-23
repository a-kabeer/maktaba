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
