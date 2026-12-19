// GENERATED CODE - DO NOT MODIFY BY HAND
// Source: config/theme_tokens.json (v1.0.0)

export const themeTokens = {
    "$schema":  "https://maktabatulkabeer.example.org/schemas/theme_tokens.v1.json",
    "version":  "1.0.0",
    "accessibility":  {
                          "minTextContrastRatio":  4.5,
                          "minTouchTargetPx":  44,
                          "minTouchSpacingPx":  8
                      },
    "palettes":  {
                     "light":  {
                                   "background":  "#FAF8F5",
                                   "surface":  "#FFFFFF",
                                   "textPrimary":  "#1A1918",
                                   "textSecondary":  "#524F4A",
                                   "accent":  "#1B5E20",
                                   "footnoteBg":  "#F2EFE9",
                                   "highlightYellow":  "#FFF59D",
                                   "highlightGreen":  "#C8E6C9",
                                   "highlightBlue":  "#BBDEFB"
                               },
                     "sepia":  {
                                   "background":  "#F4ECD8",
                                   "surface":  "#FAF3E3",
                                   "textPrimary":  "#2B2118",
                                   "textSecondary":  "#5C4B3B",
                                   "accent":  "#6D4C41",
                                   "footnoteBg":  "#EADFC6",
                                   "highlightYellow":  "#FFE082",
                                   "highlightGreen":  "#C5E1A5",
                                   "highlightBlue":  "#B3E5FC"
                               },
                     "dark":  {
                                  "background":  "#18191B",
                                  "surface":  "#222428",
                                  "textPrimary":  "#ECEEF2",
                                  "textSecondary":  "#A8B0BC",
                                  "accent":  "#66BB6A",
                                  "footnoteBg":  "#2A2D32",
                                  "highlightYellow":  "#5C5318",
                                  "highlightGreen":  "#1E4620",
                                  "highlightBlue":  "#1A3B5C"
                              },
                     "amoled":  {
                                    "background":  "#000000",
                                    "surface":  "#0E0F11",
                                    "textPrimary":  "#F0F2F5",
                                    "textSecondary":  "#9EA6B2",
                                    "accent":  "#81C784",
                                    "footnoteBg":  "#16181C",
                                    "highlightYellow":  "#5C5318",
                                    "highlightGreen":  "#1E4620",
                                    "highlightBlue":  "#1A3B5C"
                                }
                 },
    "typography":  {
                       "quran":  {
                                     "fontFamily":  "Amiri",
                                     "defaultSizeSp":  24,
                                     "lineHeightMultiplier":  1.85
                                 },
                       "hadith":  {
                                      "fontFamily":  "Amiri",
                                      "defaultSizeSp":  20,
                                      "lineHeightMultiplier":  1.75
                                  },
                       "arabicReading":  {
                                             "fontFamily":  "Amiri",
                                             "license":  "SIL-OFL-1.1",
                                             "defaultSizeSp":  20,
                                             "lineHeightMultiplier":  1.7
                                         },
                       "arabicUi":  {
                                        "fontFamily":  "Noto Sans Arabic",
                                        "license":  "SIL-OFL-1.1",
                                        "defaultSizeSp":  15,
                                        "lineHeightMultiplier":  1.5
                                    },
                       "urduNastaliq":  {
                                            "fontFamily":  "Mehr Nastaliq Web",
                                            "license":  "SIL-OFL-1.1",
                                            "deliveryMode":  "on_demand_r2_font_pack",
                                            "defaultSizeSp":  20,
                                            "lineHeightMultiplier":  2.05
                                        },
                       "english":  {
                                       "fontFamily":  "Inter",
                                       "license":  "SIL-OFL-1.1",
                                       "defaultSizeSp":  16,
                                       "lineHeightMultiplier":  1.5
                                   }
                   }
} as const;
export type ThemePaletteName = keyof typeof themeTokens.palettes;
