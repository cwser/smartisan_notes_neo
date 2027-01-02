use std::collections::BTreeSet;
use std::sync::OnceLock;

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use regex::Regex;
use serde::{Deserialize, Serialize};

use crate::model::{Note, PaperStyle, sha256_hex};

#[derive(Debug, Clone, Default)]
pub struct ParsedMarkdownMeta {
    pub title: String,
    pub excerpt: String,
    pub word_count: i64,
    pub char_count: i64,
    pub checklist_done: i64,
    pub checklist_total: i64,
    pub tags: Vec<String>,
    pub wiki_links: Vec<String>,
    pub attachment_hashes: Vec<String>,
}

fn tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?:^|\s)#([\p{Han}A-Za-z0-9_/\-]{1,40})").expect("valid tag regex")
    })
}

fn wiki_link_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\[\[([^\[\]\n]{1,120})\]\]").expect("valid wiki link regex"))
}

fn attachment_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"!\[[^\]]*\]\(attachment://([a-fA-F0-9]{64})\)")
            .expect("valid attachment regex")
    })
}

fn md_strip_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"^#{1,6}\s+|^>\s*(?:(?i)\[!(?:NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]\s*)?|^[-*+]\s+\[[ xX]\]\s+|^[-*+]\s+|^\d+\.\s+|[`*_~]")
            .expect("valid strip regex")
    })
}

fn gfm_html_tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)</?(?:p|div|h[1-6]|mark|details|summary)(?:\s+[^>]*)?>")
            .expect("valid gfm html tag regex")
    })
}

pub fn extract_markdown_meta(content: &str) -> ParsedMarkdownMeta {
    let mut title = String::new();
    let mut excerpt_parts = Vec::with_capacity(3);
    let mut checklist_done = 0i64;
    let mut checklist_total = 0i64;
    let mut tags = BTreeSet::new();
    let mut wiki_links = BTreeSet::new();
    let mut attachments = Vec::new();
    let mut seen_attachments = BTreeSet::new();
    let mut in_code_fence = false;

    for raw_line in content.lines() {
        let trimmed = raw_line.trim();
        if trimmed.starts_with("```") {
            in_code_fence = !in_code_fence;
            continue;
        }
        if !in_code_fence {
            if trimmed.starts_with("- [x] ") || trimmed.starts_with("- [X] ") {
                checklist_total += 1;
                checklist_done += 1;
            } else if trimmed.starts_with("- [ ] ") {
                checklist_total += 1;
            }

            let bytes = raw_line.as_bytes();
            if bytes.contains(&b'#') {
                for cap in tag_regex().captures_iter(raw_line) {
                    if let Some(m) = cap.get(1) {
                        tags.insert(m.as_str().to_string());
                    }
                }
            }
            if raw_line.contains("[[") {
                for cap in wiki_link_regex().captures_iter(raw_line) {
                    if let Some(m) = cap.get(1) {
                        let link = m.as_str().split('|').next().unwrap_or("").trim();
                        if !link.is_empty() {
                            wiki_links.insert(link.to_string());
                        }
                    }
                }
            }
            if raw_line.contains("attachment://") {
                for cap in attachment_regex().captures_iter(raw_line) {
                    if let Some(m) = cap.get(1) {
                        let h = m.as_str().to_ascii_lowercase();
                        if seen_attachments.insert(h.clone()) {
                            attachments.push(h);
                        }
                    }
                }
            }
        }

        // Only parse title/excerpt lines until we have title + 3 excerpt lines.
        if !title.is_empty() && excerpt_parts.len() >= 3 {
            continue;
        }
        if trimmed.is_empty() || trimmed.starts_with("![") {
            continue;
        }
        let cleaned = if trimmed.as_bytes().contains(&b'<') {
            let without_html = gfm_html_tag_regex().replace_all(trimmed, "");
            md_strip_regex()
                .replace_all(without_html.trim(), "")
                .trim()
                .to_string()
        } else {
            md_strip_regex()
                .replace_all(trimmed, "")
                .trim()
                .to_string()
        };
        if cleaned.is_empty() {
            continue;
        }
        if title.is_empty() {
            title = truncate_chars(&cleaned, 80);
        } else if excerpt_parts.len() < 3 {
            excerpt_parts.push(cleaned);
        }
    }

    if title.is_empty() {
        title = if !attachments.is_empty() {
            "图片便签".to_string()
        } else {
            "无标题便签".to_string()
        };
    }

    let excerpt = truncate_chars(&excerpt_parts.join(" "), 140);
    let (word_count, char_count) = count_cjk_and_words_skipping_gfm_tags(content);

    ParsedMarkdownMeta {
        title,
        excerpt,
        word_count,
        char_count,
        checklist_done,
        checklist_total,
        tags: tags.into_iter().collect(),
        wiki_links: wiki_links.into_iter().collect(),
        attachment_hashes: attachments,
    }
}

/// Zero-allocation single-pass CJK + Latin word/char counter that skips GFM HTML tags inline.
fn count_cjk_and_words_skipping_gfm_tags(text: &str) -> (i64, i64) {
    let bytes = text.as_bytes();
    if !bytes.contains(&b'<') {
        return count_cjk_and_words(text);
    }
    let mut words = 0i64;
    let mut chars = 0i64;
    let mut in_latin = false;
    let mut i = 0usize;
    let len = bytes.len();

    while i < len {
        if bytes[i] == b'<' {
            if let Some(tag_end) = match_gfm_html_tag_len(&bytes[i..]) {
                in_latin = false;
                i += tag_end;
                continue;
            }
        }
        let b = bytes[i];
        if b < 0x80 {
            if !b.is_ascii_whitespace() {
                chars += 1;
            }
            if b.is_ascii_alphanumeric() {
                if !in_latin {
                    words += 1;
                    in_latin = true;
                }
            } else {
                in_latin = false;
            }
            i += 1;
        } else {
            let ch = text[i..].chars().next().unwrap();
            let ch_len = ch.len_utf8();
            if !ch.is_whitespace() {
                chars += 1;
            }
            if is_cjk(ch) {
                in_latin = false;
                words += 1;
            } else if ch.is_alphanumeric() {
                if !in_latin {
                    words += 1;
                    in_latin = true;
                }
            } else {
                in_latin = false;
            }
            i += ch_len;
        }
    }
    (words, chars)
}

#[inline]
fn match_gfm_html_tag_len(slice: &[u8]) -> Option<usize> {
    if slice.len() < 3 || slice[0] != b'<' {
        return None;
    }
    let mut pos = 1usize;
    if slice[pos] == b'/' {
        pos += 1;
    }
    let name_start = pos;
    while pos < slice.len() && slice[pos].is_ascii_alphanumeric() {
        pos += 1;
    }
    let name = &slice[name_start..pos];
    let is_gfm_tag = match name.len() {
        1 => name[0].eq_ignore_ascii_case(&b'p'),
        2 => name[0].eq_ignore_ascii_case(&b'h') && (b'1'..=b'6').contains(&name[1]),
        3 => name.eq_ignore_ascii_case(b"div"),
        4 => name.eq_ignore_ascii_case(b"mark"),
        7 => name.eq_ignore_ascii_case(b"details") || name.eq_ignore_ascii_case(b"summary"),
        _ => false,
    };
    if !is_gfm_tag || pos >= slice.len() {
        return None;
    }
    if slice[pos] == b'>' {
        return Some(pos + 1);
    }
    if !slice[pos].is_ascii_whitespace() {
        return None;
    }
    // Scan until '>' without crossing newline
    while pos < slice.len() {
        let b = slice[pos];
        if b == b'>' {
            return Some(pos + 1);
        }
        if b == b'\n' || b == b'<' {
            return None;
        }
        pos += 1;
    }
    None
}

fn truncate_chars(s: &str, max_chars: usize) -> String {
    let mut out = String::new();
    for (i, ch) in s.chars().enumerate() {
        if i >= max_chars {
            out.push('…');
            break;
        }
        out.push(ch);
    }
    out
}

/// Accurate CJK + Latin word counter:
/// Each CJK ideograph counts as 1 word; contiguous ASCII/Latin alphanumerics count as 1 word.
pub fn count_cjk_and_words(text: &str) -> (i64, i64) {
    let mut words = 0i64;
    let mut chars = 0i64;
    let mut in_latin = false;

    for ch in text.chars() {
        if !ch.is_whitespace() {
            chars += 1;
        }
        if is_cjk(ch) {
            if in_latin {
                in_latin = false;
            }
            words += 1;
        } else if ch.is_alphanumeric() {
            if !in_latin {
                words += 1;
                in_latin = true;
            }
        } else {
            in_latin = false;
        }
    }
    (words, chars)
}

fn is_cjk(ch: char) -> bool {
    matches!(
        ch as u32,
        0x4E00..=0x9FFF
            | 0x3400..=0x4DBF
            | 0x20000..=0x2A6DF
            | 0xF900..=0xFAFF
            | 0x3040..=0x30FF
            | 0xAC00..=0xD7AF
    )
}

#[derive(Debug, Serialize, Deserialize)]
struct NoteFrontmatter {
    id: String,
    folder_id: Option<String>,
    paper_style: PaperStyle,
    is_pinned: bool,
    is_starred: bool,
    is_locked: bool,
    sort_order: f64,
    rev: i64,
    created_at: DateTime<Utc>,
    updated_at: DateTime<Utc>,
    deleted_at: Option<DateTime<Utc>>,
}

/// Lossless, human-readable Markdown + JSON-frontmatter serialization for Nutstore WebDAV sync
/// and open export.
pub fn to_markdown_document(note: &Note) -> Result<String> {
    let fm = NoteFrontmatter {
        id: note.id.clone(),
        folder_id: note.folder_id.clone(),
        paper_style: note.paper_style,
        is_pinned: note.is_pinned,
        is_starred: note.is_starred,
        is_locked: note.is_locked,
        sort_order: note.sort_order,
        rev: note.rev,
        created_at: note.created_at,
        updated_at: note.updated_at,
        deleted_at: note.deleted_at,
    };
    let header_json = serde_json::to_string_pretty(&fm)?;
    let body = if note.is_locked {
        note.encrypted_payload
            .as_deref()
            .context("私密便签缺少密文")?
    } else {
        &note.content
    };
    Ok(format!("---smartisan-neo\n{header_json}\n---\n{body}"))
}

pub fn from_markdown_document(doc: &str) -> Result<Note> {
    const PREFIX: &str = "---smartisan-neo\n";
    let rest = doc
        .strip_prefix(PREFIX)
        .context("Missing Smartisan Neo frontmatter header")?;
    let sep = rest
        .find("\n---\n")
        .context("Missing frontmatter closing delimiter")?;
    let header_str = &rest[..sep];
    let body = &rest[sep + 5..];
    let fm: NoteFrontmatter =
        serde_json::from_str(header_str).context("Invalid note frontmatter JSON")?;

    if fm.is_locked {
        let title = "私密便签".to_string();
        Ok(Note {
            id: fm.id,
            folder_id: fm.folder_id,
            title,
            content: String::new(),
            excerpt: "正文已加密".to_string(),
            paper_style: fm.paper_style,
            is_pinned: fm.is_pinned,
            is_starred: fm.is_starred,
            is_locked: true,
            encrypted_payload: Some(body.to_string()),
            sort_order: fm.sort_order,
            word_count: 0,
            char_count: 0,
            has_images: false,
            checklist_done: 0,
            checklist_total: 0,
            tags: Vec::new(),
            wiki_links: Vec::new(),
            attachment_hashes: Vec::new(),
            rev: fm.rev,
            content_hash: sha256_hex(body.as_bytes()),
            created_at: fm.created_at,
            updated_at: fm.updated_at,
            deleted_at: fm.deleted_at,
        })
    } else {
        let meta = extract_markdown_meta(body);
        Ok(Note {
            id: fm.id,
            folder_id: fm.folder_id,
            title: meta.title,
            content: body.to_string(),
            excerpt: meta.excerpt,
            paper_style: fm.paper_style,
            is_pinned: fm.is_pinned,
            is_starred: fm.is_starred,
            is_locked: false,
            encrypted_payload: None,
            sort_order: fm.sort_order,
            word_count: meta.word_count,
            char_count: meta.char_count,
            has_images: !meta.attachment_hashes.is_empty(),
            checklist_done: meta.checklist_done,
            checklist_total: meta.checklist_total,
            tags: meta.tags,
            wiki_links: meta.wiki_links,
            attachment_hashes: meta.attachment_hashes,
            rev: fm.rev,
            content_hash: sha256_hex(body.as_bytes()),
            created_at: fm.created_at,
            updated_at: fm.updated_at,
            deleted_at: fm.deleted_at,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_markdown_document_and_meta() {
        let raw = "# 锤子便签重构想法\n\n- [x] 提取色板\n- [ ] 实现同步\n\n参考 [[架构设计]] #Flutter/动效 #Rust\n![配图](attachment://0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef)\n";
        let note = Note::new(Some("folder-1".into()), raw, 100.0);
        assert_eq!(note.title, "锤子便签重构想法");
        assert_eq!(note.checklist_done, 1);
        assert_eq!(note.checklist_total, 2);
        assert_eq!(note.tags, vec!["Flutter/动效", "Rust"]);
        assert_eq!(note.wiki_links, vec!["架构设计"]);
        assert_eq!(note.attachment_hashes.len(), 1);
        assert!(note.has_images);

        let serialized = to_markdown_document(&note).unwrap();
        let restored = from_markdown_document(&serialized).unwrap();
        assert_eq!(restored.id, note.id);
        assert_eq!(restored.content, note.content);
        assert_eq!(restored.tags, note.tags);
        assert_eq!(restored.wiki_links, note.wiki_links);
    }

    #[test]
    fn strips_gfm_html_and_alert_markers_from_title_and_excerpt() {
        let raw = "<h1 align=\"center\">居中主标题</h1>\n\n<p align=\"center\">一段 <mark>重点</mark> 正文</p>\n> [!TIP]\n> 提示内容\n<details>\n<summary>展开详情</summary>\n正文\n</details>";
        let meta = extract_markdown_meta(raw);
        assert_eq!(meta.title, "居中主标题");
        assert!(meta.excerpt.contains("一段 重点 正文"));
        assert!(!meta.excerpt.contains("<p"));
        assert!(!meta.excerpt.contains("<mark>"));
        assert!(!meta.excerpt.contains("[!TIP]"));
        assert!(meta.excerpt.contains("提示内容"));
    }
}
