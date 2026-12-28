use std::sync::OnceLock;

use jieba_rs::Jieba;
use pinyin::ToPinyin;

fn jieba() -> &'static Jieba {
    static INSTANCE: OnceLock<Jieba> = OnceLock::new();
    INSTANCE.get_or_init(Jieba::new)
}

#[derive(Debug, Clone)]
pub struct SearchIndexTokens {
    pub title_tokens: String,
    pub body_tokens: String,
    pub pinyin_tokens: String,
    pub tags_tokens: String,
}

/// Builds Jieba Chinese segmentation + full Pinyin + Pinyin initials tokens
/// so SQLite FTS5 matches Chinese phrases, partial words, English, full pinyin ("chuizi"),
/// and pinyin initials ("czbq").
pub fn build_pinyin_and_tokens(title: &str, body: &str, tags: &[String]) -> SearchIndexTokens {
    let title_tokens = segment_text(title);
    let body_tokens = segment_text(body);
    let tags_tokens = tags
        .iter()
        .map(|t| format!("{t} {}", to_pinyin_variants(t)))
        .collect::<Vec<_>>()
        .join(" ");

    // Index full + initials pinyin for title and first 2000 chars of body
    let body_sample: String = body.chars().take(2000).collect();
    let pinyin_tokens = format!(
        "{} {}",
        to_pinyin_variants(title),
        to_pinyin_variants(&body_sample)
    );

    SearchIndexTokens {
        title_tokens,
        body_tokens,
        pinyin_tokens,
        tags_tokens,
    }
}

pub fn segment_text(text: &str) -> String {
    let words = jieba().cut_for_search(text, true);
    words
        .into_iter()
        .map(str::trim)
        .filter(|w| !w.is_empty())
        .collect::<Vec<_>>()
        .join(" ")
}

pub fn to_pinyin_variants(text: &str) -> String {
    let mut spaced_full = Vec::new();
    let mut joined_full = String::new();
    let mut joined_initials = String::new();
    let mut spaced_initials = Vec::new();

    for ch in text.chars() {
        if let Some(py) = ch.to_pinyin() {
            let plain = py.plain();
            spaced_full.push(plain.to_string());
            joined_full.push_str(plain);
            if let Some(first) = plain.chars().next() {
                joined_initials.push(first);
                spaced_initials.push(first.to_string());
            }
        } else if ch.is_whitespace() || ch.is_ascii_punctuation() {
            if !joined_full.ends_with(' ') && !joined_full.is_empty() {
                joined_full.push(' ');
            }
            if !joined_initials.ends_with(' ') && !joined_initials.is_empty() {
                joined_initials.push(' ');
            }
        }
    }

    format!(
        "{} {} {} {}",
        spaced_full.join(" "),
        joined_full,
        joined_initials,
        spaced_initials.join(" ")
    )
}

/// Converts a user search query into a safe FTS5 MATCH expression with prefix matching.
pub fn tokenize_query(raw: &str) -> Option<String> {
    let cleaned = raw.trim();
    if cleaned.is_empty() {
        return None;
    }

    let mut terms = Vec::new();
    for part in jieba().cut(cleaned, false) {
        let token: String = part
            .chars()
            .filter(|c| c.is_alphanumeric() || *c == '_')
            .collect();
        if !token.is_empty() {
            terms.push(format!("\"{}\"*", token.replace('"', "")));
        }
    }

    if terms.is_empty() {
        None
    } else {
        Some(terms.join(" AND "))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generates_chinese_and_pinyin_tokens() {
        let tok = build_pinyin_and_tokens("锤子便签", "极简高效的本地笔记应用", &["效率".into()]);
        assert!(tok.title_tokens.contains("锤子"));
        assert!(tok.pinyin_tokens.contains("chuizibianqian"));
        assert!(tok.pinyin_tokens.contains("czbq"));
        assert!(tok.tags_tokens.contains("xiaolv") || tok.tags_tokens.contains("xl"));
    }
}
