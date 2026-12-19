use serde::{Deserialize, Serialize};
use unicode_normalization::UnicodeNormalization;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum BookFormat {
    Unicode,
    PdfOnly,
    HybridPdfUnicode,
    PdfWithTocIndex,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SemanticSpan {
    pub kind: String,
    pub text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct SeparatedFootnote {
    pub marker_index: i64,
    pub body_display: String,
    pub content_json: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct ParsedPassage {
    pub body_display: String,
    pub content_json: String,
    pub footnotes: Vec<SeparatedFootnote>,
}

/// Map legacy 6-state Maktaba Jibreel BookType integer/name to canonical `BookFormat`.
pub fn map_book_format(legacy_code: i32) -> BookFormat {
    match legacy_code {
        1 => BookFormat::Unicode,
        2 => BookFormat::PdfOnly,
        3 | 5 => BookFormat::HybridPdfUnicode,
        4 | 6 => BookFormat::PdfWithTocIndex,
        _ => BookFormat::Unicode,
    }
}

/// Enforce `AMD-02`: never mark `is_print_verified` true without explicit editorial provenance.
pub fn resolve_print_verified(
    claimed_verified: bool,
    edition_label: Option<&str>,
    publisher_id: Option<&str>,
) -> bool {
    claimed_verified
        && edition_label.is_some_and(|s| !s.trim().is_empty())
        && publisher_id.is_some_and(|s| !s.trim().is_empty())
}

/// Parse lightweight semantic markup (`<qr>..</qr>`, `<hd>..</hd>`, `<urref>..</urref>`, etc.)
/// into NFC `body_display`, structured `content_json`, and separated `footnotes`.
pub fn parse_content_markup(raw_content_f: &str) -> ParsedPassage {
    let normalized: String = raw_content_f.nfc().collect();
    let mut spans: Vec<SemanticSpan> = Vec::new();
    let mut footnotes: Vec<SeparatedFootnote> = Vec::new();
    let mut body_parts: Vec<String> = Vec::new();

    let mut rest = normalized.as_str();
    let mut fn_counter: i64 = 0;

    while let Some(open_idx) = rest.find('<') {
        if open_idx > 0 {
            let plain = &rest[..open_idx];
            body_parts.push(plain.to_string());
            spans.push(SemanticSpan {
                kind: "text".to_string(),
                text: plain.to_string(),
            });
        }

        let after_lt = &rest[open_idx + 1..];
        let Some(gt_idx) = after_lt.find('>') else {
            body_parts.push(rest[open_idx..].to_string());
            break;
        };
        let tag = after_lt[..gt_idx].trim();
        let close_tag = format!("</{tag}>");
        let inner_start = open_idx + 1 + gt_idx + 1;
        let remaining = &rest[inner_start..];

        if let Some(close_idx) = remaining.find(&close_tag) {
            let inner = remaining[..close_idx].trim().to_string();
            if matches!(tag, "urref" | "arref" | "enref") {
                fn_counter += 1;
                let marker = format!("(¬{fn_counter})");
                body_parts.push(marker.clone());
                spans.push(SemanticSpan {
                    kind: "footnote_ref".to_string(),
                    text: marker,
                });
                let fn_json = serde_json::to_string(&vec![SemanticSpan {
                    kind: tag.to_string(),
                    text: inner.clone(),
                }])
                .unwrap_or_else(|_| "[]".to_string());
                footnotes.push(SeparatedFootnote {
                    marker_index: fn_counter,
                    body_display: inner,
                    content_json: fn_json,
                });
            } else {
                body_parts.push(inner.clone());
                spans.push(SemanticSpan {
                    kind: tag.to_string(),
                    text: inner,
                });
            }
            rest = &remaining[close_idx + close_tag.len()..];
        } else {
            body_parts.push(rest[open_idx..inner_start].to_string());
            rest = remaining;
        }
    }

    if !rest.is_empty() && spans.last().is_none_or(|s| s.text != rest) {
        body_parts.push(rest.to_string());
        spans.push(SemanticSpan {
            kind: "text".to_string(),
            text: rest.to_string(),
        });
    }

    let body_display = body_parts.concat();
    let content_json = serde_json::to_string(&spans).unwrap_or_else(|_| "[]".to_string());
    ParsedPassage {
        body_display,
        content_json,
        footnotes,
    }
}
