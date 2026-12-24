use serde::{Deserialize, Serialize};

/// Separate Arabic morphology evaluation module (decoupled from core Exact/Broad tokenizers).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MorphologyCandidate {
    pub surface: String,
    pub stripped_stem: String,
}

const PREFIXES: &[&str] = &[
    "وال", "بال", "كال", "فال", "لل", "ال", "و", "ف", "ب", "ك", "ل",
];
const SUFFIXES: &[&str] = &[
    "كما", "هما", "هم", "هن", "كم", "كن", "نا", "ها", "ات", "ون", "ين", "ان",
];

/// Lightweight rule-based Arabic stemmer evaluated separately from `text_exact` / `text_broad`.
pub fn evaluate_arabic_morphology(word: &str) -> MorphologyCandidate {
    let mut stem = word.to_string();
    for p in PREFIXES {
        if stem.starts_with(p) && stem.chars().count() > p.chars().count() + 2 {
            stem = stem.strip_prefix(p).unwrap_or(&stem).to_string();
            break;
        }
    }
    for s in SUFFIXES {
        if stem.ends_with(s) && stem.chars().count() > s.chars().count() + 2 {
            stem = stem.strip_suffix(s).unwrap_or(&stem).to_string();
            break;
        }
    }
    MorphologyCandidate {
        surface: word.to_string(),
        stripped_stem: stem,
    }
}
