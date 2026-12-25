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

    final isRtl = localeCode == 'ur' || localeCode == 'ar';
    final baseTextTheme = TextTheme(
      bodyLarge: TextStyle(color: p.textPrimary, fontFamily: uiFont),
      bodyMedium: TextStyle(color: p.textPrimary, fontFamily: uiFont),
      bodySmall: TextStyle(color: p.textSecondary, fontFamily: uiFont),
      titleMedium: TextStyle(
        color: p.textPrimary,
        fontFamily: uiFont,
        fontWeight: FontWeight.w600,
      ),
    );
    final textTheme = isRtl
        ? _buildRtlTextTheme(baseTextTheme, isUrdu: localeCode == 'ur')
        : baseTextTheme;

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
      textTheme: textTheme,
    );
  }

  /// Explicitly overrides all 15 Material 3 `TextTheme` slots with
  /// `letterSpacing: 0` for RTL scripts so `ThemeData` does not inject
  /// `englishLike2021` tracking (which breaks Nastaliq cursive/kern shaping).
  /// For Urdu, also sets a 1.7 line-height floor on UI slots to clear
  /// `Mehr Nastaliq Web`'s natural `~1.79x` metrics without clipping nuqtas.
  static TextTheme _buildRtlTextTheme(
    TextTheme t, {
    required bool isUrdu,
  }) {
    final uiHeight = isUrdu ? 1.7 : null;
    TextStyle zero(TextStyle? s, {double? height}) =>
        (s ?? const TextStyle()).copyWith(letterSpacing: 0, height: height);

    return t.copyWith(
      displayLarge: zero(t.displayLarge),
      displayMedium: zero(t.displayMedium),
      displaySmall: zero(t.displaySmall),
      headlineLarge: zero(t.headlineLarge),
      headlineMedium: zero(t.headlineMedium),
      headlineSmall: zero(t.headlineSmall),
      titleLarge: zero(t.titleLarge),
      titleMedium: zero(t.titleMedium, height: uiHeight),
      titleSmall: zero(t.titleSmall, height: uiHeight),
      bodyLarge: zero(t.bodyLarge, height: uiHeight),
      bodyMedium: zero(t.bodyMedium, height: uiHeight),
      bodySmall: zero(t.bodySmall, height: uiHeight),
      labelLarge: zero(t.labelLarge, height: uiHeight),
      labelMedium: zero(t.labelMedium, height: uiHeight),
      labelSmall: zero(t.labelSmall, height: uiHeight),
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
      letterSpacing: 0,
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
      letterSpacing: 0,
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

  /// Locale/script-aware UI text style preserving locked font roles:
  /// - `ur` -> `Mehr Nastaliq Web` (static Regular 400; `letterSpacing: 0`)
  /// - `ar` -> `Noto Sans Arabic` (variable `wght` 100–900; `letterSpacing: 0`)
  /// - other -> `Inter` (variable `wght` 100–900)
  static TextStyle uiStyleFor(
    ReaderThemeMode mode, {
    required String localeCode,
    double fontSize = 15,
    double? height,
    FontWeight fontWeight = FontWeight.normal,
    Color? color,
  }) {
    final p = paletteFor(mode);
    return switch (localeCode) {
      'ur' => TextStyle(
          fontFamily: AppThemeTokens.urduFontFamily,
          fontSize: fontSize,
          height: height ?? 1.7,
          letterSpacing: 0,
          fontWeight: fontWeight,
          color: color ?? p.textPrimary,
        ),
      'ar' => arabicUiStyle(
          mode,
          fontSize: fontSize,
          height: height ?? 1.5,
          fontWeight: fontWeight,
          color: color,
        ),
      _ => englishStyle(
          mode,
          fontSize: fontSize,
          height: height ?? 1.5,
          fontWeight: fontWeight,
          color: color,
        ),
    };
  }

  static TextStyle arabicUiStyle(
    ReaderThemeMode mode, {
    double fontSize = 15,
    double height = 1.5,
    FontWeight fontWeight = FontWeight.normal,
    Color? color,
  }) {
    final p = paletteFor(mode);
    return TextStyle(
      fontFamily: AppThemeTokens.arabicUiFontFamily,
      fontSize: fontSize,
      height: height,
      letterSpacing: 0,
      fontWeight: fontWeight,
      fontVariations: [FontVariation.weight(fontWeight.value.toDouble())],
      color: color ?? p.textPrimary,
    );
  }

  static TextStyle englishStyle(
    ReaderThemeMode mode, {
    double fontSize = 16,
    double height = 1.5,
    FontWeight fontWeight = FontWeight.normal,
    Color? color,
  }) {
    final p = paletteFor(mode);
    return TextStyle(
      fontFamily: AppThemeTokens.englishFontFamily,
      fontSize: fontSize,
      height: height,
      fontWeight: fontWeight,
      fontVariations: [FontVariation.weight(fontWeight.value.toDouble())],
      color: color ?? p.textPrimary,
    );
  }
}
