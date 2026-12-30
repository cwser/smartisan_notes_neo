use std::collections::{BTreeMap, BTreeSet};

use anyhow::ensure;
use core_domain::to_markdown_document;
use rusqlite::TransactionBehavior;

use super::*;

#[derive(PartialEq)]
pub struct SyncSnapshot {
    pub scope: Option<String>,
    pub folders: Vec<Folder>,
    pub notes: BTreeMap<String, Note>,
    pub dirty: BTreeSet<String>,
}

impl SyncSnapshot {
    fn read(conn: &Connection) -> Result<Self> {
        let scope = conn
            .query_row(
                "SELECT value FROM sync_meta WHERE key = 'scope_v2'",
                [],
                |r| r.get(0),
            )
            .optional()?;
        Ok(Self {
            scope,
            folders: NoteStore::read_folders(conn, true)?,
            notes: NoteStore::read_sync_notes(conn)?
                .into_iter()
                .map(|n| (n.id.clone(), n))
                .collect(),
            dirty: NoteStore::read_dirty_ids(conn)?.into_iter().collect(),
        })
    }
}

#[derive(Default)]
pub struct SyncCommit {
    pub notes: Vec<Note>,
    pub purged: BTreeSet<String>,
    pub folders: Vec<Folder>,
    pub metadata: BTreeMap<&'static str, String>,
}

impl NoteStore {
    pub fn sync_folders(&self) -> Result<Vec<Folder>> {
        Self::read_folders(&self.lock_conn(), true)
    }

    pub fn sync_snapshot(&self) -> Result<SyncSnapshot> {
        let mut conn = self.lock_conn();
        let tx = conn.transaction()?;
        let snapshot = SyncSnapshot::read(&tx)?;
        tx.commit()?;
        Ok(snapshot)
    }

    pub fn commit_sync(&self, expected: &SyncSnapshot, commit: SyncCommit) -> Result<()> {
        let mut conn = self.lock_conn();
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        ensure!(
            SyncSnapshot::read(&tx)? == *expected,
            "同步期间本地便签发生变化，已保留本地修改，请重新同步"
        );
        if expected.scope.as_ref() != commit.metadata.get("scope_v2") {
            tx.execute("DELETE FROM sync_base_snapshots", [])?;
        }
        for f in &commit.folders {
            tx.execute(
                "INSERT INTO folders (id,name,icon,kind,sort_order,created_at,updated_at,deleted_at)
                 VALUES (?1,?2,?3,'user',?4,?5,?6,?7)
                 ON CONFLICT(id) DO UPDATE SET name=excluded.name,icon=excluded.icon,
                    sort_order=excluded.sort_order,updated_at=excluded.updated_at,deleted_at=excluded.deleted_at",
                params![f.id,f.name,f.icon,f.sort_order,f.created_at.to_rfc3339(),
                    f.updated_at.to_rfc3339(),f.deleted_at.map(|d|d.to_rfc3339())],
            )?;
        }
        for id in &commit.purged {
            tx.execute("DELETE FROM notes_fts WHERE note_id = ?1", [id])?;
            tx.execute("DELETE FROM notes WHERE id = ?1", [id])?;
            tx.execute("DELETE FROM sync_base_snapshots WHERE note_id = ?1", [id])?;
        }
        let now = Utc::now().to_rfc3339();
        for note in &commit.notes {
            if expected.notes.get(&note.id) != Some(note) {
                Self::save_note_tx(&tx, note, false, true)?;
            }
            let base = if note.is_locked {
                String::new()
            } else {
                to_markdown_document(note)?
            };
            tx.execute(
                "INSERT OR REPLACE INTO sync_base_snapshots (note_id,base_rev,base_hash,base_content,synced_at)
                 VALUES (?1,?2,?3,?4,?5)",
                params![note.id,note.rev,note.content_hash,base,now],
            )?;
        }
        tx.execute("DELETE FROM sync_dirty", [])?;
        for (key, value) in commit.metadata {
            tx.execute(
                "INSERT OR REPLACE INTO sync_meta (key,value) VALUES (?1,?2)",
                params![key, value],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
}
