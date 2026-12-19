use serde::{Deserialize, Serialize};
use unicode_normalization::UnicodeNormalization;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SearchMode {
    Exact,
    Broad,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct NormalizedToken {
    pub term: String,
    /// 0-based half-open `[scalar_start, scalar_end)` over NFC `body_display`.
    pub scalar_start: usize,
    pub scalar_end: usize,
}

#[inline]
fn is_arabic_diacritic_or_tatweel(c: char) -> bool {
    matches!(c, '\u{0640}' | '\u{064B}'..='\u{065F}' | '\u{0670}')
}

#[inline]
fn is_tatweel(c: char) -> bool {
    c == '\u{0640}'
}

/// Normalize a single character in `Broad` mode while keeping `ہ` (U+06C1),
/// `ھ` (U+06BE), and `ة` (U+0629) strictly distinct.
#[inline]
fn fold_broad_char(c: char) -> char {
    match c {
        'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
        'ى' | 'ی' => 'ي',
        'ک' => 'ك',
        // Explicitly preserve U+06C1 (ہ), U+06BE (ھ), and U+0629 (ة) distinct.
        other => other,
    }
}

/// Tokenize NFC `body_display` into normalized tokens with exact Unicode scalar offsets.
pub fn tokenize_with_offsets(body_display: &str, mode: SearchMode) -> Vec<NormalizedToken> {
    let nfc: String = body_display.nfc().collect();
    let mut tokens = Vec::new();

    let mut cur_term = String::new();
    let mut cur_start: Option<usize> = None;
    let mut cur_end: usize = 0;

    for (scalar_idx, ch) in nfc.chars().enumerate() {
        let is_sep = ch.is_whitespace() || ch.is_ascii_punctuation() || matches!(ch, '،' | '؛' | '؟' | '۔' | '«' | '»' | '﴿' | '﴾');
        if is_sep {
            if let Some(start) = cur_start.take() {
                if !cur_term.is_empty() {
                    tokens.push(NormalizedToken {
                        term: std::mem::take(&mut cur_term),
                        scalar_start: start,
                        scalar_end: cur_end,
                    });
                }
            }
            continue;
        }

        if cur_start.is_none() {
            cur_start = Some(scalar_idx);
        }
        cur_end = scalar_idx + 1;

        match mode {
            SearchMode::Exact => {
                if !is_tatweel(ch) {
                    cur_term.push(ch);
                }
            }
            SearchMode::Broad => {
                if !is_arabic_diacritic_or_tatweel(ch) {
                    cur_term.push(fold_broad_char(ch));
                }
            }
        }
    }

    if let Some(start) = cur_start {
        if !cur_term.is_empty() {
            tokens.push(NormalizedToken {
                term: cur_term,
                scalar_start: start,
                scalar_end: cur_end,
            });
        }
    }

    tokens
}

pub fn normalize_query(query: &str, mode: SearchMode) -> String {
    tokenize_with_offsets(query, mode)
        .into_iter()
        .map(|t| t.term)
        .collect::<Vec<_>>()
        .join(" ")
}
