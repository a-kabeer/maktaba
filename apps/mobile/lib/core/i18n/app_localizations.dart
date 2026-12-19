import 'package:flutter/widgets.dart';
import 'package:maktabatul_kabeer/core/theme/app_theme.dart';
import 'package:maktabatul_kabeer/core/verification/print_verification.dart';

/// Numeral style preference for citations (`حوالہ`) and UI counters (`T-019`).
enum CitationNumeralStyle {
  western,
  arabicIndic,
}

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

/// ICU-backed localization & logical direction helper (`T-019`).
class AppLocalizations {
  const AppLocalizations(this.localeCode);

  final String localeCode; // 'ar' | 'ur' | 'en'

  TextDirection get textDirection =>
      (localeCode == 'ar' || localeCode == 'ur')
          ? TextDirection.rtl
          : TextDirection.ltr;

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
    final parts = <String>[
      quoteText.trim(),
      '—',
      bidiIsolate(bookTitle),
    ];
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
      parts.add('[${bidiIsolate('موافق للمطبوع')} · ${bidiIsolate(attestation.editionLabel!)}]');
    }
    return parts.join(' ');
  }
}
