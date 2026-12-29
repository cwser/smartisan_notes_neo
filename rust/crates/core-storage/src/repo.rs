use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use anyhow::{Context, Result, anyhow};
use chrono::{DateTime, Duration, Utc};
use core_crypto::{decrypt_with_passphrase, encrypt_with_passphrase};
use core_domain::{
    AttachmentMeta, Folder, FolderKind, Note, NoteFilter, NoteSortBy, NoteSummary, NoteVersion,
    PaperStyle, SearchHit, sha256_hex,
};
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::schema::run_migrations;
use crate::search::{build_pinyin_and_tokens, tokenize_query};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TagCount {
    pub tag: String,
    pub count: i64,
}

#[derive(Debug, Clone)]
pub struct EmbeddingChunk {
    pub chunk_id: String,
    pub note_id: String,
    pub chunk_index: i64,
    pub chunk_text: String,
    pub content_hash: String,
    pub model_id: String,
    pub dims: usize,
    pub vector: Vec<f32>,
}

#[derive(Debug, Clone)]
pub struct SyncBaseSnapshot {
    pub note_id: String,
    pub base_rev: i64,
    pub base_hash: String,
    pub base_content: String,
    pub synced_at: DateTime<Utc>,
}

#[derive(Clone)]
pub struct NoteStore {
    conn: Arc<Mutex<Connection>>,
    data_dir: PathBuf,
    attachments_dir: PathBuf,
}

impl NoteStore {
    pub fn open(data_dir: impl AsRef<Path>) -> Result<Self> {
        let data_dir = data_dir.as_ref().to_path_buf();
        let attachments_dir = data_dir.join("attachments");
        fs::create_dir_all(&attachments_dir).context("Failed to create attachments directory")?;

        let db_path = data_dir.join("smartisan_notes.db");
        let conn = Connection::open(&db_path).context("Failed to open SQLite database")?;
        run_migrations(&conn)?;

        let store = Self {
            conn: Arc::new(Mutex::new(conn)),
            data_dir,
            attachments_dir,
        };
        store.seed_initial_data_if_empty()?;
        Ok(store)
    }

    pub fn data_dir(&self) -> &Path {
        &self.data_dir
    }

    pub fn attachments_dir(&self) -> &Path {
        &self.attachments_dir
    }

    fn lock_conn(&self) -> std::sync::MutexGuard<'_, Connection> {
        self.conn.lock().expect("SQLite mutex poisoned")
    }

    fn seed_initial_data_if_empty(&self) -> Result<()> {
        let initialized: Option<String> = self.get_setting("initialized_v1")?;
        if initialized.is_some() {
            return Ok(());
        }

        let work = self.create_folder("灵感与随笔")?;
        let life = self.create_folder("生活清单")?;

        let mut welcome = self.create_note(
            Some(work.id.clone()),
            "欢迎使用锤子便签\n\n不要因为走得太远，就忘了当初为什么出发。\n\n纯本地存储，零广告，无登录干扰。\n下拉列表即可通过坚果云 WebDAV 多端增量同步，写作时点击右上角即可自由接入自己的 AI 模型。",
        )?;
        welcome.is_pinned = true;
        welcome.is_starred = true;
        self.update_note(&welcome, true)?;

        let mut tips = self.create_note(
            Some(work.id),
            "排版与快捷手势说明\n\n- [x] 长按便签卡片可上下拖拽排序\n- [x] 向右滑动卡片快速删除或恢复\n- [x] 点击顶部标题栏切换或新建文件夹\n- [ ] 在设置中配置坚果云 WebDAV 开启同步\n- [ ] 在设置中填入自己的 AI 接口开启写作助手",
        )?;
        tips.paper_style = PaperStyle::Warm;
        self.update_note(&tips, true)?;

        let mut life_note = self.create_note(
            Some(life.id),
            "周末购物与阅读清单\n\n- [x] 挂耳咖啡豆一包\n- [ ] 《设计心理学》第三章\n- [ ] 给阳台的绿植换盆",
        )?;
        life_note.paper_style = PaperStyle::Vintage;
        self.update_note(&life_note, true)?;

        self.set_setting("initialized_v1", "true")?;
        Ok(())
    }

    // ==================== SETTINGS ====================

    pub fn get_setting(&self, key: &str) -> Result<Option<String>> {
        let conn = self.lock_conn();
        let val = conn
            .query_row(
                "SELECT value FROM settings WHERE key = ?1",
                [key],
                |row| row.get(0),
            )
            .optional()?;
        Ok(val)
    }

    pub fn set_setting(&self, key: &str, value: &str) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute(
            "INSERT OR REPLACE INTO settings (key, value) VALUES (?1, ?2)",
            params![key, value],
        )?;
        Ok(())
    }

    pub fn get_sync_meta(&self, key: &str) -> Result<Option<String>> {
        let conn = self.lock_conn();
        let val = conn
            .query_row(
                "SELECT value FROM sync_meta WHERE key = ?1",
                [key],
                |row| row.get(0),
            )
            .optional()?;
        Ok(val)
    }

    pub fn set_sync_meta(&self, key: &str, value: &str) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute(
            "INSERT OR REPLACE INTO sync_meta (key, value) VALUES (?1, ?2)",
            params![key, value],
        )?;
        Ok(())
    }

    // ==================== FOLDERS ====================

    pub fn list_folders(&self) -> Result<Vec<Folder>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT f.id, f.name, f.icon, f.kind, f.sort_order, f.created_at, f.updated_at, f.deleted_at,
                   (SELECT COUNT(*) FROM notes n WHERE n.folder_id = f.id AND n.deleted_at IS NULL) AS cnt
            FROM folders f
            WHERE f.deleted_at IS NULL
            ORDER BY f.sort_order ASC, f.created_at ASC
            "#,
        )?;
        let rows = stmt.query_map([], |row| {
            let kind_str: String = row.get(3)?;
            let kind = match kind_str.as_str() {
                "all" => FolderKind::All,
                "starred" => FolderKind::Starred,
                "vault" => FolderKind::Vault,
                "trash" => FolderKind::Trash,
                _ => FolderKind::User,
            };
            Ok(Folder {
                id: row.get(0)?,
                name: row.get(1)?,
                icon: row.get(2)?,
                kind,
                sort_order: row.get(4)?,
                created_at: parse_dt(&row.get::<_, String>(5)?),
                updated_at: parse_dt(&row.get::<_, String>(6)?),
                deleted_at: row.get::<_, Option<String>>(7)?.map(|s| parse_dt(&s)),
                note_count: row.get(8)?,
            })
        })?;
        let mut folders = Vec::new();
        for r in rows {
            folders.push(r?);
        }
        Ok(folders)
    }

    pub fn create_folder(&self, name: impl Into<String>) -> Result<Folder> {
        let conn = self.lock_conn();
        let max_order: i64 = conn
            .query_row(
                "SELECT COALESCE(MAX(sort_order), 0) FROM folders WHERE deleted_at IS NULL",
                [],
                |row| row.get(0),
            )
            .unwrap_or(0);
        let folder = Folder::new_user(name, max_order + 10);
        conn.execute(
            r#"
            INSERT INTO folders (id, name, icon, kind, sort_order, created_at, updated_at, deleted_at)
            VALUES (?1, ?2, ?3, 'user', ?4, ?5, ?6, NULL)
            "#,
            params![
                folder.id,
                folder.name,
                folder.icon,
                folder.sort_order,
                folder.created_at.to_rfc3339(),
                folder.updated_at.to_rfc3339(),
            ],
        )?;
        Ok(folder)
    }

    pub fn rename_folder(&self, folder_id: &str, new_name: &str) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute(
            "UPDATE folders SET name = ?1, updated_at = ?2 WHERE id = ?3",
            params![new_name.trim(), Utc::now().to_rfc3339(), folder_id],
        )?;
        Ok(())
    }

    pub fn delete_folder(&self, folder_id: &str) -> Result<()> {
        let conn = self.lock_conn();
        let now = Utc::now().to_rfc3339();
        conn.execute(
            "UPDATE notes SET folder_id = NULL, updated_at = ?1 WHERE folder_id = ?2",
            params![now, folder_id],
        )?;
        conn.execute(
            "UPDATE folders SET deleted_at = ?1, updated_at = ?1 WHERE id = ?2",
            params![now, folder_id],
        )?;
        Ok(())
    }

    pub fn upsert_folder_raw(&self, folder: &Folder) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute(
            r#"
            INSERT OR REPLACE INTO folders (id, name, icon, kind, sort_order, created_at, updated_at, deleted_at)
            VALUES (?1, ?2, ?3, 'user', ?4, ?5, ?6, ?7)
            "#,
            params![
                folder.id,
                folder.name,
                folder.icon,
                folder.sort_order,
                folder.created_at.to_rfc3339(),
                folder.updated_at.to_rfc3339(),
                folder.deleted_at.map(|d| d.to_rfc3339()),
            ],
        )?;
        Ok(())
    }

    // ==================== NOTES CRUD ====================

    pub fn create_note(&self, folder_id: Option<String>, content: impl Into<String>) -> Result<Note> {
        let conn = self.lock_conn();
        let max_order: f64 = conn
            .query_row(
                "SELECT COALESCE(MAX(sort_order), 0.0) FROM notes WHERE deleted_at IS NULL",
                [],
                |row| row.get(0),
            )
            .unwrap_or(0.0);
        let note = Note::new(folder_id, content, max_order + 1000.0);
        Self::save_note_tx(&conn, &note, true, true)?;
        Ok(note)
    }

    pub fn get_note(&self, note_id: &str) -> Result<Option<Note>> {
        let conn = self.lock_conn();
        let note = conn
            .query_row(
                r#"
                SELECT id, folder_id, title, content, excerpt, paper_style, is_pinned, is_starred,
                       is_locked, encrypted_payload, sort_order, word_count, char_count, has_images,
                       checklist_done, checklist_total, tags_json, wiki_links_json, attachments_json,
                       rev, content_hash, created_at, updated_at, deleted_at
                FROM notes WHERE id = ?1
                "#,
                [note_id],
                row_to_note,
            )
            .optional()?;
        Ok(note)
    }

    pub fn list_all_notes_for_sync(&self) -> Result<Vec<Note>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT id, folder_id, title, content, excerpt, paper_style, is_pinned, is_starred,
                   is_locked, encrypted_payload, sort_order, word_count, char_count, has_images,
                   checklist_done, checklist_total, tags_json, wiki_links_json, attachments_json,
                   rev, content_hash, created_at, updated_at, deleted_at
            FROM notes
            ORDER BY updated_at DESC
            "#,
        )?;
        let rows = stmt.query_map([], row_to_note)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn update_note(&self, note: &Note, mark_dirty: bool) -> Result<Note> {
        self.update_note_with_options(note, mark_dirty, true, true)
    }

    pub fn update_note_with_options(
        &self,
        note: &Note,
        mark_dirty: bool,
        touch_updated_at: bool,
        record_version: bool,
    ) -> Result<Note> {
        let mut updated = note.clone();
        updated.refresh_derived_fields();
        if touch_updated_at {
            updated.updated_at = Utc::now();
        }
        updated.rev += 1;

        let conn = self.lock_conn();
        Self::save_note_tx(&conn, &updated, mark_dirty, record_version)?;
        Ok(updated)
    }

    /// Saves a note directly from sync without incrementing rev or re-marking dirty.
    pub fn apply_synced_note(&self, note: &Note) -> Result<()> {
        let conn = self.lock_conn();
        Self::save_note_tx(&conn, note, false, true)?;
        conn.execute("DELETE FROM sync_dirty WHERE note_id = ?1", [&note.id])?;
        Ok(())
    }

    fn save_note_tx(
        conn: &Connection,
        note: &Note,
        mark_dirty: bool,
        record_version: bool,
    ) -> Result<()> {
        let tags_json = serde_json::to_string(&note.tags)?;
        let links_json = serde_json::to_string(&note.wiki_links)?;
        let att_json = serde_json::to_string(&note.attachment_hashes)?;
        let first_img = note.attachment_hashes.first().cloned();

        conn.execute(
            r#"
            INSERT INTO notes (
                id, folder_id, title, content, excerpt, paper_style, is_pinned, is_starred,
                is_locked, encrypted_payload, sort_order, word_count, char_count, has_images,
                first_image_hash, checklist_done, checklist_total, tags_json, wiki_links_json,
                attachments_json, rev, content_hash, created_at, updated_at, deleted_at
            ) VALUES (
                ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8,
                ?9, ?10, ?11, ?12, ?13, ?14,
                ?15, ?16, ?17, ?18, ?19,
                ?20, ?21, ?22, ?23, ?24, ?25
            )
            ON CONFLICT(id) DO UPDATE SET
                folder_id = excluded.folder_id,
                title = excluded.title,
                content = excluded.content,
                excerpt = excluded.excerpt,
                paper_style = excluded.paper_style,
                is_pinned = excluded.is_pinned,
                is_starred = excluded.is_starred,
                is_locked = excluded.is_locked,
                encrypted_payload = excluded.encrypted_payload,
                sort_order = excluded.sort_order,
                word_count = excluded.word_count,
                char_count = excluded.char_count,
                has_images = excluded.has_images,
                first_image_hash = excluded.first_image_hash,
                checklist_done = excluded.checklist_done,
                checklist_total = excluded.checklist_total,
                tags_json = excluded.tags_json,
                wiki_links_json = excluded.wiki_links_json,
                attachments_json = excluded.attachments_json,
                rev = excluded.rev,
                content_hash = excluded.content_hash,
                updated_at = excluded.updated_at,
                deleted_at = excluded.deleted_at
            "#,
            params![
                note.id,
                note.folder_id,
                note.title,
                note.content,
                note.excerpt,
                note.paper_style.as_str(),
                note.is_pinned as i64,
                note.is_starred as i64,
                note.is_locked as i64,
                note.encrypted_payload,
                note.sort_order,
                note.word_count,
                note.char_count,
                note.has_images as i64,
                first_img,
                note.checklist_done,
                note.checklist_total,
                tags_json,
                links_json,
                att_json,
                note.rev,
                note.content_hash,
                note.created_at.to_rfc3339(),
                note.updated_at.to_rfc3339(),
                note.deleted_at.map(|d| d.to_rfc3339()),
            ],
        )?;

        // Rebuild tags & wiki backlinks
        conn.execute("DELETE FROM note_tags WHERE note_id = ?1", [&note.id])?;
        if !note.is_locked && note.deleted_at.is_none() {
            for tag in &note.tags {
                conn.execute(
                    "INSERT OR IGNORE INTO note_tags (note_id, tag) VALUES (?1, ?2)",
                    params![note.id, tag],
                )?;
            }
        }

        conn.execute(
            "DELETE FROM note_links WHERE source_note_id = ?1",
            [&note.id],
        )?;
        if !note.is_locked && note.deleted_at.is_none() {
            for link in &note.wiki_links {
                conn.execute(
                    "INSERT OR IGNORE INTO note_links (source_note_id, target_title) VALUES (?1, ?2)",
                    params![note.id, link],
                )?;
            }
        }

        // Update FTS5 index (never index locked or trashed notes for privacy)
        conn.execute("DELETE FROM notes_fts WHERE note_id = ?1", [&note.id])?;
        if !note.is_locked && note.deleted_at.is_none() {
            let tokens = build_pinyin_and_tokens(&note.title, &note.content, &note.tags);
            conn.execute(
                "INSERT INTO notes_fts (note_id, title_tokens, body_tokens, pinyin_tokens, tags_tokens) VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    note.id,
                    tokens.title_tokens,
                    tokens.body_tokens,
                    tokens.pinyin_tokens,
                    tokens.tags_tokens,
                ],
            )?;
        } else {
            // Also purge embeddings if locked/deleted
            conn.execute("DELETE FROM embeddings WHERE note_id = ?1", [&note.id])?;
        }

        // Record Time-Machine version snapshot (deduplicated + throttled to avoid spam)
        if record_version && !note.is_locked && note.deleted_at.is_none() && !note.content.trim().is_empty() {
            let latest: Option<(String, String)> = conn
                .query_row(
                    "SELECT content_hash, created_at FROM note_versions WHERE note_id = ?1 ORDER BY created_at DESC LIMIT 1",
                    [&note.id],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .optional()?;

            let should_snapshot = match latest {
                None => true,
                Some((last_hash, last_ts)) => {
                    if last_hash == note.content_hash {
                        false
                    } else {
                        let dt = parse_dt(&last_ts);
                        Utc::now() - dt >= Duration::seconds(45)
                    }
                }
            };

            if should_snapshot {
                conn.execute(
                    "INSERT INTO note_versions (id, note_id, content, content_hash, word_count, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        Uuid::now_v7().to_string(),
                        note.id,
                        note.content,
                        note.content_hash,
                        note.word_count,
                        Utc::now().to_rfc3339(),
                    ],
                )?;
                // Keep latest 50 snapshots per note
                conn.execute(
                    r#"
                    DELETE FROM note_versions WHERE id IN (
                        SELECT id FROM note_versions WHERE note_id = ?1
                        ORDER BY created_at DESC LIMIT -1 OFFSET 50
                    )
                    "#,
                    [&note.id],
                )?;
            }
        }

        if mark_dirty {
            conn.execute(
                "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
                params![note.id, Utc::now().to_rfc3339()],
            )?;
        }

        Ok(())
    }

    pub fn list_notes(&self, filter: &NoteFilter) -> Result<Vec<NoteSummary>> {
        let conn = self.lock_conn();
        let mut conditions = Vec::new();
        let mut sql_params: Vec<String> = Vec::new();

        if filter.trash_only {
            conditions.push("n.deleted_at IS NOT NULL".to_string());
        } else {
            conditions.push("n.deleted_at IS NULL".to_string());
        }
        if let Some(ref fid) = filter.folder_id {
            sql_params.push(fid.clone());
            conditions.push(format!("n.folder_id = ?{}", sql_params.len()));
        }
        if filter.starred_only {
            conditions.push("n.is_starred = 1".to_string());
        }
        if filter.locked_only {
            conditions.push("n.is_locked = 1".to_string());
        }
        if let Some(ref tag) = filter.tag {
            sql_params.push(tag.clone());
            conditions.push(format!(
                "EXISTS (SELECT 1 FROM note_tags t WHERE t.note_id = n.id AND t.tag = ?{})",
                sql_params.len()
            ));
        }

        let order_clause = match filter.sort_by {
            NoteSortBy::Manual => "n.is_pinned DESC, n.sort_order DESC, n.updated_at DESC",
            NoteSortBy::UpdatedDesc => "n.is_pinned DESC, n.updated_at DESC",
            NoteSortBy::UpdatedAsc => "n.is_pinned DESC, n.updated_at ASC",
            NoteSortBy::CreatedDesc => "n.is_pinned DESC, n.created_at DESC",
            NoteSortBy::CreatedAsc => "n.is_pinned DESC, n.created_at ASC",
            NoteSortBy::TitleAsc => "n.is_pinned DESC, n.title COLLATE NOCASE ASC",
        };

        let sql = format!(
            r#"
            SELECT n.id, n.folder_id, n.title, n.excerpt, n.paper_style, n.is_pinned, n.is_starred,
                   n.is_locked, n.sort_order, n.word_count, n.has_images, n.first_image_hash,
                   n.checklist_done, n.checklist_total, n.tags_json, n.created_at, n.updated_at, n.deleted_at
            FROM notes n
            WHERE {}
            ORDER BY {}
            "#,
            conditions.join(" AND "),
            order_clause
        );

        let mut stmt = conn.prepare(&sql)?;
        let rows = stmt.query_map(rusqlite::params_from_iter(sql_params.iter()), row_to_summary)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn reorder_notes(&self, ordered_ids: &[String]) -> Result<()> {
        let mut conn = self.lock_conn();
        let tx = conn.transaction()?;
        let base = ordered_ids.len() as f64 * 1000.0;
        let now = Utc::now().to_rfc3339();
        for (idx, id) in ordered_ids.iter().enumerate() {
            let score = base - (idx as f64 * 1000.0);
            tx.execute(
                "UPDATE notes SET sort_order = ?1, rev = rev + 1, updated_at = ?2 WHERE id = ?3",
                params![score, now, id],
            )?;
            tx.execute(
                "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
                params![id, now],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn soft_delete_note(&self, note_id: &str) -> Result<()> {
        let Some(mut note) = self.get_note(note_id)? else {
            return Ok(());
        };
        note.deleted_at = Some(Utc::now());
        self.update_note(&note, true)?;
        Ok(())
    }

    pub fn restore_note(&self, note_id: &str) -> Result<()> {
        let Some(mut note) = self.get_note(note_id)? else {
            return Ok(());
        };
        note.deleted_at = None;
        self.update_note(&note, true)?;
        Ok(())
    }

    pub fn purge_note(&self, note_id: &str) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute("DELETE FROM notes_fts WHERE note_id = ?1", [note_id])?;
        conn.execute("DELETE FROM notes WHERE id = ?1", [note_id])?;
        conn.execute("DELETE FROM sync_dirty WHERE note_id = ?1", [note_id])?;
        Ok(())
    }

    // ==================== ENCRYPTION (E2EE) ====================

    pub fn lock_note(&self, note_id: &str, passphrase: &str) -> Result<Note> {
        let mut note = self
            .get_note(note_id)?
            .ok_or_else(|| anyhow!("Note not found: {note_id}"))?;
        if note.is_locked {
            return Ok(note);
        }
        let envelope = encrypt_with_passphrase(passphrase, note.id.as_bytes(), &note.content)
            .map_err(|e| anyhow!(e.to_string()))?;
        note.is_locked = true;
        note.encrypted_payload = Some(envelope);
        note.content = String::new();
        note.excerpt = "已端到端加密".to_string();
        note.tags.clear();
        note.wiki_links.clear();
        self.update_note(&note, true)
    }

    pub fn decrypt_locked_note_content(&self, note_id: &str, passphrase: &str) -> Result<String> {
        let note = self
            .get_note(note_id)?
            .ok_or_else(|| anyhow!("Note not found: {note_id}"))?;
        if !note.is_locked {
            return Ok(note.content);
        }
        let payload = note
            .encrypted_payload
            .as_deref()
            .ok_or_else(|| anyhow!("Missing encrypted payload"))?;
        decrypt_with_passphrase(passphrase, note.id.as_bytes(), payload)
            .map_err(|e| anyhow!(e.to_string()))
    }

    pub fn unlock_note_permanently(&self, note_id: &str, passphrase: &str) -> Result<Note> {
        let plain = self.decrypt_locked_note_content(note_id, passphrase)?;
        let mut note = self
            .get_note(note_id)?
            .ok_or_else(|| anyhow!("Note not found: {note_id}"))?;
        note.is_locked = false;
        note.encrypted_payload = None;
        note.content = plain;
        self.update_note(&note, true)
    }

    pub fn update_locked_note_content(
        &self,
        note_id: &str,
        passphrase: &str,
        new_plaintext: &str,
    ) -> Result<Note> {
        let mut note = self
            .get_note(note_id)?
            .ok_or_else(|| anyhow!("Note not found: {note_id}"))?;
        let meta = core_domain::extract_markdown_meta(new_plaintext);
        let envelope = encrypt_with_passphrase(passphrase, note.id.as_bytes(), new_plaintext)
            .map_err(|e| anyhow!(e.to_string()))?;
        note.title = meta.title;
        note.is_locked = true;
        note.encrypted_payload = Some(envelope);
        note.content = String::new();
        note.excerpt = "已端到端加密".to_string();
        self.update_note(&note, true)
    }

    // ==================== SEARCH, TAGS, BACKLINKS, VERSIONS ====================

    pub fn search_notes(&self, query: &str, limit: usize) -> Result<Vec<SearchHit>> {
        let Some(fts_query) = tokenize_query(query) else {
            return Ok(Vec::new());
        };
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT n.id, n.folder_id, n.title, n.excerpt, n.paper_style, n.is_pinned, n.is_starred,
                   n.is_locked, n.sort_order, n.word_count, n.has_images, n.first_image_hash,
                   n.checklist_done, n.checklist_total, n.tags_json, n.created_at, n.updated_at, n.deleted_at,
                   bm25(notes_fts, 1.0, 5.0, 2.0, 3.0, 3.0) AS rank_score,
                   snippet(notes_fts, 2, '【', '】', '…', 18) AS snip
            FROM notes_fts
            JOIN notes n ON n.id = notes_fts.note_id
            WHERE notes_fts MATCH ?1 AND n.deleted_at IS NULL AND n.is_locked = 0
            ORDER BY rank_score ASC
            LIMIT ?2
            "#,
        )?;
        let rows = stmt.query_map(params![fts_query, limit as i64], |row| {
            let note = row_to_summary(row)?;
            let rank: f64 = row.get(18)?;
            let snip: String = row.get(19)?;
            Ok(SearchHit {
                note,
                snippet: snip.replace(' ', ""),
                score: -rank,
                match_kind: "fts_pinyin".to_string(),
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn list_tags(&self) -> Result<Vec<TagCount>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT t.tag, COUNT(*) AS cnt
            FROM note_tags t
            JOIN notes n ON n.id = t.note_id
            WHERE n.deleted_at IS NULL AND n.is_locked = 0
            GROUP BY t.tag
            ORDER BY cnt DESC, t.tag ASC
            "#,
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(TagCount {
                tag: row.get(0)?,
                count: row.get(1)?,
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn get_backlinks(&self, note_title: &str) -> Result<Vec<NoteSummary>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT n.id, n.folder_id, n.title, n.excerpt, n.paper_style, n.is_pinned, n.is_starred,
                   n.is_locked, n.sort_order, n.word_count, n.has_images, n.first_image_hash,
                   n.checklist_done, n.checklist_total, n.tags_json, n.created_at, n.updated_at, n.deleted_at
            FROM note_links l
            JOIN notes n ON n.id = l.source_note_id
            WHERE LOWER(l.target_title) = LOWER(?1) AND n.deleted_at IS NULL
            ORDER BY n.updated_at DESC
            "#,
        )?;
        let rows = stmt.query_map([note_title], row_to_summary)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn list_versions(&self, note_id: &str) -> Result<Vec<NoteVersion>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            "SELECT id, note_id, content, content_hash, word_count, created_at FROM note_versions WHERE note_id = ?1 ORDER BY created_at DESC",
        )?;
        let rows = stmt.query_map([note_id], |row| {
            Ok(NoteVersion {
                id: row.get(0)?,
                note_id: row.get(1)?,
                content: row.get(2)?,
                content_hash: row.get(3)?,
                word_count: row.get(4)?,
                created_at: parse_dt(&row.get::<_, String>(5)?),
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn restore_version(&self, note_id: &str, version_id: &str) -> Result<Note> {
        let version_content: String = {
            let conn = self.lock_conn();
            conn.query_row(
                "SELECT content FROM note_versions WHERE id = ?1 AND note_id = ?2",
                params![version_id, note_id],
                |row| row.get(0),
            )
            .context("Version not found")?
        };
        let mut note = self
            .get_note(note_id)?
            .ok_or_else(|| anyhow!("Note not found"))?;
        note.content = version_content;
        self.update_note(&note, true)
    }

    // ==================== ATTACHMENTS (CONTENT-ADDRESSED) ====================

    pub fn save_attachment(
        &self,
        bytes: &[u8],
        mime_type: &str,
        width: Option<u32>,
        height: Option<u32>,
    ) -> Result<AttachmentMeta> {
        let hash = sha256_hex(bytes);
        let path = self.attachment_path(&hash);
        if !path.exists() {
            fs::write(&path, bytes).context("Failed to persist attachment blob")?;
        }
        let now = Utc::now();
        let conn = self.lock_conn();
        conn.execute(
            "INSERT OR IGNORE INTO attachments (sha256, mime_type, width, height, size_bytes, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![
                hash,
                mime_type,
                width.map(|v| v as i64),
                height.map(|v| v as i64),
                bytes.len() as i64,
                now.to_rfc3339(),
            ],
        )?;
        Ok(AttachmentMeta {
            sha256: hash,
            mime_type: mime_type.to_string(),
            width,
            height,
            size_bytes: bytes.len() as i64,
            created_at: now,
        })
    }

    pub fn attachment_path(&self, sha256: &str) -> PathBuf {
        self.attachments_dir.join(format!("{sha256}.bin"))
    }

    pub fn read_attachment(&self, sha256: &str) -> Result<Option<Vec<u8>>> {
        let path = self.attachment_path(sha256);
        if !path.exists() {
            return Ok(None);
        }
        Ok(Some(fs::read(path)?))
    }

    pub fn list_attachments(&self) -> Result<Vec<AttachmentMeta>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            "SELECT sha256, mime_type, width, height, size_bytes, created_at FROM attachments",
        )?;
        let rows = stmt.query_map([], |row| {
            Ok(AttachmentMeta {
                sha256: row.get(0)?,
                mime_type: row.get(1)?,
                width: row.get::<_, Option<i64>>(2)?.map(|v| v as u32),
                height: row.get::<_, Option<i64>>(3)?.map(|v| v as u32),
                size_bytes: row.get(4)?,
                created_at: parse_dt(&row.get::<_, String>(5)?),
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    // ==================== SYNC STATE HELPERS ====================

    pub fn list_dirty_note_ids(&self) -> Result<Vec<String>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare("SELECT note_id FROM sync_dirty ORDER BY dirty_at ASC")?;
        let rows = stmt.query_map([], |row| row.get(0))?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn clear_dirty(&self, note_id: &str) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute("DELETE FROM sync_dirty WHERE note_id = ?1", [note_id])?;
        Ok(())
    }

    pub fn get_sync_base(&self, note_id: &str) -> Result<Option<SyncBaseSnapshot>> {
        let conn = self.lock_conn();
        let row = conn
            .query_row(
                "SELECT note_id, base_rev, base_hash, base_content, synced_at FROM sync_base_snapshots WHERE note_id = ?1",
                [note_id],
                |row| {
                    Ok(SyncBaseSnapshot {
                        note_id: row.get(0)?,
                        base_rev: row.get(1)?,
                        base_hash: row.get(2)?,
                        base_content: row.get(3)?,
                        synced_at: parse_dt(&row.get::<_, String>(4)?),
                    })
                },
            )
            .optional()?;
        Ok(row)
    }

    pub fn save_sync_base(&self, note: &Note) -> Result<()> {
        let conn = self.lock_conn();
        conn.execute(
            "INSERT OR REPLACE INTO sync_base_snapshots (note_id, base_rev, base_hash, base_content, synced_at) VALUES (?1, ?2, ?3, ?4, ?5)",
            params![
                note.id,
                note.rev,
                note.content_hash,
                note.content,
                Utc::now().to_rfc3339(),
            ],
        )?;
        Ok(())
    }

    // ==================== EMBEDDINGS (LOCAL VECTOR STORE) ====================

    pub fn replace_note_embeddings(
        &self,
        note_id: &str,
        chunks: &[EmbeddingChunk],
    ) -> Result<()> {
        let mut conn = self.lock_conn();
        let tx = conn.transaction()?;
        tx.execute("DELETE FROM embeddings WHERE note_id = ?1", [note_id])?;
        let now = Utc::now().to_rfc3339();
        for ch in chunks {
            let mut blob = Vec::with_capacity(ch.vector.len() * 4);
            for f in &ch.vector {
                blob.extend_from_slice(&f.to_le_bytes());
            }
            tx.execute(
                r#"
                INSERT INTO embeddings (chunk_id, note_id, chunk_index, chunk_text, content_hash, model_id, dims, vector_blob, updated_at)
                VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
                "#,
                params![
                    ch.chunk_id,
                    ch.note_id,
                    ch.chunk_index,
                    ch.chunk_text,
                    ch.content_hash,
                    ch.model_id,
                    ch.dims as i64,
                    blob,
                    now,
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn load_all_embeddings(&self, model_id: &str) -> Result<Vec<EmbeddingChunk>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT e.chunk_id, e.note_id, e.chunk_index, e.chunk_text, e.content_hash, e.model_id, e.dims, e.vector_blob
            FROM embeddings e
            JOIN notes n ON n.id = e.note_id
            WHERE e.model_id = ?1 AND n.deleted_at IS NULL AND n.is_locked = 0
            "#,
        )?;
        let rows = stmt.query_map([model_id], |row| {
            let blob: Vec<u8> = row.get(7)?;
            let mut vector = Vec::with_capacity(blob.len() / 4);
            for chunk in blob.chunks_exact(4) {
                vector.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
            }
            Ok(EmbeddingChunk {
                chunk_id: row.get(0)?,
                note_id: row.get(1)?,
                chunk_index: row.get(2)?,
                chunk_text: row.get(3)?,
                content_hash: row.get(4)?,
                model_id: row.get(5)?,
                dims: row.get::<_, i64>(6)? as usize,
                vector,
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn count_stats(&self) -> Result<(i64, i64, i64, i64)> {
        let conn = self.lock_conn();
        let all: i64 = conn.query_row(
            "SELECT COUNT(*) FROM notes WHERE deleted_at IS NULL",
            [],
            |r| r.get(0),
        )?;
        let starred: i64 = conn.query_row(
            "SELECT COUNT(*) FROM notes WHERE deleted_at IS NULL AND is_starred = 1",
            [],
            |r| r.get(0),
        )?;
        let locked: i64 = conn.query_row(
            "SELECT COUNT(*) FROM notes WHERE deleted_at IS NULL AND is_locked = 1",
            [],
            |r| r.get(0),
        )?;
        let trash: i64 = conn.query_row(
            "SELECT COUNT(*) FROM notes WHERE deleted_at IS NOT NULL",
            [],
            |r| r.get(0),
        )?;
        Ok((all, starred, locked, trash))
    }
}

fn parse_dt(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s)
        .map(|d| d.with_timezone(&Utc))
        .unwrap_or_else(|_| Utc::now())
}

fn row_to_note(row: &rusqlite::Row<'_>) -> rusqlite::Result<Note> {
    let tags: Vec<String> =
        serde_json::from_str(&row.get::<_, String>(16)?).unwrap_or_default();
    let wiki_links: Vec<String> =
        serde_json::from_str(&row.get::<_, String>(17)?).unwrap_or_default();
    let attachment_hashes: Vec<String> =
        serde_json::from_str(&row.get::<_, String>(18)?).unwrap_or_default();
    Ok(Note {
        id: row.get(0)?,
        folder_id: row.get(1)?,
        title: row.get(2)?,
        content: row.get(3)?,
        excerpt: row.get(4)?,
        paper_style: PaperStyle::parse(&row.get::<_, String>(5)?),
        is_pinned: row.get::<_, i64>(6)? != 0,
        is_starred: row.get::<_, i64>(7)? != 0,
        is_locked: row.get::<_, i64>(8)? != 0,
        encrypted_payload: row.get(9)?,
        sort_order: row.get(10)?,
        word_count: row.get(11)?,
        char_count: row.get(12)?,
        has_images: row.get::<_, i64>(13)? != 0,
        checklist_done: row.get(14)?,
        checklist_total: row.get(15)?,
        tags,
        wiki_links,
        attachment_hashes,
        rev: row.get(19)?,
        content_hash: row.get(20)?,
        created_at: parse_dt(&row.get::<_, String>(21)?),
        updated_at: parse_dt(&row.get::<_, String>(22)?),
        deleted_at: row.get::<_, Option<String>>(23)?.map(|s| parse_dt(&s)),
    })
}

fn row_to_summary(row: &rusqlite::Row<'_>) -> rusqlite::Result<NoteSummary> {
    let tags: Vec<String> =
        serde_json::from_str(&row.get::<_, String>(14)?).unwrap_or_default();
    Ok(NoteSummary {
        id: row.get(0)?,
        folder_id: row.get(1)?,
        title: row.get(2)?,
        excerpt: row.get(3)?,
        paper_style: PaperStyle::parse(&row.get::<_, String>(4)?),
        is_pinned: row.get::<_, i64>(5)? != 0,
        is_starred: row.get::<_, i64>(6)? != 0,
        is_locked: row.get::<_, i64>(7)? != 0,
        sort_order: row.get(8)?,
        word_count: row.get(9)?,
        has_images: row.get::<_, i64>(10)? != 0,
        first_image_hash: row.get(11)?,
        checklist_done: row.get(12)?,
        checklist_total: row.get(13)?,
        tags,
        created_at: parse_dt(&row.get::<_, String>(15)?),
        updated_at: parse_dt(&row.get::<_, String>(16)?),
        deleted_at: row.get::<_, Option<String>>(17)?.map(|s| parse_dt(&s)),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn full_storage_lifecycle_search_pinyin_crypto_versions() {
        let dir = TempDir::new().unwrap();
        let store = NoteStore::open(dir.path()).unwrap();

        // Starter notes seeded
        let notes = store.list_notes(&NoteFilter::default()).unwrap();
        assert!(notes.len() >= 3);

        let hits_cn = store.search_notes("锤子", 10).unwrap();
        assert!(!hits_cn.is_empty());
        let hits_py = store.search_notes("czbq", 10).unwrap();
        assert!(!hits_py.is_empty());

        let target_id = notes[0].id.clone();
        let locked = store.lock_note(&target_id, "secret-123").unwrap();
        assert!(locked.is_locked);
        assert!(locked.content.is_empty());
        assert!(locked.encrypted_payload.is_some());

        let decrypted = store
            .decrypt_locked_note_content(&target_id, "secret-123")
            .unwrap();
        assert!(decrypted.contains("锤子便签"));

        let unlocked = store
            .unlock_note_permanently(&target_id, "secret-123")
            .unwrap();
        assert!(!unlocked.is_locked);
        assert!(unlocked.content.contains("锤子便签"));
    }
}
