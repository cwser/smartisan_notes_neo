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

pub fn build_pinyin_and_tokens(title: &str, body: &str, tags: &[String]) -> SearchIndexTokens {
    let title_tokens = segment_text(title);
    let body_tokens = segment_text(body);
    let tags_tokens = tags
        .iter()
        .map(|t| format!("{t} {}", to_pinyin_variants(t)))
        .collect::<Vec<_>>()
        .join(" ");

    let body_sample: String = body.chars().take(1800).collect();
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
    let mut out = Vec::new();
    let mut run_full: Vec<&str> = Vec::new();
    let mut run_init: Vec<char> = Vec::new();

    let flush_run = |out: &mut Vec<String>, run_full: &mut Vec<&str>, run_init: &mut Vec<char>| {
        if run_full.is_empty() {
            return;
        }
        let n = run_full.len();
        for &p in run_full.iter() {
            out.push(p.to_string());
        }
        let all_init: String = run_init.iter().collect();
        out.push(all_init.clone());
        let all_full: String = run_full.concat();
        out.push(all_full);

        let max_suffix = n.min(32);
        for start in 1..max_suffix {
            out.push(run_init[start..].iter().collect());
            if n - start <= 8 {
                out.push(run_full[start..].concat());
            }
        }
        run_full.clear();
        run_init.clear();
    };

    for ch in text.chars() {
        if let Some(py) = ch.to_pinyin() {
            let plain = py.plain();
            run_full.push(plain);
            if let Some(first) = plain.chars().next() {
                run_init.push(first);
            }
        } else {
            flush_run(&mut out, &mut run_full, &mut run_init);
        }
    }
    flush_run(&mut out, &mut run_full, &mut run_init);

    out.join(" ")
}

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
        let tok = build_pinyin_and_tokens(
            "欢迎使用锤子便签",
            "极简高效的本地笔记应用",
            &["效率".into()],
        );
        assert!(tok.title_tokens.contains("锤子"));
        assert!(tok.pinyin_tokens.contains("chuizibianqian"));
        assert!(tok.pinyin_tokens.contains("czbq"));
    }
}

/// FTS handles word boundaries, prefixes, accents and pinyin. These lower
/// priority matches also work inside a token and across short gaps.
pub(crate) struct Query {
    exact: regex::Regex,
    terms: Vec<regex::Regex>,
    near: Option<regex::Regex>,
    typo: Option<String>,
    pub tags_only: bool,
}

impl Query {
    pub fn new(raw: &str) -> anyhow::Result<Self> {
        let tags_only = raw.starts_with('#') && raw.len() > 1;
        let text = if tags_only { raw[1..].trim() } else { raw };
        let insensitive = |s: &str| {
            regex::RegexBuilder::new(&regex::escape(s))
                .case_insensitive(true)
                .build()
        };
        let parts: Vec<_> = text.split_whitespace().collect();
        let terms = if (2..=16).contains(&parts.len()) {
            parts
                .iter()
                .map(|p| insensitive(p))
                .collect::<Result<_, _>>()?
        } else {
            vec![]
        };
        let near = if (2..=14).contains(&text.chars().count())
            && text.chars().all(char::is_alphanumeric)
            && !text.is_ascii()
        {
            let pattern = text
                .chars()
                .map(|c| regex::escape(&c.to_string()))
                .collect::<Vec<_>>()
                .join(".{0,4}?");
            Some(
                regex::RegexBuilder::new(&pattern)
                    .case_insensitive(true)
                    .build()?,
            )
        } else {
            None
        };
        let typo = ((4..=36).contains(&text.len())
            && text.bytes().all(|c| c.is_ascii_alphabetic()))
        .then(|| text.to_ascii_lowercase());
        Ok(Self {
            exact: insensitive(text)?,
            terms,
            near,
            typo,
            tags_only,
        })
    }

    pub fn score(
        &self,
        title: &str,
        body: &str,
        tags: &str,
        fts: Option<f64>,
    ) -> Option<(f64, String, &'static str)> {
        if self.tags_only {
            let values: Vec<String> = serde_json::from_str(tags).ok()?;
            return values.iter().find_map(|tag| {
                self.exact.find(tag).map(|m| {
                    (
                        if m.len() == tag.len() { 100. } else { 90. },
                        snippet(tag, m),
                        "tag",
                    )
                })
            });
        }
        if let Some(m) = self.exact.find(title) {
            return Some((
                if m.len() == title.len() {
                    120.
                } else if m.start() == 0 {
                    110.
                } else {
                    100.
                },
                snippet(title, m),
                "title",
            ));
        }
        if let Some(m) = self.exact.find(body) {
            return Some((
                if self.exact.is_match(tags) { 95. } else { 80. },
                snippet(body, m),
                "phrase",
            ));
        }
        if !self.terms.is_empty()
            && self
                .terms
                .iter()
                .all(|re| re.is_match(title) || re.is_match(body))
        {
            let m = self.terms.iter().find_map(|re| re.find(body))?;
            return Some((75., snippet(body, m), "words"));
        }
        if let Some(rank) = fts {
            return Some((65. + rank.min(8.), String::new(), "fts_pinyin"));
        }
        if let Some(re) = &self.near {
            if let Some(m) = re.find(title) {
                return Some((54., snippet(title, m), "near_title"));
            }
            if let Some(m) = re.find(body) {
                return Some((48., snippet(body, m), "near_body"));
            }
        }
        if let Some(query) = &self.typo {
            for word in title.split(|c: char| !c.is_ascii_alphabetic()) {
                if query.len().abs_diff(word.len()) <= 1
                    && one_edit(query.as_bytes(), word.to_ascii_lowercase().as_bytes())
                {
                    return Some((
                        40.,
                        title.replacen(word, &format!("【{word}】"), 1),
                        "spelling",
                    ));
                }
            }
        }
        None
    }
}

fn one_edit(a: &[u8], b: &[u8]) -> bool {
    let i = a.iter().zip(b).take_while(|(x, y)| x == y).count();
    if i == a.len().min(b.len()) {
        return true;
    }
    match a.len().cmp(&b.len()) {
        std::cmp::Ordering::Less => a[i..] == b[i + 1..],
        std::cmp::Ordering::Greater => a[i + 1..] == b[i..],
        std::cmp::Ordering::Equal => {
            a[i + 1..] == b[i + 1..]
                || (i + 1 < a.len()
                    && a[i] == b[i + 1]
                    && a[i + 1] == b[i]
                    && a[i + 2..] == b[i + 2..])
        }
    }
}

fn snippet(text: &str, m: regex::Match<'_>) -> String {
    let before = &text[..m.start()];
    let start = before.char_indices().rev().nth(9).map_or(0, |(i, _)| i);
    let after: String = text[m.end()..].chars().take(42).collect();
    format!(
        "{}{}【{}】{}",
        if start > 0 { "…" } else { "" },
        &before[start..],
        m.as_str(),
        after
    )
    .replace(['\r', '\n'], " ")
}
