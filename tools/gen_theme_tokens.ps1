<#
.SYNOPSIS
Auto-generates Dart, TypeScript, and CSS theme tokens from config/theme_tokens.json.
#>
param(
    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$jsonPath = Join-Path $RepoRoot 'config\theme_tokens.json'
$tokens = Get-Content -Raw -Path $jsonPath | ConvertFrom-Json

# 1. Generate Dart tokens
$dartPath = Join-Path $RepoRoot 'apps\mobile\lib\core\theme\theme_tokens.g.dart'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dartPath) | Out-Null

function To-DartColor([string]$hex) {
    $clean = $hex.TrimStart('#').ToUpperInvariant()
    return "Color(0xFF$clean)"
}

$dartLines = @(
    "// GENERATED CODE - DO NOT MODIFY BY HAND",
    "// Source: config/theme_tokens.json (v$($tokens.version))",
    "import 'package:flutter/material.dart';",
    "",
    "class ThemePaletteTokens {",
    "  const ThemePaletteTokens({",
    "    required this.background,",
    "    required this.surface,",
    "    required this.textPrimary,",
    "    required this.textSecondary,",
    "    required this.accent,",
    "    required this.footnoteBg,",
    "    required this.highlightYellow,",
    "    required this.highlightGreen,",
    "    required this.highlightBlue,",
    "  });",
    "  final Color background;",
    "  final Color surface;",
    "  final Color textPrimary;",
    "  final Color textSecondary;",
    "  final Color accent;",
    "  final Color footnoteBg;",
    "  final Color highlightYellow;",
    "  final Color highlightGreen;",
    "  final Color highlightBlue;",
    "}",
    "",
    "class AppThemeTokens {",
    "  static const double minTextContrastRatio = $($tokens.accessibility.minTextContrastRatio);",
    "  static const double minTouchTargetPx = $($tokens.accessibility.minTouchTargetPx);",
    "  static const double minTouchSpacingPx = $($tokens.accessibility.minTouchSpacingPx);",
    "  static const String urduFontFamily = '$($tokens.typography.urduNastaliq.fontFamily)';",
    "  static const String arabicReadingFontFamily = '$($tokens.typography.arabicReading.fontFamily)';",
    "  static const String arabicUiFontFamily = '$($tokens.typography.arabicUi.fontFamily)';",
    "  static const String englishFontFamily = '$($tokens.typography.english.fontFamily)';"
)

foreach ($prop in $tokens.palettes.PSObject.Properties) {
    $name = $prop.Name
    $p = $prop.Value
    $dartLines += @(
        "  static const ThemePaletteTokens $name = ThemePaletteTokens(",
        "    background: $(To-DartColor $p.background),",
        "    surface: $(To-DartColor $p.surface),",
        "    textPrimary: $(To-DartColor $p.textPrimary),",
        "    textSecondary: $(To-DartColor $p.textSecondary),",
        "    accent: $(To-DartColor $p.accent),",
        "    footnoteBg: $(To-DartColor $p.footnoteBg),",
        "    highlightYellow: $(To-DartColor $p.highlightYellow),",
        "    highlightGreen: $(To-DartColor $p.highlightGreen),",
        "    highlightBlue: $(To-DartColor $p.highlightBlue),",
        "  );"
    )
}
$dartLines += "}"
Set-Content -Path $dartPath -Value ($dartLines -join "`n") -Encoding UTF8

# 2. Generate TypeScript tokens
$tsPath = Join-Path $RepoRoot 'apps\desktop\src\theme\theme_tokens.g.ts'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $tsPath) | Out-Null
$tsContent = @"
// GENERATED CODE - DO NOT MODIFY BY HAND
// Source: config/theme_tokens.json (v$($tokens.version))

export const themeTokens = $($tokens | ConvertTo-Json -Depth 6) as const;
export type ThemePaletteName = keyof typeof themeTokens.palettes;
"@
Set-Content -Path $tsPath -Value $tsContent -Encoding UTF8

# 3. Generate CSS custom properties
$cssPath = Join-Path $RepoRoot 'apps\web\src\styles\theme_tokens.g.css'
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $cssPath) | Out-Null
$cssLines = @(
    "/* GENERATED CODE - DO NOT MODIFY BY HAND */",
    "/* Source: config/theme_tokens.json (v$($tokens.version)) */",
    ":root {",
    "  --mk-min-touch-target: $($tokens.accessibility.minTouchTargetPx)px;",
    "  --mk-min-touch-spacing: $($tokens.accessibility.minTouchSpacingPx)px;",
    "  --mk-font-arabic-reading: '$($tokens.typography.arabicReading.fontFamily)', serif;",
    "  --mk-font-arabic-ui: '$($tokens.typography.arabicUi.fontFamily)', sans-serif;",
    "  --mk-font-urdu: '$($tokens.typography.urduNastaliq.fontFamily)', serif;",
    "  --mk-font-english: '$($tokens.typography.english.fontFamily)', sans-serif;",
    "}"
)
foreach ($prop in $tokens.palettes.PSObject.Properties) {
    $name = $prop.Name
    $p = $prop.Value
    $cssLines += @(
        "[data-theme='$name'] {",
        "  --mk-bg: $($p.background);",
        "  --mk-surface: $($p.surface);",
        "  --mk-text-primary: $($p.textPrimary);",
        "  --mk-text-secondary: $($p.textSecondary);",
        "  --mk-accent: $($p.accent);",
        "  --mk-footnote-bg: $($p.footnoteBg);",
        "  --mk-hl-yellow: $($p.highlightYellow);",
        "  --mk-hl-green: $($p.highlightGreen);",
        "  --mk-hl-blue: $($p.highlightBlue);",
        "}"
    )
}
Set-Content -Path $cssPath -Value ($cssLines -join "`n") -Encoding UTF8
Write-Output "Generated Dart, TypeScript, and CSS tokens successfully."
