use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum PaperStyle {
    #[default]
    Classic,
    Light,
    Warm,
    Vintage,
    Dark,
    Obsidian,
}

impl PaperStyle {
    pub fn as_str(&self) -> &'static str {
        match self {
            PaperStyle::Classic => "classic",
            PaperStyle::Light => "light",
            PaperStyle::Warm => "warm",
            PaperStyle::Vintage => "vintage",
            PaperStyle::Dark => "dark",
            PaperStyle::Obsidian => "obsidian",
        }
    }

    pub fn parse(s: &str) -> Self {
        match s.trim().to_lowercase().as_str() {
            "light" => PaperStyle::Light,
            "warm" => PaperStyle::Warm,
            "vintage" => PaperStyle::Vintage,
            "dark" => PaperStyle::Dark,
            "obsidian" => PaperStyle::Obsidian,
            _ => PaperStyle::Classic,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum FolderKind {
    All,
    Starred,
    Vault,
    Trash,
    #[default]
    User,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct Folder {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub kind: FolderKind,
    pub sort_order: i64,
    pub note_count: i64,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

impl Folder {
    pub fn new_user(name: impl Into<String>, sort_order: i64) -> Self {
        let now = Utc::now();
        Self {
            id: Uuid::now_v7().to_string(),
            name: name.into(),
            icon: "folder".to_string(),
            kind: FolderKind::User,
            sort_order,
            note_count: 0,
            created_at: now,
            updated_at: now,
            deleted_at: None,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Note {
    pub id: String,
    pub folder_id: Option<String>,
    pub title: String,
    pub content: String,
    pub excerpt: String,
    pub paper_style: PaperStyle,
    pub is_pinned: bool,
    pub is_starred: bool,
    pub is_locked: bool,
    /// Present when `is_locked == true` and persisted in encrypted form.
    pub encrypted_payload: Option<String>,
    pub sort_order: f64,
    pub word_count: i64,
    pub char_count: i64,
    pub has_images: bool,
    pub checklist_done: i64,
    pub checklist_total: i64,
    pub tags: Vec<String>,
    pub wiki_links: Vec<String>,
    pub attachment_hashes: Vec<String>,
    pub rev: i64,
    pub content_hash: String,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

impl Note {
    pub fn new(folder_id: Option<String>, content: impl Into<String>, sort_order: f64) -> Self {
        let now = Utc::now();
        let content_str = content.into();
        let meta = crate::markdown::extract_markdown_meta(&content_str);
        let content_hash = sha256_hex(content_str.as_bytes());
        Self {
            id: Uuid::now_v7().to_string(),
            folder_id,
            title: meta.title,
            content: content_str,
            excerpt: meta.excerpt,
            paper_style: PaperStyle::Classic,
            is_pinned: false,
            is_starred: false,
            is_locked: false,
            encrypted_payload: None,
            sort_order,
            word_count: meta.word_count,
            char_count: meta.char_count,
            has_images: !meta.attachment_hashes.is_empty(),
            checklist_done: meta.checklist_done,
            checklist_total: meta.checklist_total,
            tags: meta.tags,
            wiki_links: meta.wiki_links,
            attachment_hashes: meta.attachment_hashes,
            rev: 1,
            content_hash,
            created_at: now,
            updated_at: now,
            deleted_at: None,
        }
    }

    pub fn refresh_derived_fields(&mut self) {
        if self.is_locked {
            self.title = "私密便签".into();
            self.excerpt = "正文已加密".into();
            self.tags.clear();
            self.wiki_links.clear();
            self.attachment_hashes.clear();
            self.has_images = false;
            self.word_count = 0;
            self.char_count = 0;
            self.checklist_done = 0;
            self.checklist_total = 0;
            if let Some(payload) = &self.encrypted_payload {
                self.content_hash = sha256_hex(payload.as_bytes());
            }
            return;
        }
        let meta = crate::markdown::extract_markdown_meta(&self.content);
        self.title = meta.title;
        self.excerpt = meta.excerpt;
        self.word_count = meta.word_count;
        self.char_count = meta.char_count;
        self.has_images = !meta.attachment_hashes.is_empty();
        self.checklist_done = meta.checklist_done;
        self.checklist_total = meta.checklist_total;
        self.tags = meta.tags;
        self.wiki_links = meta.wiki_links;
        self.attachment_hashes = meta.attachment_hashes;
        self.content_hash = sha256_hex(self.content.as_bytes());
    }
}

/// Lightweight card projection for 120Hz note list rendering.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct NoteSummary {
    pub id: String,
    pub folder_id: Option<String>,
    pub title: String,
    pub excerpt: String,
    pub paper_style: PaperStyle,
    pub is_pinned: bool,
    pub is_starred: bool,
    pub is_locked: bool,
    pub sort_order: f64,
    pub word_count: i64,
    pub has_images: bool,
    pub first_image_hash: Option<String>,
    pub checklist_done: i64,
    pub checklist_total: i64,
    pub tags: Vec<String>,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct NoteVersion {
    pub id: String,
    pub note_id: String,
    pub content: String,
    pub content_hash: String,
    pub word_count: i64,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct AttachmentMeta {
    pub sha256: String,
    pub mime_type: String,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub size_bytes: i64,
    pub created_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum NoteSortBy {
    #[default]
    Manual,
    UpdatedDesc,
    UpdatedAsc,
    CreatedDesc,
    CreatedAsc,
    TitleAsc,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(default)]
pub struct NoteFilter {
    pub folder_id: Option<String>,
    pub starred_only: bool,
    pub locked_only: bool,
    pub trash_only: bool,
    pub has_images_only: bool,
    pub has_todos_only: bool,
    pub updated_today_only: bool,
    pub date_ymd: Option<String>,
    pub tag: Option<String>,
    pub sort_by: NoteSortBy,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct TodoItem {
    pub note_id: String,
    pub note_title: String,
    pub line_index: usize,
    pub text: String,
    pub checked: bool,
    pub indent: usize,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SearchHit {
    pub note: NoteSummary,
    pub snippet: String,
    pub score: f64,
    pub match_kind: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SyncStatus {
    pub is_syncing: bool,
    pub last_synced_at: Option<DateTime<Utc>>,
    pub pending_changes: i64,
    pub last_error: Option<String>,
    pub remote_note_count: i64,
    pub conflict_count: i64,
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    hex::encode(hasher.finalize())
}
