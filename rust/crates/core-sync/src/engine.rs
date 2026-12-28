use std::collections::{BTreeMap, BTreeSet};

use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use core_domain::{Folder, Note, from_markdown_document, to_markdown_document};
use core_storage::NoteStore;
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::backend::SyncBackend;
use crate::merge::{MergeOutcome, three_way_merge};

const MANIFEST_PATH: &str = "manifest.json";

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct SyncConfig {
    pub enabled: bool,
    pub server_url: String,
    pub username: String,
    pub password: String,
    pub auto_sync_interval_secs: u64,
}

impl Default for SyncConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            server_url: "https://dav.jianguoyun.com/dav/SmartisanNotes/".to_string(),
            username: String::new(),
            password: String::new(),
            auto_sync_interval_secs: 60,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManifestNoteEntry {
    pub id: String,
    pub rev: i64,
    pub content_hash: String,
    pub updated_at: DateTime<Utc>,
    pub deleted_at: Option<DateTime<Utc>>,
    pub is_locked: bool,
    pub attachments: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SyncManifest {
    pub version: u32,
    pub updated_at: DateTime<Utc>,
    pub folders: Vec<Folder>,
    pub notes: BTreeMap<String, ManifestNoteEntry>,
    pub attachments: BTreeSet<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SyncReport {
    pub pulled: usize,
    pub pushed: usize,
    pub merged: usize,
    pub conflicts: usize,
    pub attachments_uploaded: usize,
    pub attachments_downloaded: usize,
    pub skipped_no_change: bool,
    pub synced_at: DateTime<Utc>,
}

pub struct SyncEngine<'a, B: SyncBackend> {
    store: &'a NoteStore,
    backend: &'a B,
}

impl<'a, B: SyncBackend> SyncEngine<'a, B> {
    pub fn new(store: &'a NoteStore, backend: &'a B) -> Self {
        Self { store, backend }
    }

    pub async fn sync(&self) -> Result<SyncReport> {
        let dirty_ids: BTreeSet<String> = self
            .store
            .list_dirty_note_ids()?
            .into_iter()
            .collect();

        let last_etag = self.store.get_sync_meta("last_manifest_etag")?;
        if dirty_ids.is_empty() {
            if let Some(ref cached_etag) = last_etag {
                if let Ok(Some(remote_etag)) = self.backend.head_etag(MANIFEST_PATH).await {
                    if &remote_etag == cached_etag {
                        let now = Utc::now();
                        self.store.set_sync_meta("last_synced_at", &now.to_rfc3339())?;
                        return Ok(SyncReport {
                            skipped_no_change: true,
                            synced_at: now,
                            ..Default::default()
                        });
                    }
                }
            }
        }

        self.backend.ensure_layout().await?;

        let (mut manifest, mut manifest_dirty) = match self.backend.get_bytes(MANIFEST_PATH).await? {
            Some(obj) => {
                let m: SyncManifest =
                    serde_json::from_slice(&obj.bytes).context("Corrupted remote manifest.json")?;
                (m, false)
            }
            None => (
                SyncManifest {
                    version: 1,
                    updated_at: Utc::now(),
                    ..Default::default()
                },
                true,
            ),
        };

        let mut report = SyncReport::default();

        self.merge_folders(&mut manifest, &mut manifest_dirty)?;

        let local_notes: BTreeMap<String, Note> = self
            .store
            .list_all_notes_for_sync()?
            .into_iter()
            .map(|n| (n.id.clone(), n))
            .collect();

        let all_ids: BTreeSet<String> = local_notes
            .keys()
            .cloned()
            .chain(manifest.notes.keys().cloned())
            .collect();

        for id in all_ids {
            let local_opt = local_notes.get(&id);
            let remote_opt = manifest.notes.get(&id).cloned();
            let is_local_dirty = dirty_ids.contains(&id);

            match (local_opt, remote_opt) {
                (Some(local), None) => {
                    self.upload_note(local, &mut manifest, &mut report).await?;
                    manifest_dirty = true;
                }
                (None, Some(remote_entry)) => {
                    if let Some(remote_note) = self.download_note(&remote_entry.id).await? {
                        self.download_missing_attachments(&remote_note, &mut report)
                            .await?;
                        self.store.apply_synced_note(&remote_note)?;
                        self.store.save_sync_base(&remote_note)?;
                        report.pulled += 1;
                    }
                }
                (Some(local), Some(remote_entry)) => {
                    let same_hash = local.content_hash == remote_entry.content_hash
                        && local.deleted_at == remote_entry.deleted_at;
                    if same_hash {
                        if is_local_dirty {
                            self.store.clear_dirty(&id)?;
                            self.store.save_sync_base(local)?;
                        }
                        continue;
                    }

                    let base_opt = self.store.get_sync_base(&id)?;
                    let remote_changed = base_opt
                        .as_ref()
                        .map(|b| b.base_hash != remote_entry.content_hash || b.base_rev != remote_entry.rev)
                        .unwrap_or(true);
                    let local_changed = is_local_dirty
                        || base_opt
                            .as_ref()
                            .map(|b| b.base_hash != local.content_hash)
                            .unwrap_or(false);

                    match (local_changed, remote_changed) {
                        (true, false) => {
                            self.upload_note(local, &mut manifest, &mut report).await?;
                            manifest_dirty = true;
                        }
                        (false, true) => {
                            if let Some(remote_note) = self.download_note(&id).await? {
                                self.download_missing_attachments(&remote_note, &mut report)
                                    .await?;
                                self.store.apply_synced_note(&remote_note)?;
                                self.store.save_sync_base(&remote_note)?;
                                report.pulled += 1;
                            }
                        }
                        (true, true) => {
                            if let Some(remote_note) = self.download_note(&id).await? {
                                self.download_missing_attachments(&remote_note, &mut report)
                                    .await?;
                                self.resolve_conflict(
                                    local,
                                    &remote_note,
                                    base_opt.as_ref().map(|b| b.base_content.as_str()).unwrap_or(""),
                                    &mut manifest,
                                    &mut report,
                                )
                                .await?;
                                manifest_dirty = true;
                            }
                        }
                        (false, false) => {}
                    }
                }
                (None, None) => {}
            }
        }

        if manifest_dirty {
            manifest.version = 1;
            manifest.updated_at = Utc::now();
            let bytes = serde_json::to_vec_pretty(&manifest)?;
            let new_etag = self
                .backend
                .put_bytes(MANIFEST_PATH, bytes, "application/json")
                .await?;
            if let Some(et) = new_etag {
                self.store.set_sync_meta("last_manifest_etag", &et)?;
            }
        }

        let now = Utc::now();
        report.synced_at = now;
        self.store.set_sync_meta("last_synced_at", &now.to_rfc3339())?;
        self.store
            .set_sync_meta("remote_note_count", &manifest.notes.len().to_string())?;
        Ok(report)
    }

    fn merge_folders(&self, manifest: &mut SyncManifest, manifest_dirty: &mut bool) -> Result<()> {
        let local_folders = self.store.list_folders()?;
        let mut merged: BTreeMap<String, Folder> = BTreeMap::new();
        for f in &manifest.folders {
            merged.insert(f.id.clone(), f.clone());
        }
        for lf in &local_folders {
            match merged.get(&lf.id) {
                Some(rf) if rf.updated_at >= lf.updated_at => {}
                _ => {
                    merged.insert(lf.id.clone(), lf.clone());
                    *manifest_dirty = true;
                }
            }
        }
        for folder in merged.values() {
            self.store.upsert_folder_raw(folder)?;
        }
        let next_list: Vec<Folder> = merged.into_values().collect();
        if next_list != manifest.folders {
            manifest.folders = next_list;
            *manifest_dirty = true;
        }
        Ok(())
    }

    async fn upload_note(
        &self,
        note: &Note,
        manifest: &mut SyncManifest,
        report: &mut SyncReport,
    ) -> Result<()> {
        for hash in &note.attachment_hashes {
            if !manifest.attachments.contains(hash) {
                if let Some(bytes) = self.store.read_attachment(hash)? {
                    self.backend
                        .put_bytes(&format!("attachments/{hash}.bin"), bytes, "application/octet-stream")
                        .await?;
                    manifest.attachments.insert(hash.clone());
                    report.attachments_uploaded += 1;
                }
            }
        }
        let doc = to_markdown_document(note)?;
        self.backend
            .put_bytes(
                &format!("notes/{}.md", note.id),
                doc.into_bytes(),
                "text/markdown; charset=utf-8",
            )
            .await?;

        manifest.notes.insert(
            note.id.clone(),
            ManifestNoteEntry {
                id: note.id.clone(),
                rev: note.rev,
                content_hash: note.content_hash.clone(),
                updated_at: note.updated_at,
                deleted_at: note.deleted_at,
                is_locked: note.is_locked,
                attachments: note.attachment_hashes.clone(),
            },
        );
        self.store.clear_dirty(&note.id)?;
        self.store.save_sync_base(note)?;
        report.pushed += 1;
        Ok(())
    }

    async fn download_note(&self, id: &str) -> Result<Option<Note>> {
        let Some(obj) = self.backend.get_bytes(&format!("notes/{id}.md")).await? else {
            return Ok(None);
        };
        let text = String::from_utf8(obj.bytes).context("Remote note is not valid UTF-8")?;
        let note = from_markdown_document(&text)?;
        Ok(Some(note))
    }

    async fn download_missing_attachments(&self, note: &Note, report: &mut SyncReport) -> Result<()> {
        for hash in &note.attachment_hashes {
            if self.store.read_attachment(hash)?.is_none() {
                if let Some(obj) = self
                    .backend
                    .get_bytes(&format!("attachments/{hash}.bin"))
                    .await?
                {
                    self.store
                        .save_attachment(&obj.bytes, "application/octet-stream", None, None)?;
                    report.attachments_downloaded += 1;
                }
            }
        }
        Ok(())
    }

    async fn resolve_conflict(
        &self,
        local: &Note,
        remote: &Note,
        base_content: &str,
        manifest: &mut SyncManifest,
        report: &mut SyncReport,
    ) -> Result<()> {
        if local.is_locked || remote.is_locked {
            let mut copy = remote.clone();
            copy.id = Uuid::now_v7().to_string();
            copy.title = format!("【冲突副本】{}", remote.title);
            copy.rev = 1;
            self.store.apply_synced_note(&copy)?;
            self.upload_note(&copy, manifest, report).await?;
            self.upload_note(local, manifest, report).await?;
            report.conflicts += 1;
            return Ok(());
        }

        match three_way_merge(base_content, &local.content, &remote.content) {
            MergeOutcome::Clean(merged_text) => {
                let mut merged = local.clone();
                merged.content = merged_text;
                merged.rev = local.rev.max(remote.rev) + 1;
                merged.is_pinned = local.is_pinned || remote.is_pinned;
                merged.is_starred = local.is_starred || remote.is_starred;
                merged.refresh_derived_fields();
                merged.updated_at = Utc::now();
                self.store.apply_synced_note(&merged)?;
                self.upload_note(&merged, manifest, report).await?;
                report.merged += 1;
            }
            MergeOutcome::Conflict {
                primary,
                remote_copy,
            } => {
                let ts = Utc::now().format("%m-%d %H:%M");
                let conflict_body = format!(
                    "# 【同步冲突副本 {ts}】{}\n\n{}",
                    remote.title, remote_copy
                );
                let copy = self.store.create_note(remote.folder_id.clone(), conflict_body)?;
                self.upload_note(&copy, manifest, report).await?;

                let mut winner = local.clone();
                winner.content = primary;
                winner.rev = local.rev.max(remote.rev) + 1;
                winner.refresh_derived_fields();
                winner.updated_at = Utc::now();
                self.store.apply_synced_note(&winner)?;
                self.upload_note(&winner, manifest, report).await?;
                report.conflicts += 1;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;
    use std::sync::Mutex;

    use async_trait::async_trait;
    use core_domain::{NoteFilter, sha256_hex};
    use tempfile::TempDir;

    use super::*;
    use crate::backend::RemoteObject;

    #[derive(Default)]
    struct MockWebDav {
        files: Mutex<HashMap<String, (Vec<u8>, String)>>,
    }

    #[async_trait]
    impl SyncBackend for MockWebDav {
        async fn ensure_layout(&self) -> Result<()> {
            Ok(())
        }
        async fn test_connection(&self) -> Result<String> {
            Ok("ok".into())
        }
        async fn head_etag(&self, rel_path: &str) -> Result<Option<String>> {
            Ok(self
                .files
                .lock()
                .unwrap()
                .get(rel_path)
                .map(|(_, e)| e.clone()))
        }
        async fn get_bytes(&self, rel_path: &str) -> Result<Option<RemoteObject>> {
            Ok(self
                .files
                .lock()
                .unwrap()
                .get(rel_path)
                .map(|(b, e)| RemoteObject {
                    bytes: b.clone(),
                    etag: Some(e.clone()),
                }))
        }
        async fn put_bytes(
            &self,
            rel_path: &str,
            bytes: Vec<u8>,
            _ct: &str,
        ) -> Result<Option<String>> {
            let etag = sha256_hex(&bytes);
            self.files
                .lock()
                .unwrap()
                .insert(rel_path.to_string(), (bytes, etag.clone()));
            Ok(Some(etag))
        }
        async fn delete(&self, rel_path: &str) -> Result<()> {
            self.files.lock().unwrap().remove(rel_path);
            Ok(())
        }
    }

    #[tokio::test]
    async fn two_device_sync_three_way_merge_and_conflict_copy() {
        let cloud = MockWebDav::default();
        let dir_a = TempDir::new().unwrap();
        let dir_b = TempDir::new().unwrap();

        let store_a = NoteStore::open(dir_a.path()).unwrap();
        let store_b = NoteStore::open(dir_b.path()).unwrap();

        let shared = store_a
            .create_note(None, "# 会议纪要\n第一行\n第二行\n第三行\n")
            .unwrap();
        let r1 = SyncEngine::new(&store_a, &cloud).sync().await.unwrap();
        assert!(r1.pushed >= 1);

        let r2 = SyncEngine::new(&store_b, &cloud).sync().await.unwrap();
        assert!(r2.pulled >= 1);

        let r_idle = SyncEngine::new(&store_b, &cloud).sync().await.unwrap();
        assert!(r_idle.skipped_no_change);

        let mut note_a = store_a.get_note(&shared.id).unwrap().unwrap();
        note_a.content = "# 会议纪要\n第一行-A修改\n第二行\n第三行\n".to_string();
        store_a.update_note(&note_a, true).unwrap();

        let mut note_b = store_b.get_note(&shared.id).unwrap().unwrap();
        note_b.content = "# 会议纪要\n第一行\n第二行\n第三行-B修改\n".to_string();
        store_b.update_note(&note_b, true).unwrap();

        SyncEngine::new(&store_a, &cloud).sync().await.unwrap();
        let r_merge = SyncEngine::new(&store_b, &cloud).sync().await.unwrap();
        assert_eq!(r_merge.merged, 1);
        assert_eq!(r_merge.conflicts, 0);

        let merged_b = store_b.get_note(&shared.id).unwrap().unwrap();
        assert!(merged_b.content.contains("第一行-A修改"));
        assert!(merged_b.content.contains("第三行-B修改"));

        SyncEngine::new(&store_a, &cloud).sync().await.unwrap();
        let mut conflict_a = store_a.get_note(&shared.id).unwrap().unwrap();
        conflict_a.content = "# 会议纪要\n冲突行-A\n第二行\n第三行-B修改\n".to_string();
        store_a.update_note(&conflict_a, true).unwrap();

        let mut conflict_b = store_b.get_note(&shared.id).unwrap().unwrap();
        conflict_b.content = "# 会议纪要\n冲突行-B\n第二行\n第三行-B修改\n".to_string();
        store_b.update_note(&conflict_b, true).unwrap();

        SyncEngine::new(&store_a, &cloud).sync().await.unwrap();
        let r_conflict = SyncEngine::new(&store_b, &cloud).sync().await.unwrap();
        assert_eq!(r_conflict.conflicts, 1);
        let all_b = store_b.list_notes(&NoteFilter::default()).unwrap();
        assert!(all_b.iter().any(|n| n.title.contains("同步冲突副本")));
    }
}
