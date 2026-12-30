use super::*;
use std::collections::{HashMap, HashSet};

#[derive(Deserialize)]
pub struct ImportedNote {
    pub content: String,
    pub folder: Option<String>,
    pub mode: Option<String>,
    #[serde(default)]
    pub starred: bool,
    #[serde(default)]
    pub pinned: bool,
}

impl NoteStore {
    fn public_keys(conn: &Connection) -> Result<Vec<(String, String)>> {
        let mut stmt = conn.prepare(
            "SELECT COALESCE(f.name, ''), n.content_hash FROM notes n
            LEFT JOIN folders f ON f.id=n.folder_id AND f.deleted_at IS NULL
            WHERE n.deleted_at IS NULL AND n.is_locked=0",
        )?;
        Ok(stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
            .collect::<rusqlite::Result<_>>()?)
    }

    pub fn transfer_keys(&self) -> Result<Vec<(String, String)>> {
        Self::public_keys(&self.lock_conn())
    }

    pub fn export_notes(
        &self,
        folder: Option<&str>,
        ids: Option<HashSet<String>>,
    ) -> Result<Vec<serde_json::Value>> {
        let conn = self.lock_conn();
        let mut query = conn.prepare(
            "SELECT n.id, n.content, f.name, s.value, n.is_starred, n.is_pinned, n.attachments_json
             FROM notes n LEFT JOIN folders f ON f.id=n.folder_id AND f.deleted_at IS NULL
             LEFT JOIN settings s ON s.key='editor.format.' || n.id
             WHERE n.deleted_at IS NULL AND n.is_locked=0 AND (?1 IS NULL OR n.folder_id=?1)
             ORDER BY n.is_pinned DESC, n.sort_order DESC, n.updated_at DESC",
        )?;
        let mut rows = query.query([folder])?;
        let mut out = Vec::new();
        let mut total = 0;
        while let Some(row) = rows.next()? {
            if let Some(selected) = &ids {
                if !selected.contains(&row.get::<_, String>(0)?) {
                    continue;
                }
            }
            let content: String = row.get(1)?;
            if content.trim().is_empty() {
                continue;
            }
            total += content.len();
            anyhow::ensure!(
                content.len() <= 2 * 1024 * 1024 && total <= 24 * 1024 * 1024 && out.len() < 2000,
                "transfer_too_large"
            );
            out.push(serde_json::json!({
                "content": content,
                "folder": row.get::<_, Option<String>>(2)?,
                "mode": row.get::<_, Option<String>>(3)?,
                "starred": row.get::<_, bool>(4)?,
                "pinned": row.get::<_, bool>(5)?,
                "images": serde_json::from_str::<Vec<String>>(&row.get::<_, String>(6)?)?,
            }));
        }
        Ok(out)
    }

    // One transaction per batch. Recheck duplicates here since sync may have
    // changed the library while the user was choosing notes in the preview.
    pub fn import_notes(&self, notes: Vec<ImportedNote>) -> Result<usize> {
        anyhow::ensure!(notes.len() <= 2000, "Too many notes");
        let mut conn = self.lock_conn();
        let tx = conn.transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)?;
        let mut seen: HashSet<_> = Self::public_keys(&tx)?.into_iter().collect();
        let mut folders: HashMap<String, String> = tx.prepare(
            "SELECT name, id FROM folders WHERE deleted_at IS NULL AND kind='user' ORDER BY sort_order DESC"
        )?.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?.collect::<rusqlite::Result<_>>()?;
        let mut order: f64 = tx.query_row(
            "SELECT COALESCE(MAX(sort_order),0) FROM notes WHERE deleted_at IS NULL",
            [],
            |r| r.get(0),
        )?;
        let mut folder_order: i64 = tx.query_row(
            "SELECT COALESCE(MAX(sort_order),0) FROM folders WHERE deleted_at IS NULL",
            [],
            |r| r.get(0),
        )?;
        let mut count = 0;
        for input in notes {
            anyhow::ensure!(
                input.content.len() <= 2 * 1024 * 1024
                    && !input.content.trim().is_empty()
                    && !input.content.contains('\0'),
                "Invalid content"
            );
            let folder = input.folder.as_deref().unwrap_or("").trim();
            anyhow::ensure!(
                folder.len() <= 1024 && !folder.contains('\0'),
                "Invalid folder"
            );
            if !seen.insert((folder.to_owned(), sha256_hex(input.content.as_bytes()))) {
                continue;
            }
            let id = if folder.is_empty() {
                None
            } else if let Some(id) = folders.get(folder) {
                Some(id.clone())
            } else {
                folder_order += 10;
                let item = Folder::new_user(folder, folder_order);
                Self::insert_folder(&tx, &item)?;
                folders.insert(item.name, item.id.clone());
                Some(item.id)
            };
            order += 1000.0;
            let mut note = Note::new(id, input.content, order);
            note.is_starred = input.starred;
            note.is_pinned = input.pinned;
            Self::save_note_tx(&tx, &note, true, true)?;
            if let Some(mode) = input.mode {
                let mode = match mode.as_str() {
                    "markdown" | "plain" => mode.as_str(),
                    "rich" | "richText" => "richText",
                    _ => anyhow::bail!("Invalid editor mode"),
                };
                tx.execute(
                    "INSERT INTO settings (key,value) VALUES(?1,?2)",
                    params![format!("editor.format.{}", note.id), mode],
                )?;
            }
            count += 1;
        }
        tx.commit()?;
        Ok(count)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn import_preserves_metadata_and_rolls_back_invalid_batches() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let store = NoteStore::open(dir.path())?;
        let row = |text: &str| ImportedNote {
            content: text.to_owned(),
            folder: Some("导入".into()),
            mode: Some("markdown".into()),
            starred: true,
            pinned: true,
        };
        let before = store.transfer_keys()?.len();
        assert!(store.import_notes(vec![row("a"), row("")]).is_err());
        assert_eq!(store.transfer_keys()?.len(), before);
        assert!(!store.list_folders()?.iter().any(|f| f.name == "导入"));
        assert_eq!(store.import_notes(vec![row("a"), row("a"), row("b")])?, 2);
        assert_eq!(store.import_notes(vec![row("a")])?, 0);
        let note = store
            .list_notes(&NoteFilter::default())?
            .into_iter()
            .find(|n| n.title == "a")
            .unwrap();
        assert!(note.is_starred && note.is_pinned);
        assert_eq!(
            store
                .get_setting(&format!("editor.format.{}", note.id))?
                .as_deref(),
            Some("markdown")
        );
        let selected = Some(HashSet::from([note.id.clone()]));
        let exported = store.export_notes(None, selected.clone())?;
        assert_eq!(exported.len(), 1);
        assert_eq!(exported[0]["folder"], "导入");
        assert_eq!(exported[0]["mode"], "markdown");
        store.soft_delete_note(&note.id)?;
        assert!(store.export_notes(None, selected)?.is_empty());
        assert_eq!(store.import_notes(vec![row("a")])?, 1);
        Ok(())
    }
}
