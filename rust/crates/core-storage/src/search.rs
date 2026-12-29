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
        let tok = build_pinyin_and_tokens("欢迎使用锤子便签", "极简高效的本地笔记应用", &["效率".into()]);
        assert!(tok.title_tokens.contains("锤子"));
        assert!(tok.pinyin_tokens.contains("chuizibianqian"));
        assert!(tok.pinyin_tokens.contains("czbq"));
    }
}
