use serde::{Deserialize, Serialize};
use unicode_normalization::UnicodeNormalization;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SearchMode {
    #[serde(alias = "exact", alias = "EXACT")]
    Exact,
    #[serde(alias = "broad", alias = "BROAD")]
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
/// `ھ` (U+06BE), `ة` (U+0629), `ے` (U+06D2), `ں` (U+06BA), and `ۂ` (U+06C2) strictly distinct.
#[inline]
fn fold_broad_char(c: char) -> char {
    match c {
        'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
        'ى' | 'ی' => 'ي',
        'ک' => 'ك',
        // Explicitly preserve Urdu/Arabic distinct letters:
        // U+06C1 (ہ), U+06BE (ھ), U+0629 (ة), U+06D2 (ے), U+06BA (ں), U+06C2 (ۂ).
        other => other,
    }
}

#[inline]
fn is_zwnj(c: char) -> bool {
    c == '\u{200C}'
}

/// Tokenize NFC `body_display` into normalized tokens with exact Unicode scalar offsets.
pub fn tokenize_with_offsets(body_display: &str, mode: SearchMode) -> Vec<NormalizedToken> {
    let nfc: String = body_display.nfc().collect();
    let mut tokens = Vec::new();

    let mut cur_term = String::new();
    let mut cur_start: Option<usize> = None;
    let mut cur_end: usize = 0;

    for (scalar_idx, ch) in nfc.chars().enumerate() {
        let is_sep = !(ch.is_alphanumeric() || unicode_normalization::char::is_combining_mark(ch)
            || is_zwnj(ch) || is_tatweel(ch));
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
                    // ZWNJ (U+200C) is preserved in Exact mode for exact compound matching.
                    cur_term.extend(ch.to_lowercase());
                }
            }
            SearchMode::Broad => {
                if !is_arabic_diacritic_or_tatweel(ch) && !is_zwnj(ch) {
                    // ZWNJ (U+200C) is dropped in Broad mode so خوب‌صورت matches خوبصورت.
                    cur_term.extend(fold_broad_char(ch).to_lowercase());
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn urdu_distinct_letters_and_zwnj_rules() {
        // Distinct Urdu letters preserved in both Exact and Broad modes.
        assert_ne!(
            normalize_query("میں", SearchMode::Broad),
            normalize_query("مین", SearchMode::Broad)
        );
        assert_ne!(
            normalize_query("کے", SearchMode::Broad),
            normalize_query("کی", SearchMode::Broad)
        );
        assert_ne!(
            normalize_query("ۂ", SearchMode::Broad),
            normalize_query("ہ", SearchMode::Broad)
        );

        // ZWNJ preserved in Exact mode, collapsed in Broad mode so compounds match seamlessly.
        let exact = normalize_query("خوب\u{200C}صورت", SearchMode::Exact);
        assert!(exact.contains('\u{200C}'));
        assert_eq!(
            normalize_query("خوب\u{200C}صورت", SearchMode::Broad),
            normalize_query("خوبصورت", SearchMode::Broad)
        );

        // Bare و is treated as a normal token (never stripped as a boolean AND operator).
        assert_eq!(
            normalize_query("قرآن و سنت", SearchMode::Exact),
            "قرآن و سنت"
        );
    }
}
