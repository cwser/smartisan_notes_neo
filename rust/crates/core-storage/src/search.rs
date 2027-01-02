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
    let mut out = String::with_capacity(text.len() + text.len() / 2);
    for w in words {
        let trimmed = w.trim();
        if !trimmed.is_empty() {
            if !out.is_empty() {
                out.push(' ');
            }
            out.push_str(trimmed);
        }
    }
    out
}

pub fn to_pinyin_variants(text: &str) -> String {
    let mut out = String::with_capacity(text.len() * 3);
    let mut run_full: Vec<&'static str> = Vec::with_capacity(32);
    let mut run_init: Vec<u8> = Vec::with_capacity(32);

    let flush_run = |out: &mut String, run_full: &mut Vec<&'static str>, run_init: &mut Vec<u8>| {
        if run_full.is_empty() {
            return;
        }
        let n = run_full.len();
        for &p in run_full.iter() {
            if !out.is_empty() {
                out.push(' ');
            }
            out.push_str(p);
        }
        if !out.is_empty() {
            out.push(' ');
        }
        for &b in run_init.iter() {
            out.push(b as char);
        }
        out.push(' ');
        for &p in run_full.iter() {
            out.push_str(p);
        }

        let max_suffix = n.min(32);
        for start in 1..max_suffix {
            out.push(' ');
            for &b in &run_init[start..] {
                out.push(b as char);
            }
            if n - start <= 8 {
                out.push(' ');
                for &p in &run_full[start..] {
                    out.push_str(p);
                }
            }
        }
        run_full.clear();
        run_init.clear();
    };

    for ch in text.chars() {
        if let Some(py) = ch.to_pinyin() {
            let plain = py.plain();
            run_full.push(plain);
            if let Some(&first) = plain.as_bytes().first() {
                run_init.push(first);
            }
        } else {
            flush_run(&mut out, &mut run_full, &mut run_init);
        }
    }
    flush_run(&mut out, &mut run_full, &mut run_init);

    out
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

/// SIMD-accelerated literal case-insensitive matcher avoiding regex NFA overhead on hot scan paths.
struct FastLit {
    finder: Option<memchr::memmem::Finder<'static>>,
    raw_len: usize,
    lower_bytes: Vec<u8>,
    case_sensitive_direct: bool,
    fallback_re: Option<regex::Regex>,
}

impl FastLit {
    fn new(s: &str) -> anyhow::Result<Self> {
        let has_ascii_alpha = s.bytes().any(|b| b.is_ascii_alphabetic());
        let has_non_ascii_cased = s.chars().any(|c| !c.is_ascii() && (c.is_uppercase() || c.is_lowercase()));
        let case_sensitive_direct = !has_ascii_alpha && !has_non_ascii_cased;
        let finder = if case_sensitive_direct {
            Some(memchr::memmem::Finder::new(s.as_bytes()).into_owned())
        } else {
            None
        };
        let fallback_re = if has_non_ascii_cased {
            Some(
                regex::RegexBuilder::new(&regex::escape(s))
                    .case_insensitive(true)
                    .build()?,
            )
        } else {
            None
        };
        Ok(Self {
            finder,
            raw_len: s.len(),
            lower_bytes: s.to_ascii_lowercase().into_bytes(),
            case_sensitive_direct,
            fallback_re,
        })
    }

    #[inline]
    fn find(&self, haystack: &str) -> Option<(usize, usize)> {
        if let Some(finder) = &self.finder {
            return finder.find(haystack.as_bytes()).map(|s| (s, s + self.raw_len));
        }
        if let Some(re) = &self.fallback_re {
            return re.find(haystack).map(|m| (m.start(), m.end()));
        }
        find_ascii_ci(haystack.as_bytes(), &self.lower_bytes)
    }

    #[inline]
    fn is_match(&self, haystack: &str) -> bool {
        self.find(haystack).is_some()
    }
}

#[inline]
fn find_ascii_ci(hay: &[u8], needle_lower: &[u8]) -> Option<(usize, usize)> {
    let nlen = needle_lower.len();
    if nlen == 0 {
        return Some((0, 0));
    }
    if nlen > hay.len() {
        return None;
    }
    let first_l = needle_lower[0];
    let first_u = first_l.to_ascii_uppercase();
    let max_start = hay.len() - nlen + 1;
    let mut offset = 0;
    while offset < max_start {
        let rel = if first_l == first_u {
            memchr::memchr(first_l, &hay[offset..max_start])?
        } else {
            memchr::memchr2(first_l, first_u, &hay[offset..max_start])?
        };
        let pos = offset + rel;
        let mut matched = true;
        for j in 1..nlen {
            if hay[pos + j].to_ascii_lowercase() != needle_lower[j] {
                matched = false;
                break;
            }
        }
        if matched {
            return Some((pos, pos + nlen));
        }
        offset = pos + 1;
    }
    None
}

/// FTS handles word boundaries, prefixes, accents and pinyin. These lower
/// priority matches also work inside a token and across short gaps.
pub(crate) struct Query {
    exact: FastLit,
    terms: Vec<FastLit>,
    near: Option<regex::Regex>,
    near_first: Option<memchr::memmem::Finder<'static>>,
    near_last: Option<memchr::memmem::Finder<'static>>,
    typo: Option<String>,
    pub tags_only: bool,
    pub raw_text: String,
}

impl Query {
    pub fn new(raw: &str) -> anyhow::Result<Self> {
        let tags_only = raw.starts_with('#') && raw.len() > 1;
        let text = if tags_only { raw[1..].trim() } else { raw };
        let parts: Vec<_> = text.split_whitespace().collect();
        let terms = if (2..=16).contains(&parts.len()) {
            parts
                .iter()
                .map(|p| FastLit::new(p))
                .collect::<Result<_, _>>()?
        } else {
            vec![]
        };
        let (near, near_first, near_last) = if (2..=14).contains(&text.chars().count())
            && text.chars().all(char::is_alphanumeric)
            && !text.is_ascii()
        {
            let pattern = text
                .chars()
                .map(|c| regex::escape(&c.to_string()))
                .collect::<Vec<_>>()
                .join(".{0,4}?");
            let mut chs = text.chars();
            let first = chs.next().map(|c| {
                let mut buf = [0u8; 4];
                memchr::memmem::Finder::new(c.encode_utf8(&mut buf).as_bytes()).into_owned()
            });
            let last = chs.next_back().map(|c| {
                let mut buf = [0u8; 4];
                memchr::memmem::Finder::new(c.encode_utf8(&mut buf).as_bytes()).into_owned()
            });
            (
                Some(
                    regex::RegexBuilder::new(&pattern)
                        .case_insensitive(true)
                        .build()?,
                ),
                first,
                last,
            )
        } else {
            (None, None, None)
        };
        let typo = ((4..=36).contains(&text.len())
            && text.bytes().all(|c| c.is_ascii_alphabetic()))
        .then(|| text.to_ascii_lowercase());
        Ok(Self {
            exact: FastLit::new(text)?,
            terms,
            near,
            near_first,
            near_last,
            typo,
            tags_only,
            raw_text: text.to_string(),
        })
    }

    pub fn has_terms(&self) -> bool {
        !self.terms.is_empty()
    }

    pub fn has_near(&self) -> bool {
        self.near.is_some()
    }

    pub fn is_direct_utf8_substr(&self) -> bool {
        self.exact.case_sensitive_direct
    }

    pub fn has_typo(&self) -> bool {
        self.typo.is_some()
    }

    pub fn like_pattern(&self) -> String {
        let mut pat = String::with_capacity(self.raw_text.len() + 4);
        pat.push('%');
        for ch in self.raw_text.chars() {
            if matches!(ch, '%' | '_' | '\\') {
                pat.push('\\');
            }
            pat.push(ch);
        }
        pat.push('%');
        pat
    }

    /// Score title-only typo match without touching note body.
    pub fn score_typo_title(&self, title: &str) -> Option<(f64, &'static str, u8, (usize, usize))> {
        let query = self.typo.as_ref()?;
        for word in title.split(|c: char| !c.is_ascii_alphabetic()) {
            if query.len().abs_diff(word.len()) <= 1
                && one_edit(query.as_bytes(), word.to_ascii_lowercase().as_bytes())
                && let Some(pos) = title.find(word)
            {
                return Some((40., "spelling", 1, (pos, pos + word.len())));
            }
        }
        None
    }

    /// Score exact title/body match (tier >= 80).
    pub fn score_exact(
        &self,
        title: &str,
        body: &str,
        tags: &str,
    ) -> Option<(f64, &'static str, u8, (usize, usize))> {
        if let Some(span) = self.exact.find(title) {
            let score = if span.1 - span.0 == title.len() {
                120.
            } else if span.0 == 0 {
                110.
            } else {
                100.
            };
            return Some((score, "title", 1, span));
        }
        if let Some(span) = self.exact.find(body) {
            let score = if self.exact.is_match(tags) { 95. } else { 80. };
            return Some((score, "phrase", 2, span));
        }
        None
    }

    /// Score multi-term words match (tier 75).
    pub fn score_terms(
        &self,
        title: &str,
        body: &str,
    ) -> Option<(f64, &'static str, u8, (usize, usize))> {
        if !self.terms.is_empty()
            && self
                .terms
                .iter()
                .all(|t| t.is_match(title) || t.is_match(body))
        {
            let span = self.terms.iter().find_map(|t| t.find(body))?;
            return Some((75., "words", 2, span));
        }
        None
    }

    /// Score Chinese near-gap match (tier 48..54) with dual SIMD anchor pre-filter.
    pub fn score_near(
        &self,
        title: &str,
        body: &str,
    ) -> Option<(f64, &'static str, u8, (usize, usize))> {
        let re = self.near.as_ref()?;
        let has_anchors = |s: &str| {
            let b = s.as_bytes();
            self.near_first.as_ref().is_none_or(|f| f.find(b).is_some())
                && self.near_last.as_ref().is_none_or(|f| f.find(b).is_some())
        };
        if has_anchors(title)
            && let Some(m) = re.find(title)
        {
            return Some((54., "near_title", 1, (m.start(), m.end())));
        }
        if has_anchors(body)
            && let Some(m) = re.find(body)
        {
            return Some((48., "near_body", 2, (m.start(), m.end())));
        }
        None
    }

    pub fn build_snippet(
        &self,
        title: &str,
        body: &str,
        source_sel: u8,
        span: (usize, usize),
    ) -> String {
        match source_sel {
            1 => snippet_span(title, span.0, span.1),
            2 => snippet_span(body, span.0, span.1),
            _ => String::new(),
        }
    }

    pub fn score_tag(&self, tag: &str) -> Option<(f64, String)> {
        self.exact.find(tag).map(|span| {
            (
                if span.1 - span.0 == tag.len() { 100. } else { 90. },
                snippet_span(tag, span.0, span.1),
            )
        })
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

fn snippet_span(text: &str, start_byte: usize, end_byte: usize) -> String {
    let before = &text[..start_byte];
    let start = before.char_indices().rev().nth(9).map_or(0, |(i, _)| i);
    let after: String = text[end_byte..].chars().take(42).collect();
    format!(
        "{}{}【{}】{}",
        if start > 0 { "…" } else { "" },
        &before[start..],
        &text[start_byte..end_byte],
        after
    )
    .replace(['\r', '\n'], " ")
}
