import 'package:flutter/material.dart';
import 'package:maktabatul_kabeer/core/theme/theme_tokens.g.dart';

/// Four supported reader themes mapped directly from generated `theme_tokens.g.dart`.
enum ReaderThemeMode {
  light,
  sepia,
  dark,
  amoled,
}

/// Non-destructive Arabic diacritic (harakat/tashkeel) display filter.
final RegExp _harakatRegex = RegExp(r'[\u064B-\u065F\u0670]');

String stripHarakatForDisplay(String text, {required bool hideHarakat}) {
  if (!hideHarakat) return text;
  return text.replaceAll(_harakatRegex, '');
}

/// Wraps mixed-script spans in Unicode First-Strong Isolate (`FSI` / `PDI`)
/// so Latin/numeral runs never scramble surrounding Arabic/Urdu punctuation.
String bidiIsolate(String value) => '\u2068$value\u2069';

/// Script-aware typography & 4-theme engine (`T-016`).
/// Strictly enforces SIL OFL 1.1 locked font stack:
/// - Urdu UI/Reading: `Mehr Nastaliq Web`
/// - Arabic Reading/Quran/Hadith: `Amiri`
/// - Arabic UI: `Noto Sans Arabic`
/// - English UI/Reading: `Inter`
class AppThemeEngine {
  static ThemePaletteTokens paletteFor(ReaderThemeMode mode) => switch (mode) {
        ReaderThemeMode.light => AppThemeTokens.light,
        ReaderThemeMode.sepia => AppThemeTokens.sepia,
        ReaderThemeMode.dark => AppThemeTokens.dark,
        ReaderThemeMode.amoled => AppThemeTokens.amoled,
      };

  static bool isDarkMode(ReaderThemeMode mode) =>
      mode == ReaderThemeMode.dark || mode == ReaderThemeMode.amoled;

  static ThemeData buildTheme(
    ReaderThemeMode mode, {
    required String localeCode,
  }) {
    final p = paletteFor(mode);
    final dark = isDarkMode(mode);
    final uiFont = switch (localeCode) {
      'ur' => AppThemeTokens.urduFontFamily,
      'ar' => AppThemeTokens.arabicUiFontFamily,
      _ => AppThemeTokens.englishFontFamily,
    };

    return ThemeData(
      useMaterial3: true,
      brightness: dark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.background,
      fontFamily: uiFont,
      colorScheme: ColorScheme(
        brightness: dark ? Brightness.dark : Brightness.light,
        primary: p.accent,
        onPrimary: dark ? const Color(0xFF0A0A0A) : Colors.white,
        secondary: p.accent,
        onSecondary: dark ? const Color(0xFF0A0A0A) : Colors.white,
        error: dark ? const Color(0xFFEF9A9A) : const Color(0xFFB71C1C),
        onError: dark ? Colors.black : Colors.white,
        surface: p.surface,
        onSurface: p.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.surface,
        foregroundColor: p.textPrimary,
        elevation: 0,
      ),
      dividerColor: p.textSecondary.withValues(alpha: 0.2),
      textTheme: TextTheme(
        bodyLarge: TextStyle(color: p.textPrimary, fontFamily: uiFont),
        bodyMedium: TextStyle(color: p.textPrimary, fontFamily: uiFont),
        bodySmall: TextStyle(color: p.textSecondary, fontFamily: uiFont),
        titleMedium: TextStyle(
          color: p.textPrimary,
          fontFamily: uiFont,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  static TextStyle urduProseStyle(
    ReaderThemeMode mode, {
    double fontSize = 20,
    double height = 2.05,
  }) {
    final p = paletteFor(mode);
    return TextStyle(
      fontFamily: AppThemeTokens.urduFontFamily,
      fontSize: fontSize,
      height: height,
      color: p.textPrimary,
    );
  }

  static TextStyle arabicReadingStyle(
    ReaderThemeMode mode, {
    double fontSize = 20,
    double height = 1.7,
    FontWeight fontWeight = FontWeight.normal,
  }) {
    final p = paletteFor(mode);
    return TextStyle(
      fontFamily: AppThemeTokens.arabicReadingFontFamily,
      fontSize: fontSize,
      height: height,
      fontWeight: fontWeight,
      color: p.textPrimary,
    );
  }

  static TextStyle quranStyle(
    ReaderThemeMode mode, {
    double fontSize = 24,
    double height = 1.85,
  }) {
    return arabicReadingStyle(mode, fontSize: fontSize, height: height);
  }

  static TextStyle hadithStyle(
    ReaderThemeMode mode, {
    double fontSize = 20,
    double height = 1.75,
  }) {
    return arabicReadingStyle(mode, fontSize: fontSize, height: height);
  }

  static TextStyle arabicUiStyle(
    ReaderThemeMode mode, {
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.normal,
    Color? color,
  }) {
    final p = paletteFor(mode);
    return TextStyle(
      fontFamily: AppThemeTokens.arabicUiFontFamily,
      fontSize: fontSize,
      height: 1.5,
      fontWeight: fontWeight,
      color: color ?? p.textPrimary,
    );
  }

  static TextStyle englishStyle(
    ReaderThemeMode mode, {
    double fontSize = 16,
    FontWeight fontWeight = FontWeight.normal,
    Color? color,
  }) {
    final p = paletteFor(mode);
    return TextStyle(
      fontFamily: AppThemeTokens.englishFontFamily,
      fontSize: fontSize,
      height: 1.5,
      fontWeight: fontWeight,
      color: color ?? p.textPrimary,
    );
  }
}
