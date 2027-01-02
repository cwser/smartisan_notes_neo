use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use anyhow::{Context, Result, anyhow};
use chrono::{DateTime, Datelike, Duration, Local, NaiveDate, TimeZone, Utc};
pub mod transfer;
mod vault;
use core_domain::{
    AttachmentMeta, Folder, FolderKind, Note, NoteFilter, NoteSortBy, NoteSummary, NoteVersion,
    PaperStyle, SearchHit, TodoItem, sha256_hex,
};
use rusqlite::{Connection, OptionalExtension, params};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

pub mod sync;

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
        store.migrate_locked_metadata()?;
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

    const STARTER_WORK: &'static str = "e2616e3f-2054-4811-a6f9-8be9cb8dc73c";
    const STARTER_LIFE: &'static str = "639634a0-d39e-422b-83a6-82d2354cfa67";
    const STARTER_DATE: DateTime<Utc> = DateTime::from_timestamp(1_735_732_800, 0).unwrap();

    fn starter_notes() -> &'static [Note; 3] {
        static NOTES: std::sync::OnceLock<[Note; 3]> = std::sync::OnceLock::new();
        NOTES.get_or_init(|| {
            let starter = |id: &str, folder: &str, order: i64, text: &str| {
                let mut note = Note::new(Some(folder.into()), text, order as f64 * 1000.0);
                note.id = id.into();
                note.created_at = Self::STARTER_DATE + Duration::seconds(order);
                note.updated_at = note.created_at;
                note
            };
            let mut welcome = starter(
                "21c0b1ef-b356-4470-bf28-08afc393c8e5",
                Self::STARTER_WORK,
                1,
                "欢迎使用锤子便签\n\n不要因为走得太远，就忘了当初为什么出发。\n\n便签默认只保存在这台设备上，无需登录，没有广告。\n\n下拉可刷新本机列表。如需多设备同步，可在设置中添加自己的 WebDAV 目录。AI 写作也由你自行配置。",
            );
            welcome.is_pinned = true;
            welcome.is_starred = true;
            let mut tips = starter(
                "1b5f72be-25ff-49f7-9681-64949da84de5",
                Self::STARTER_WORK,
                2,
                "排版与快捷手势说明\n\n- [x] 长按便签卡片可上下拖拽排序\n- [x] 向右滑动卡片快速删除或恢复\n- [x] 点击顶部标题栏切换或新建文件夹\n- [ ] 在设置中配置坚果云 WebDAV 开启同步\n- [ ] 在设置中填入自己的 AI 接口开启写作助手",
            );
            tips.paper_style = PaperStyle::Warm;
            let mut life = starter(
                "3a689b7d-2509-4b65-abfd-48c8b65e9caa",
                Self::STARTER_LIFE,
                3,
                "周末购物与阅读清单\n\n- [x] 挂耳咖啡豆一包\n- [ ] 《设计心理学》第三章\n- [ ] 给阳台的绿植换盆",
            );
            life.paper_style = PaperStyle::Vintage;
            [welcome, tips, life]
        })
    }

    pub fn is_pristine_starter(note: &Note) -> bool {
        note.rev == 1 && Self::starter_notes().contains(note)
    }

    fn seed_initial_data_if_empty(&self) -> Result<()> {
        let mut conn = self.lock_conn();
        let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let initialized: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM settings WHERE key = 'initialized_v1')
                 OR EXISTS(SELECT 1 FROM notes) OR EXISTS(SELECT 1 FROM folders)
                 OR EXISTS(SELECT 1 FROM sync_dirty)",
            [],
            |row| row.get(0),
        )?;
        if initialized {
            return Ok(());
        }

        for (id, name, order) in [
            (Self::STARTER_WORK, "灵感与随笔", 10),
            (Self::STARTER_LIFE, "生活清单", 20),
        ] {
            tx.execute(
                "INSERT INTO folders (id, name, sort_order, created_at, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?4)",
                params![id, name, order, Self::STARTER_DATE.to_rfc3339()],
            )?;
        }
        for note in Self::starter_notes() {
            Self::save_note_tx(&tx, note, true, true)?;
        }
        tx.execute(
            "INSERT INTO settings (key, value) VALUES ('initialized_v1', 'true')",
            [],
        )?;
        tx.commit()?;
        Ok(())
    }

    // ==================== SETTINGS ====================

    pub fn get_setting(&self, key: &str) -> Result<Option<String>> {
        let conn = self.lock_conn();
        let val = conn
            .query_row("SELECT value FROM settings WHERE key = ?1", [key], |row| {
                row.get(0)
            })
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
            .query_row("SELECT value FROM sync_meta WHERE key = ?1", [key], |row| {
                row.get(0)
            })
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
        Self::read_folders(&self.lock_conn(), false)
    }

    fn read_folders(conn: &Connection, for_sync: bool) -> Result<Vec<Folder>> {
        let mut stmt = conn.prepare(
            r#"
            SELECT f.id, f.name, f.icon, f.kind, f.sort_order, f.created_at, f.updated_at, f.deleted_at,
                   CASE WHEN ?1 THEN 0 ELSE
                   (SELECT COUNT(*) FROM notes n WHERE n.folder_id = f.id AND n.deleted_at IS NULL) END
            FROM folders f
            WHERE ?1 OR f.deleted_at IS NULL
            ORDER BY f.sort_order ASC, f.created_at ASC, f.id ASC
            "#,
        )?;
        let rows = stmt.query_map([for_sync], |row| {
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
        Self::insert_folder(&conn, &folder)?;
        Ok(folder)
    }

    fn insert_folder(conn: &Connection, folder: &Folder) -> Result<()> {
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
        Ok(())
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
        let mut conn = self.lock_conn();
        let tx = conn.transaction()?;
        let now = Utc::now().to_rfc3339();
        tx.execute(
            "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at)
             SELECT id, ?1 FROM notes WHERE folder_id = ?2",
            params![now, folder_id],
        )?;
        tx.execute(
            "UPDATE notes SET folder_id = NULL, rev = rev + 1, updated_at = ?1 WHERE folder_id = ?2",
            params![now, folder_id],
        )?;
        tx.execute(
            "UPDATE folders SET deleted_at = ?1, updated_at = ?1 WHERE id = ?2",
            params![now, folder_id],
        )?;
        tx.commit()?;
        Ok(())
    }

    // ==================== NOTES CRUD ====================

    pub fn create_note(
        &self,
        folder_id: Option<String>,
        content: impl Into<String>,
    ) -> Result<Note> {
        let conn = self.lock_conn();
        let max_order: f64 = conn
            .query_row(
                "SELECT COALESCE(MAX(sort_order), 0.0) FROM notes WHERE deleted_at IS NULL",
                [],
                |row| row.get(0),
            )
            .unwrap_or(0.0);
        let note = Note::new(folder_id, content, max_order + 1000.0);
        let tx = conn.unchecked_transaction()?;
        Self::save_note_tx(&tx, &note, true, true)?;
        tx.commit()?;
        Ok(note)
    }

    pub fn get_note(&self, note_id: &str) -> Result<Option<Note>> {
        let conn = self.lock_conn();
        Self::read_note(&conn, note_id)
    }

    fn read_note(conn: &Connection, note_id: &str) -> Result<Option<Note>> {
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

    fn read_sync_notes(conn: &Connection) -> Result<Vec<Note>> {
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
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let current = Self::read_note(&tx, &note.id)?.context("便签已被删除")?;
        anyhow::ensure!(
            current.rev == note.rev && current.content_hash == note.content_hash,
            "便签已在其他位置更新，请重新打开"
        );

        let metadata_only = current.content == note.content
            && current.is_locked == note.is_locked
            && current.deleted_at == note.deleted_at
            && current.encrypted_payload == note.encrypted_payload;

        let mut updated = note.clone();
        if !metadata_only {
            updated.refresh_derived_fields();
        }
        if touch_updated_at {
            updated.updated_at = Utc::now();
        }
        updated.rev += 1;

        if metadata_only {
            let updated_str = updated.updated_at.to_rfc3339();
            tx.prepare_cached(
                "UPDATE notes SET folder_id = ?1, paper_style = ?2, is_pinned = ?3, is_starred = ?4, sort_order = ?5, rev = ?6, updated_at = ?7 WHERE id = ?8",
            )?
            .execute(params![
                updated.folder_id,
                updated.paper_style.as_str(),
                updated.is_pinned as i64,
                updated.is_starred as i64,
                updated.sort_order,
                updated.rev,
                updated_str,
                updated.id,
            ])?;
            if mark_dirty {
                tx.prepare_cached(
                    "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
                )?
                .execute(params![updated.id, Utc::now().to_rfc3339()])?;
            }
        } else {
            Self::save_note_tx(&tx, &updated, mark_dirty, record_version)?;
        }
        tx.commit()?;
        Ok(updated)
    }

    fn save_note_tx(
        conn: &Connection,
        note: &Note,
        mark_dirty: bool,
        record_version: bool,
    ) -> Result<()> {
        if note.is_locked {
            anyhow::ensure!(
                note.content.is_empty() && note.encrypted_payload.is_some(),
                "不能向私密便签写入明文"
            );
            conn.execute(
                "UPDATE sync_base_snapshots SET base_content = '' WHERE note_id = ?1",
                [&note.id],
            )?;
            conn.execute("DELETE FROM note_versions WHERE note_id = ?1", [&note.id])?;
        }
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

        if record_version {
            Self::snapshot(conn, note, false)?;
        }

        if mark_dirty {
            conn.execute(
                "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
                params![note.id, Utc::now().to_rfc3339()],
            )?;
        }

        Ok(())
    }

    fn snapshot(conn: &Connection, note: &Note, force: bool) -> Result<()> {
        // Record Time-Machine version snapshot (deduplicated + throttled to avoid spam)
        if !note.is_locked && note.deleted_at.is_none() && !note.content.trim().is_empty() {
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
                        force || Utc::now() - dt >= Duration::seconds(45)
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

        Ok(())
    }

    pub fn apply_ai_edit(&self, id: &str, rev: i64, original: &str, content: &str) -> Result<Note> {
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let mut note = Self::read_note(&tx, id)?.context("便签已被删除")?;
        anyhow::ensure!(
            !note.is_locked
                && note.deleted_at.is_none()
                && note.rev == rev
                && note.content == original,
            "便签状态已更新，请重新引用"
        );
        anyhow::ensure!(!content.trim().is_empty(), "不能用空回答替换便签");
        if content != original {
            Self::snapshot(&tx, &note, true)?;
            note.content = content.to_string();
            note.refresh_derived_fields();
            note.updated_at = Utc::now();
            note.rev += 1;
            Self::save_note_tx(&tx, &note, true, false)?;
        }
        tx.commit()?;
        Ok(note)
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
        if filter.has_images_only {
            conditions.push("n.has_images = 1 AND n.is_locked = 0".to_string());
        }
        if filter.has_todos_only {
            conditions.push("n.checklist_total > 0 AND n.is_locked = 0".to_string());
        }
        let date_filter_str = if filter.updated_today_only {
            Some(Local::now().format("%Y-%m-%d").to_string())
        } else {
            filter.date_ymd.clone()
        };
        if let Some(ref ymd) = date_filter_str
            && let Ok(day) = NaiveDate::parse_from_str(ymd.trim(), "%Y-%m-%d")
            && let Some(start_naive) = day.and_hms_opt(0, 0, 0)
            && let Some(end_naive) = (day + Duration::days(1)).and_hms_opt(0, 0, 0)
        {
            let start_utc = Local
                .from_local_datetime(&start_naive)
                .earliest()
                .map(|dt| dt.with_timezone(&Utc))
                .unwrap_or_else(|| Utc.from_utc_datetime(&start_naive));
            let end_utc = Local
                .from_local_datetime(&end_naive)
                .earliest()
                .map(|dt| dt.with_timezone(&Utc))
                .unwrap_or_else(|| Utc.from_utc_datetime(&end_naive));
            sql_params.push(start_utc.to_rfc3339());
            let p1 = sql_params.len();
            sql_params.push(end_utc.to_rfc3339());
            let p2 = sql_params.len();
            conditions.push(format!(
                "((n.updated_at >= ?{p1} AND n.updated_at < ?{p2}) OR (n.created_at >= ?{p1} AND n.created_at < ?{p2}))"
            ));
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
        let rows = stmt.query_map(
            rusqlite::params_from_iter(sql_params.iter()),
            row_to_summary,
        )?;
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
        let mut conn = self.lock_conn();
        let tx = conn.transaction()?;
        tx.execute("DELETE FROM notes_fts WHERE note_id = ?1", [note_id])?;
        if tx.execute("DELETE FROM notes WHERE id = ?1", [note_id])? > 0 {
            // A dirty id without a row propagates the purge without retaining the text.
            tx.execute(
                "UPDATE sync_base_snapshots SET base_content = '' WHERE note_id = ?1",
                [note_id],
            )?;
            tx.execute(
                "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
                params![note_id, Utc::now().to_rfc3339()],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    pub fn list_todos(&self) -> Result<Vec<TodoItem>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare_cached(
            r#"
            SELECT id, title, content, updated_at
            FROM notes
            WHERE deleted_at IS NULL AND is_locked = 0 AND checklist_total > 0
            ORDER BY updated_at DESC
            "#,
        )?;
        let rows = stmt.query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                parse_dt(&row.get::<_, String>(3)?),
            ))
        })?;
        let mut out = Vec::new();
        for row in rows {
            let (note_id, note_title, content, updated_at) = row?;
            let mut in_fence = false;
            for (line_index, line) in content.lines().enumerate() {
                let trimmed = line.trim_start();
                if trimmed.starts_with("```") {
                    in_fence = !in_fence;
                    continue;
                }
                if in_fence {
                    continue;
                }
                let indent_spaces = line.len() - trimmed.len();
                let parsed = if let Some(rest) = trimmed
                    .strip_prefix("- [x] ")
                    .or_else(|| trimmed.strip_prefix("- [X] "))
                {
                    Some((true, rest))
                } else if let Some(rest) = trimmed.strip_prefix("- [ ] ") {
                    Some((false, rest))
                } else {
                    None
                };
                if let Some((checked, text)) = parsed {
                    let clean = text.trim();
                    if !clean.is_empty() {
                        out.push(TodoItem {
                            note_id: note_id.clone(),
                            note_title: note_title.clone(),
                            line_index,
                            text: clean.to_string(),
                            checked,
                            indent: indent_spaces / 2,
                            updated_at,
                        });
                    }
                }
            }
        }
        out.sort_by(|a, b| {
            a.checked
                .cmp(&b.checked)
                .then_with(|| b.updated_at.cmp(&a.updated_at))
                .then_with(|| a.line_index.cmp(&b.line_index))
        });
        Ok(out)
    }

    pub fn toggle_todo_item(
        &self,
        note_id: &str,
        line_index: usize,
        checked: bool,
    ) -> Result<Note> {
        let mut note = self
            .get_note(note_id)?
            .ok_or_else(|| anyhow!("便签不存在"))?;
        anyhow::ensure!(
            !note.is_locked && note.deleted_at.is_none(),
            "无法修改此便签待办"
        );
        let mut lines: Vec<String> = note.content.split('\n').map(str::to_string).collect();
        anyhow::ensure!(line_index < lines.len(), "待办行位置已变更，请刷新后重试");
        let line = &lines[line_index];
        let trimmed = line.trim_start();
        let prefix = &line[..line.len() - trimmed.len()];
        let rest = trimmed
            .strip_prefix("- [ ] ")
            .or_else(|| trimmed.strip_prefix("- [x] "))
            .or_else(|| trimmed.strip_prefix("- [X] "))
            .ok_or_else(|| anyhow!("目标行已不再是待办项"))?;
        lines[line_index] = format!("{prefix}- [{}] {rest}", if checked { "x" } else { " " });
        note.content = lines.join("\n");
        self.update_note(&note, true)
    }

    pub fn list_note_dates(
        &self,
        year: i32,
        month: u32,
    ) -> Result<std::collections::BTreeMap<String, i64>> {
        let conn = self.lock_conn();
        let start_day =
            NaiveDate::from_ymd_opt(year, month, 1).ok_or_else(|| anyhow!("无效年月"))?;
        let next_month = if month == 12 {
            NaiveDate::from_ymd_opt(year + 1, 1, 1)
        } else {
            NaiveDate::from_ymd_opt(year, month + 1, 1)
        }
        .ok_or_else(|| anyhow!("无效年月"))?;
        // Pad +/- 1 day in UTC query to cover all timezones cleanly, then group by local date.
        let query_start =
            Utc.from_utc_datetime(&start_day.and_hms_opt(0, 0, 0).unwrap()) - Duration::days(1);
        let query_end =
            Utc.from_utc_datetime(&next_month.and_hms_opt(0, 0, 0).unwrap()) + Duration::days(1);
        let mut stmt = conn.prepare_cached(
            r#"
            SELECT created_at, updated_at
            FROM notes
            WHERE deleted_at IS NULL
              AND ((updated_at >= ?1 AND updated_at < ?2) OR (created_at >= ?1 AND created_at < ?2))
            "#,
        )?;
        let rows = stmt.query_map(
            params![query_start.to_rfc3339(), query_end.to_rfc3339()],
            |row| Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?)),
        )?;
        let mut day_counts = [0i64; 32];
        for row in rows {
            let (created_raw, updated_raw) = row?;
            let c_local = parse_dt(&created_raw).with_timezone(&Local);
            let u_local = parse_dt(&updated_raw).with_timezone(&Local);
            let c_day = if c_local.year() == year && c_local.month() == month {
                Some(c_local.day() as usize)
            } else {
                None
            };
            let u_day = if u_local.year() == year && u_local.month() == month {
                Some(u_local.day() as usize)
            } else {
                None
            };
            if let Some(ud) = u_day
                && ud < 32
            {
                day_counts[ud] += 1;
            }
            if let Some(cd) = c_day
                && u_day != Some(cd)
                && cd < 32
            {
                day_counts[cd] += 1;
            }
        }
        let mut counts = std::collections::BTreeMap::<String, i64>::new();
        for (day, &cnt) in day_counts.iter().enumerate().skip(1) {
            if cnt > 0 {
                counts.insert(format!("{year:04}-{month:02}-{day:02}"), cnt);
            }
        }
        Ok(counts)
    }

    pub fn batch_update_notes(
        &self,
        ids: &[String],
        folder_id: Option<Option<String>>,
        is_pinned: Option<bool>,
        is_starred: Option<bool>,
        soft_delete: bool,
    ) -> Result<usize> {
        if ids.is_empty() {
            return Ok(0);
        }
        let conn = self.lock_conn();
        let tx = conn.unchecked_transaction()?;
        let now = Utc::now().to_rfc3339();
        let mut count = 0usize;

        if soft_delete {
            let mut upd = tx.prepare_cached(
                "UPDATE notes SET deleted_at = ?1, rev = rev + 1, updated_at = ?1 WHERE id = ?2 AND deleted_at IS NULL",
            )?;
            let mut del_fts = tx.prepare_cached("DELETE FROM notes_fts WHERE note_id = ?1")?;
            let mut del_tags = tx.prepare_cached("DELETE FROM note_tags WHERE note_id = ?1")?;
            let mut del_links =
                tx.prepare_cached("DELETE FROM note_links WHERE source_note_id = ?1")?;
            let mut del_emb = tx.prepare_cached("DELETE FROM embeddings WHERE note_id = ?1")?;
            let mut mark = tx.prepare_cached(
                "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
            )?;
            for id in ids {
                if upd.execute(params![now, id])? > 0 {
                    del_fts.execute([id])?;
                    del_tags.execute([id])?;
                    del_links.execute([id])?;
                    del_emb.execute([id])?;
                    mark.execute(params![id, now])?;
                    count += 1;
                }
            }
        } else {
            let mut get_meta = tx.prepare_cached(
                "SELECT folder_id, is_pinned, is_starred FROM notes WHERE id = ?1",
            )?;
            let mut upd_meta = tx.prepare_cached(
                "UPDATE notes SET folder_id = ?1, is_pinned = ?2, is_starred = ?3, rev = rev + 1 WHERE id = ?4",
            )?;
            let mut mark = tx.prepare_cached(
                "INSERT OR REPLACE INTO sync_dirty (note_id, dirty_at) VALUES (?1, ?2)",
            )?;
            for id in ids {
                let row: Option<(Option<String>, i64, i64)> = get_meta
                    .query_row([id], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
                    .optional()?;
                let Some((cur_folder, cur_pin, cur_star)) = row else {
                    continue;
                };
                let next_folder = match &folder_id {
                    Some(target) => target.clone(),
                    None => cur_folder.clone(),
                };
                let next_pin = is_pinned.map(|b| b as i64).unwrap_or(cur_pin);
                let next_star = is_starred.map(|b| b as i64).unwrap_or(cur_star);
                if next_folder != cur_folder || next_pin != cur_pin || next_star != cur_star {
                    upd_meta.execute(params![next_folder, next_pin, next_star, id])?;
                    mark.execute(params![id, now])?;
                    count += 1;
                }
            }
        }

        tx.commit()?;
        Ok(count)
    }

    pub fn merge_notes(&self, ids: &[String], folder_id: Option<String>) -> Result<Note> {
        anyhow::ensure!(ids.len() >= 2, "请至少选择两篇便签进行合并");
        let mut parts = Vec::new();
        for id in ids {
            let Some(note) = self.get_note(id)? else {
                continue;
            };
            anyhow::ensure!(
                !note.is_locked && note.deleted_at.is_none(),
                "私密或已删除便签不能合并"
            );
            let body = note.content.trim();
            if !body.is_empty() {
                parts.push(body.to_string());
            }
        }
        anyhow::ensure!(!parts.is_empty(), "所选便签没有可合并的正文");
        let combined = parts.join("\n\n---\n\n");
        self.create_note(folder_id, combined)
    }

    pub fn list_plain_notes(&self, limit: usize) -> Result<Vec<Note>> {
        let conn = self.lock_conn();
        let mut stmt = conn.prepare(
            r#"
            SELECT id, folder_id, title, content, excerpt, paper_style, is_pinned, is_starred,
                   is_locked, encrypted_payload, sort_order, word_count, char_count, has_images,
                   checklist_done, checklist_total, tags_json, wiki_links_json, attachments_json,
                   rev, content_hash, created_at, updated_at, deleted_at
            FROM notes
            WHERE deleted_at IS NULL AND is_locked = 0
            ORDER BY updated_at DESC
            LIMIT ?1
            "#,
        )?;
        let rows = stmt.query_map([limit as i64], row_to_note)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn backups_dir(&self) -> Result<PathBuf> {
        let dir = self.data_dir.join("backups");
        fs::create_dir_all(&dir).context("无法创建本地快照目录")?;
        Ok(dir)
    }

    // ==================== SEARCH, TAGS, BACKLINKS, VERSIONS ====================

    pub fn search_notes(&self, query: &str, limit: usize) -> Result<Vec<SearchHit>> {
        self.search_in_scope(query, limit, None, false)
    }

    pub fn search_in_scope(
        &self,
        query: &str,
        limit: usize,
        folder_id: Option<&str>,
        starred_only: bool,
    ) -> Result<Vec<SearchHit>> {
        let query = query.trim();
        if query.is_empty() || limit == 0 || query.chars().count() > 512 {
            return Ok(vec![]);
        }
        let matcher = crate::search::Query::new(query)?;
        let conn = self.lock_conn();

        // Helper to hydrate full NoteSummary + snippet ONLY for the winning <= limit IDs.
        let hydrate_summary = |conn: &Connection, id: &str| -> Result<Option<(NoteSummary, String)>> {
            let mut stmt = conn.prepare_cached(
                "SELECT id, folder_id, title, excerpt, paper_style, is_pinned, is_starred,
                 is_locked, sort_order, word_count, has_images, first_image_hash,
                 checklist_done, checklist_total, tags_json, created_at, updated_at, deleted_at, content
                 FROM notes WHERE id = ?1",
            )?;
            let res = stmt
                .query_row([id], |row| Ok((row_to_summary(row)?, row.get::<_, String>(18)?)))
                .optional()?;
            Ok(res)
        };

        // Fast path for #tag queries: filter inside SQLite C engine on tiny `note_tags` table.
        if matcher.tags_only {
            let use_instr = matcher.is_direct_utf8_substr();
            let param = if use_instr {
                matcher.raw_text.clone()
            } else {
                matcher.like_pattern()
            };
            let mut stmt = if use_instr {
                conn.prepare_cached(
                    "SELECT t.note_id, t.tag, n.updated_at
                     FROM note_tags t
                     JOIN notes n ON n.id = t.note_id
                     WHERE instr(t.tag, ?1) > 0
                       AND n.deleted_at IS NULL AND n.is_locked = 0
                       AND (?2 IS NULL OR n.folder_id = ?2)
                       AND (NOT ?3 OR n.is_starred = 1)",
                )?
            } else {
                conn.prepare_cached(
                    "SELECT t.note_id, t.tag, n.updated_at
                     FROM note_tags t
                     JOIN notes n ON n.id = t.note_id
                     WHERE t.tag LIKE ?1 ESCAPE '\\'
                       AND n.deleted_at IS NULL AND n.is_locked = 0
                       AND (?2 IS NULL OR n.folder_id = ?2)
                       AND (NOT ?3 OR n.is_starred = 1)",
                )?
            };
            let mut rows = stmt.query(params![param, folder_id, starred_only])?;
            let mut best: std::collections::HashMap<String, (f64, String, String)> =
                std::collections::HashMap::new();
            while let Some(row) = rows.next()? {
                let tag = row.get_ref(1)?.as_str()?;
                if let Some((score, snippet)) = matcher.score_tag(tag) {
                    let id = row.get_ref(0)?.as_str()?;
                    if let Some(existing) = best.get_mut(id) {
                        if score > existing.0 {
                            existing.0 = score;
                            existing.1 = snippet;
                        }
                    } else {
                        best.insert(
                            id.to_string(),
                            (score, snippet, row.get::<_, String>(2)?),
                        );
                    }
                }
            }
            let mut ranked: Vec<(String, f64, String, String)> = best
                .into_iter()
                .map(|(id, (score, snip, upd))| (id, score, snip, upd))
                .collect();
            if ranked.len() > limit {
                ranked.select_nth_unstable_by(limit, |a, b| {
                    b.1.total_cmp(&a.1).then_with(|| b.3.cmp(&a.3))
                });
                ranked.truncate(limit);
            }
            ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| b.3.cmp(&a.3)));
            let mut out = Vec::with_capacity(ranked.len());
            for (id, score, snippet, _) in ranked {
                if let Some((note, _)) = hydrate_summary(&conn, &id)? {
                    out.push(SearchHit {
                        note,
                        score,
                        snippet,
                        match_kind: "tag".into(),
                    });
                }
            }
            return Ok(out);
        }

        // Lightweight candidate tuple: ZERO NoteSummary / JSON / timestamp / snippet allocation during scan!
        struct Cand {
            id: String,
            score: f64,
            updated_at: String,
            kind: &'static str,
            sel: u8,
            span: (usize, usize),
        }

        let mut cands: Vec<Cand> = Vec::with_capacity(limit * 2);
        // Single FTS5 lookup (no duplicate MATCH, no SQL temp B-tree sort).
        let mut fts_ranks: std::collections::HashMap<String, f64> =
            std::collections::HashMap::new();
        if let Some(fts_query) = tokenize_query(query) {
            let mut stmt = conn.prepare_cached(
                "SELECT note_id, -bm25(notes_fts,1.0,5.0,2.0,3.0,3.0) FROM notes_fts WHERE notes_fts MATCH ?1",
            )?;
            let mut rows = stmt.query([fts_query])?;
            while let Some(row) = rows.next()? {
                fts_ranks.insert(row.get::<_, String>(0)?, row.get::<_, f64>(1)?);
            }
        }

        // Single sequential pass over `notes`: scores title first (skipping content scan on title hit!),
        // then SIMD exact body, multi-term, FTS/pinyin, dual-anchor SIMD near, and title-only typo
        // with zero NoteSummary / snippet / String allocation for candidates below top-K floor!
        let mut stmt = conn.prepare_cached(
            "SELECT id, title, content, tags_json, updated_at
             FROM notes
             WHERE deleted_at IS NULL AND is_locked = 0
               AND (?1 IS NULL OR folder_id = ?1)
               AND (NOT ?2 OR is_starred = 1)",
        )?;
        let mut rows = stmt.query(params![folder_id, starred_only])?;
        let need_near = matcher.has_near();
        let need_typo = matcher.has_typo();
        let need_terms = matcher.has_terms();
        let mut high_tier_count = 0usize;
        let mut floor_score = f64::NEG_INFINITY;
        let mut floor_updated = String::new();
        let mut floor_active = false;
        while let Some(row) = rows.next()? {
            let id_str = row.get_ref(0)?.as_str()?;
            let title = row.get_ref(1)?.as_str()?;
            let rank = fts_ranks.get(id_str).copied();

            // Check title BEFORE touching `content` column at all!
            let hit = matcher.score_exact(title, "", "").or_else(|| {
                if floor_active && floor_score > 95.0 {
                    return None;
                }
                let content = row.get_ref(2).ok()?.as_str().ok()?;
                let tags = row.get_ref(3).ok()?.as_str().ok()?;
                matcher
                    .score_exact("", content, tags)
                    .or_else(|| if need_terms { matcher.score_terms(title, content) } else { None })
                    .or_else(|| rank.map(|r| (65. + r.min(8.), "fts_pinyin", 0u8, (0, 0))))
                    .or_else(|| {
                        if high_tier_count < limit && need_near {
                            matcher.score_near(title, content)
                        } else {
                            None
                        }
                    })
                    .or_else(|| {
                        if high_tier_count < limit && need_typo {
                            matcher.score_typo_title(title)
                        } else {
                            None
                        }
                    })
            });

            if let Some((score, kind, sel, span)) = hit {
                if score >= 65.0 {
                    high_tier_count += 1;
                }
                let upd_str = row.get_ref(4)?.as_str()?;
                if floor_active
                    && (score < floor_score
                        || (score == floor_score && upd_str <= floor_updated.as_str()))
                {
                    continue;
                }
                cands.push(Cand {
                    id: id_str.to_string(),
                    score,
                    updated_at: upd_str.to_string(),
                    kind,
                    sel,
                    span,
                });
                if cands.len() >= limit * 4 {
                    cands.select_nth_unstable_by(limit, |a, b| {
                        b.score
                            .total_cmp(&a.score)
                            .then_with(|| b.updated_at.cmp(&a.updated_at))
                    });
                    cands.truncate(limit);
                    cands.sort_by(|a, b| {
                        b.score
                            .total_cmp(&a.score)
                            .then_with(|| b.updated_at.cmp(&a.updated_at))
                    });
                    if let Some(last) = cands.last() {
                        floor_score = last.score;
                        floor_updated.clear();
                        floor_updated.push_str(&last.updated_at);
                        floor_active = true;
                    }
                }
            }
        }

        // O(N) partial selection to top-K, then sort only the <= limit winners!
        if cands.len() > limit {
            cands.select_nth_unstable_by(limit, |a, b| {
                b.score
                    .total_cmp(&a.score)
                    .then_with(|| b.updated_at.cmp(&a.updated_at))
            });
            cands.truncate(limit);
        }
        cands.sort_by(|a, b| {
            b.score
                .total_cmp(&a.score)
                .then_with(|| b.updated_at.cmp(&a.updated_at))
        });

        // Hydrate full NoteSummary + snippet ONLY for the <= limit winners!
        let mut out = Vec::with_capacity(cands.len());
        for c in cands {
            if let Some((note, content)) = hydrate_summary(&conn, &c.id)? {
                let mut snippet = matcher.build_snippet(&note.title, &content, c.sel, c.span);
                if snippet.is_empty() {
                    snippet = note.excerpt.clone();
                }
                out.push(SearchHit {
                    note,
                    score: c.score,
                    snippet,
                    match_kind: c.kind.into(),
                });
            }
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
        let mut stmt = conn.prepare_cached(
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
        if Self::read_note(&conn, note_id)?.is_some_and(|n| n.is_locked) {
            return Ok(vec![]);
        }
        Self::read_versions(&conn, note_id)
    }

    fn read_versions(conn: &Connection, note_id: &str) -> Result<Vec<NoteVersion>> {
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
        anyhow::ensure!(!note.is_locked, "请先解除私密加密");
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
        Self::read_dirty_ids(&self.lock_conn())
    }

    fn read_dirty_ids(conn: &Connection) -> Result<Vec<String>> {
        let mut stmt = conn.prepare("SELECT note_id FROM sync_dirty ORDER BY dirty_at ASC")?;
        let rows = stmt.query_map([], |row| row.get(0))?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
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

    // ==================== EMBEDDINGS (LOCAL VECTOR STORE) ====================

    pub fn replace_note_embeddings(&self, note_id: &str, chunks: &[EmbeddingChunk]) -> Result<()> {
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
        let mut stmt = conn.prepare_cached(
            r#"
            SELECT
                COALESCE(SUM(CASE WHEN deleted_at IS NULL THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN deleted_at IS NULL AND is_starred = 1 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN deleted_at IS NULL AND is_locked = 1 THEN 1 ELSE 0 END), 0),
                COALESCE(SUM(CASE WHEN deleted_at IS NOT NULL THEN 1 ELSE 0 END), 0)
            FROM notes
            "#,
        )?;
        let res = stmt.query_row([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)))?;
        Ok(res)
    }
}

fn parse_dt(s: &str) -> DateTime<Utc> {
    DateTime::parse_from_rfc3339(s)
        .map(|d| d.with_timezone(&Utc))
        .unwrap_or_else(|_| Utc::now())
}

fn row_to_note(row: &rusqlite::Row<'_>) -> rusqlite::Result<Note> {
    let tags: Vec<String> = serde_json::from_str(&row.get::<_, String>(16)?).unwrap_or_default();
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
    let tags: Vec<String> = serde_json::from_str(&row.get::<_, String>(14)?).unwrap_or_default();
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
    fn search_recall_ranking_and_scope() -> Result<()> {
        let dir = TempDir::new()?;
        let db = NoteStore::open(dir.path())?;
        let a = db.create_note(None, "Notebook 周末去上海\n带上护照 #旅行计划")?;
        let b = db.create_note(None, "上海\n周末 护照 旅行")?;
        assert_eq!(db.search_notes("上海", 1)?[0].note.id, b.id);
        for q in ["周上海", "护照 上海", "noteobok", "#旅行"] {
            assert!(
                db.search_notes(q, 10)?.iter().any(|h| h.note.id == a.id),
                "{q}"
            );
            assert!(
                db.search_in_scope(q, 10, Some("elsewhere"), false)?
                    .is_empty()
            );
        }
        assert_eq!(db.search_notes("#旅行", 10)?.len(), 1);
        assert!(!db.search_notes("ook", 10)?.is_empty());
        assert!(db.search_notes("nozzbook", 10)?.is_empty());
        Ok(())
    }

    #[test]
    fn full_storage_lifecycle_search_pinyin_crypto_versions() {
        let dir = TempDir::new().unwrap();
        let store = NoteStore::open(dir.path()).unwrap();

        // Starter notes seeded
        let notes = store.list_notes(&NoteFilter::default()).unwrap();
        assert!(notes.len() >= 3);

        let hits_cn = store.search_notes("锤子", 10).unwrap();
        assert!(!hits_cn.is_empty());
        let star = &hits_cn[0].note;
        assert!(
            !store
                .search_in_scope("锤子", 1, star.folder_id.as_deref(), true)
                .unwrap()
                .is_empty()
        );
        assert!(
            store
                .search_in_scope("锤子", 1, Some("another"), false)
                .unwrap()
                .is_empty()
        );
        assert!(
            store
                .search_in_scope("挂耳咖啡", 10, None, true)
                .unwrap()
                .is_empty()
        );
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

    #[test]
    fn todos_dates_batch_merge_and_smart_filters_work() -> Result<()> {
        let dir = TempDir::new()?;
        let store = NoteStore::open(dir.path())?;
        let folder = store.create_folder("项目")?;
        let n1 = store.create_note(
            None,
            "周会纪要 #项目\n- [ ] 确认发布计划\n  - [ ] 核对版本号\n- [x] 整理需求",
        )?;
        let n2 = store.create_note(None, "读书笔记\n引用了 [[周会纪要]]")?;

        // Backlinks & tags
        let backlinks = store.get_backlinks("周会纪要")?;
        assert_eq!(backlinks.len(), 1);
        assert_eq!(backlinks[0].id, n2.id);
        let tags = store.list_tags()?;
        assert!(tags.iter().any(|t| t.tag == "项目" && t.count >= 1));

        // Todos list + atomic toggle
        let todos = store.list_todos()?;
        let target = todos
            .iter()
            .find(|t| t.note_id == n1.id && t.text == "确认发布计划")
            .expect("todo found");
        assert!(!target.checked);
        let toggled = store.toggle_todo_item(&n1.id, target.line_index, true)?;
        assert_eq!(toggled.checklist_done, 2);
        assert!(toggled.content.contains("- [x] 确认发布计划"));

        // Smart filters & calendar dates
        use chrono::Datelike;
        let today = Local::now();
        let dates = store.list_note_dates(today.year(), today.month())?;
        let today_key = today.format("%Y-%m-%d").to_string();
        assert!(dates.get(&today_key).copied().unwrap_or(0) >= 2);
        let today_notes = store.list_notes(&NoteFilter {
            updated_today_only: true,
            ..Default::default()
        })?;
        assert!(today_notes.iter().any(|n| n.id == n1.id));
        let todo_notes = store.list_notes(&NoteFilter {
            has_todos_only: true,
            ..Default::default()
        })?;
        assert!(todo_notes.iter().any(|n| n.id == n1.id));

        // Batch move + star + merge
        let moved = store.batch_update_notes(
            &[n1.id.clone(), n2.id.clone()],
            Some(Some(folder.id.clone())),
            None,
            Some(true),
            false,
        )?;
        assert_eq!(moved, 2);
        let merged = store.merge_notes(&[n1.id.clone(), n2.id.clone()], Some(folder.id.clone()))?;
        assert!(merged.content.contains("确认发布计划"));
        assert!(merged.content.contains("读书笔记"));
        Ok(())
    }
}
