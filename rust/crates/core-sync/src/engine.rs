use std::collections::{BTreeMap, BTreeSet};

use anyhow::{Context, Result, bail, ensure};
use chrono::{DateTime, Utc};
use core_domain::{Folder, Note, from_markdown_document, sha256_hex, to_markdown_document};
use core_storage::{NoteStore, repo::sync::SyncCommit};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::backend::{SyncBackend, WriteCondition, WriteMode};
use crate::merge::{MergeOutcome, three_way_merge};

const MANIFEST_PATH: &str = "manifest.json";

#[derive(Clone, Serialize, Deserialize)]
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
    #[serde(default)]
    pub object_id: Option<Uuid>,
    #[serde(default)]
    pub document_hash: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct SyncManifest {
    pub version: u32,
    pub updated_at: DateTime<Utc>,
    pub folders: Vec<Folder>,
    // Omit v1's required "notes" field so older clients cannot silently publish over v2.
    #[serde(rename = "notes_v2", alias = "notes")]
    pub notes: BTreeMap<String, ManifestNoteEntry>,
    #[serde(default)]
    pub purged: BTreeSet<String>,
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

    fn verified_mode(&self, scope: &str) -> Result<Option<WriteMode>> {
        let cached = self.store.get_sync_meta("verified_write_scope")?;
        Ok(match cached.as_deref().and_then(|s| s.split_once(':')) {
            Some(("etag", id)) if id == scope => Some(WriteMode::Conditional),
            Some(("dir", id)) if id == scope => Some(WriteMode::ExclusiveDirectory),
            _ => None,
        })
    }

    async fn verify(&self, scope: &str) -> Result<(String, WriteMode)> {
        if self.verified_mode(scope)?.is_some() {
            self.store.set_sync_meta("verified_write_scope", "")?;
        }
        let (message, mode) = self.backend.test_connection().await?;
        let key = match mode {
            WriteMode::Conditional => "etag",
            WriteMode::ExclusiveDirectory => "dir",
        };
        self.store
            .set_sync_meta("verified_write_scope", &format!("{key}:{scope}"))?;
        Ok((message, mode))
    }

    pub async fn test_connection(&self) -> Result<String> {
        Ok(self.verify(&self.backend.scope()).await?.0)
    }

    pub async fn sync(&self) -> Result<SyncReport> {
        let scope = self.backend.scope();
        let verified = self.verified_mode(&scope)?;
        let clean = self.store.get_sync_meta("scope_v2")?.as_deref() == Some(&scope)
            && self.store.list_dirty_note_ids()?.is_empty()
            && self.store.get_sync_meta("folders_hash")?
                == Some(folder_hash(&self.store.sync_folders()?)?);
        let unchanged = || -> Result<SyncReport> {
            let synced_at = Utc::now();
            self.store
                .set_sync_meta("last_synced_at", &synced_at.to_rfc3339())?;
            Ok(SyncReport {
                skipped_no_change: true,
                synced_at,
                ..Default::default()
            })
        };
        if clean
            && verified == Some(WriteMode::Conditional)
            && let Some(tag) = self.store.get_sync_meta("last_manifest_etag")?
            && crate::webdav::is_strong_tag(&tag)
            && let Ok(Some(current)) = self.backend.head_etag(MANIFEST_PATH).await
            && tag == current
        {
            return unchanged();
        }
        let remote = if verified == Some(WriteMode::ExclusiveDirectory) {
            self.backend.get_bytes(MANIFEST_PATH).await?
        } else {
            self.backend.get_versioned(MANIFEST_PATH).await?
        };
        // A collection-only server can return the same ETag for different versions.
        let mut manifest_hash = remote.as_ref().map(|o| sha256_hex(&o.bytes));
        if clean
            && manifest_hash.is_some()
            && self.store.get_sync_meta("manifest_hash")? == manifest_hash
        {
            return unchanged();
        }
        let mut etag = remote.as_ref().and_then(|o| o.etag.clone());
        let mut manifest = match &remote {
            None => {
                self.backend.ensure_layout().await?;
                SyncManifest::default()
            }
            Some(obj) => {
                let parsed: SyncManifest = serde_json::from_slice(&obj.bytes)
                    .context("无法读取WebDAV 同步清单，已停止同步")?;
                ensure!(matches!(parsed.version, 1 | 2), "请更新应用后再同步此目录");
                parsed
            }
        };
        let local = self.store.sync_snapshot()?;
        let same_scope = local.scope.as_deref() == Some(&scope);
        let mut report = SyncReport::default();
        let mut commit = SyncCommit {
            folders: merge_folders(&local.folders, &manifest.folders),
            ..Default::default()
        };
        let mut changed = remote.is_none() || manifest.folders != commit.folders;
        manifest.folders.clone_from(&commit.folders);
        let mut uploads = Vec::new();
        let mut obsolete = Vec::new();
        let ids: BTreeSet<_> = local
            .notes
            .keys()
            .chain(local.dirty.iter())
            .chain(manifest.notes.keys())
            .cloned()
            .collect();

        for id in ids {
            ensure!(Uuid::parse_str(&id).is_ok(), "同步清单中包含无效便签 ID");
            let note = local.notes.get(&id);
            let entry = manifest.notes.get(&id);
            let dirty = local.dirty.contains(&id);
            if let Some(remote_note) = entry {
                ensure!(
                    remote_note.id == id && !manifest.purged.contains(&id),
                    "远端便签信息不一致"
                );
            }
            if note.is_none() && dirty {
                if let Some(entry) = entry {
                    let base = self.store.get_sync_base(&id)?;
                    if !same_scope
                        || !base.is_some_and(|b| {
                            b.base_rev == entry.rev && b.base_hash == entry.content_hash
                        })
                    {
                        // The purge applies only to the revision the user actually saw.
                        commit.notes.push(self.download(entry, &mut report).await?);
                        report.conflicts += 1;
                        report.pulled += 1;
                        continue;
                    }
                    obsolete.push(entry.path());
                    manifest.notes.remove(&id);
                    manifest.purged.insert(id.clone());
                    changed = true;
                    report.pushed += 1;
                }
                commit.purged.insert(id);
                continue;
            }
            if manifest.purged.contains(&id) {
                if let Some(note) = note {
                    if (dirty || !same_scope) && !NoteStore::is_pristine_starter(note) {
                        uploads.push(conflict_copy(note)?);
                        report.conflicts += 1;
                    }
                    commit.purged.insert(id);
                    report.pulled += 1;
                }
                continue;
            }
            match (note, entry) {
                (Some(note), None) => uploads.push(note.clone()),
                (None, Some(entry)) => {
                    let other = self.download(entry, &mut report).await?;
                    if other.is_locked && entry.object_id.is_none() {
                        uploads.push(other);
                    } else {
                        commit.notes.push(other);
                    }
                    report.pulled += 1;
                }
                (Some(note), Some(entry)) => {
                    if entry.matches(note)? && !(entry.is_locked && entry.object_id.is_none()) {
                        if dirty || !same_scope {
                            commit.notes.push(note.clone());
                        }
                        continue;
                    }
                    let base = if same_scope {
                        self.store.get_sync_base(&id)?
                    } else {
                        None
                    };
                    if base.as_ref().is_some_and(|b| {
                        b.base_hash == entry.content_hash && b.base_rev == entry.rev
                    }) {
                        uploads.push(note.clone());
                        continue;
                    }
                    let other = self.download(entry, &mut report).await?;
                    if other.is_locked
                        && note.encrypted_payload == other.encrypted_payload
                        && entry.object_id.is_none()
                    {
                        uploads.push(if dirty { note.clone() } else { other });
                        continue;
                    }
                    if (!dirty && same_scope) || NoteStore::is_pristine_starter(note) {
                        commit.notes.push(other);
                        report.pulled += 1;
                        continue;
                    }
                    if NoteStore::is_pristine_starter(&other) {
                        uploads.push(note.clone());
                        continue;
                    }
                    ensure!(
                        !note.is_locked && !other.is_locked,
                        "私密便签同时在两端发生变化，已保留双方内容，请先备份并处理冲突"
                    );
                    let original = base.and_then(|b| from_markdown_document(&b.base_content).ok());
                    if let Some(merged) = original
                        .as_ref()
                        .and_then(|base| merge_notes(base, note, &other))
                    {
                        uploads.push(merged);
                        report.merged += 1;
                    } else {
                        uploads.push(conflict_copy(&other)?);
                        uploads.push(note.clone());
                        report.conflicts += 1;
                    }
                }
                (None, None) => {}
            }
        }
        if changed || !uploads.is_empty() {
            let mode = match verified {
                Some(mode) => mode,
                None => self.verify(&scope).await?.1,
            };
            let condition = match (mode, &remote) {
                (WriteMode::ExclusiveDirectory, _) => None,
                (WriteMode::Conditional, None) => Some(WriteCondition::Create),
                (WriteMode::Conditional, Some(_)) => {
                    let tag = etag
                        .as_deref()
                        .filter(|s| crate::webdav::is_strong_tag(s))
                        .context("WebDAV 未提供强 ETag，请重新保存并测试同步设置")?;
                    Some(WriteCondition::Match(tag))
                }
            };
            for note in uploads {
                if let Some(old) = manifest.notes.get(&note.id) {
                    obsolete.push(old.path());
                }
                self.upload(&note, &mut manifest, &mut report).await?;
                commit.notes.push(note);
            }
            manifest.version = 2;
            manifest.updated_at = Utc::now();
            manifest.attachments = manifest
                .notes
                .values()
                .flat_map(|e| e.attachments.iter().cloned())
                .collect();
            let json = serde_json::to_vec_pretty(&manifest)?;
            manifest_hash = Some(sha256_hex(&json));
            etag = if let Some(guard) = condition {
                self.backend
                    .put_bytes(MANIFEST_PATH, json, "application/json", guard)
                    .await?
            } else {
                self.backend
                    .publish_exclusive(
                        MANIFEST_PATH,
                        remote.as_ref().map(|o| o.bytes.as_slice()),
                        &json,
                    )
                    .await?;
                None
            };
            // Object ids are unique per upload. Never remove a prior version before publication.
            for path in obsolete {
                self.backend.delete(&path).await?;
            }
        }

        report.synced_at = Utc::now();
        commit.metadata = BTreeMap::from([
            ("last_manifest_etag", etag.unwrap_or_default()),
            ("manifest_hash", manifest_hash.unwrap_or_default()),
            ("folders_hash", folder_hash(&commit.folders)?),
            ("scope_v2", scope),
            ("last_synced_at", report.synced_at.to_rfc3339()),
            ("remote_note_count", manifest.notes.len().to_string()),
            ("conflict_count", report.conflicts.to_string()),
        ]);
        self.store.commit_sync(&local, commit)?;
        Ok(report)
    }

    async fn upload(
        &self,
        note: &Note,
        manifest: &mut SyncManifest,
        report: &mut SyncReport,
    ) -> Result<()> {
        if note.is_locked {
            ensure!(
                note.encrypted_payload.is_some()
                    && note.content.is_empty()
                    && note.attachment_hashes.is_empty(),
                "私密便签格式异常，已停止上传"
            );
        }
        for hash in &note.attachment_hashes {
            if !manifest.attachments.contains(hash) {
                ensure!(valid_hash(hash), "附件标识无效");
                let bytes = self
                    .store
                    .read_attachment(hash)?
                    .context("本地附件缺失，已暂停同步")?;
                ensure!(sha256_hex(&bytes) == *hash, "本地附件校验失败");
                self.backend
                    .put_bytes(
                        &format!("attachments/{hash}.bin"),
                        bytes,
                        "application/octet-stream",
                        WriteCondition::Unconditional,
                    )
                    .await?;
                manifest.attachments.insert(hash.clone());
                report.attachments_uploaded += 1;
            }
        }
        let doc = to_markdown_document(note)?;
        let entry = ManifestNoteEntry {
            id: note.id.clone(),
            rev: note.rev,
            content_hash: note.content_hash.clone(),
            updated_at: note.updated_at,
            deleted_at: note.deleted_at,
            is_locked: note.is_locked,
            attachments: note.attachment_hashes.clone(),
            object_id: Some(Uuid::now_v7()),
            document_hash: Some(sha256_hex(doc.as_bytes())),
        };
        self.backend
            .put_bytes(
                &entry.path(),
                doc.into_bytes(),
                "text/markdown; charset=utf-8",
                WriteCondition::Create,
            )
            .await?;
        manifest.notes.insert(note.id.clone(), entry);
        report.pushed += 1;
        Ok(())
    }

    async fn download(&self, entry: &ManifestNoteEntry, report: &mut SyncReport) -> Result<Note> {
        let obj = self
            .backend
            .get_bytes(&entry.path())
            .await?
            .context("远端便签文件缺失，已暂停同步")?;
        if let Some(expected) = &entry.document_hash {
            ensure!(*expected == sha256_hex(&obj.bytes), "远端便签校验失败");
        }
        let note = from_markdown_document(std::str::from_utf8(&obj.bytes)?)?;
        ensure!(
            entry.id == note.id
                && entry.rev == note.rev
                && entry.is_locked == note.is_locked
                && entry.updated_at == note.updated_at
                && entry.deleted_at == note.deleted_at
                && (entry.content_hash == note.content_hash
                    || (entry.is_locked && entry.object_id.is_none())),
            "远端便签与清单不一致，已暂停同步"
        );
        for hash in &note.attachment_hashes {
            if self.store.read_attachment(hash)?.is_none() {
                let obj = self
                    .backend
                    .get_bytes(&format!("attachments/{hash}.bin"))
                    .await?
                    .context("远端附件缺失，已暂停同步")?;
                ensure!(sha256_hex(&obj.bytes) == *hash, "远端附件校验失败");
                self.store
                    .save_attachment(&obj.bytes, "application/octet-stream", None, None)?;
                report.attachments_downloaded += 1;
            }
        }
        Ok(note)
    }
}

impl ManifestNoteEntry {
    fn path(&self) -> String {
        match self.object_id {
            Some(object) => format!("notes/{}-{object}.md", self.id),
            None => format!("notes/{}.md", self.id),
        }
    }

    fn matches(&self, note: &Note) -> Result<bool> {
        if self.content_hash != note.content_hash
            || self.rev != note.rev
            || self.updated_at != note.updated_at
            || self.deleted_at != note.deleted_at
            || self.is_locked != note.is_locked
        {
            return Ok(false);
        }
        if let Some(hash) = &self.document_hash {
            return Ok(*hash == sha256_hex(to_markdown_document(note)?.as_bytes()));
        }
        Ok(true)
    }
}

fn valid_hash(hash: &str) -> bool {
    hash.len() == 64 && hash.bytes().all(|b| b.is_ascii_hexdigit())
}

fn folder_hash(folders: &[Folder]) -> Result<String> {
    Ok(sha256_hex(&serde_json::to_vec(folders)?))
}

fn merge_folders(local: &[Folder], remote: &[Folder]) -> Vec<Folder> {
    let mut merged = BTreeMap::new();
    for folder in remote.iter().chain(local) {
        if merged
            .get(&folder.id)
            .is_some_and(|f: &Folder| f.updated_at >= folder.updated_at)
        {
            continue;
        }
        let mut f = folder.clone();
        f.note_count = 0;
        merged.insert(f.id.clone(), f);
    }
    let mut result: Vec<_> = merged.into_values().collect();
    result.sort_by(|a, b| {
        (a.sort_order, a.created_at, &a.id).cmp(&(b.sort_order, b.created_at, &b.id))
    });
    result
}

fn conflict_copy(source: &Note) -> Result<Note> {
    if source.is_locked {
        bail!("私密便签同时在两端发生变化，已保留双方内容，请先备份并处理冲突");
    }
    let mut copy = source.clone();
    copy.id = Uuid::now_v7().to_string();
    copy.content = format!("# 【同步冲突副本】{}\n\n{}", source.title, source.content);
    copy.deleted_at = None;
    copy.rev = 1;
    copy.updated_at = Utc::now();
    copy.refresh_derived_fields();
    Ok(copy)
}

fn merge_notes(base: &Note, local: &Note, remote: &Note) -> Option<Note> {
    if local.deleted_at != remote.deleted_at {
        return None;
    }
    let MergeOutcome::Clean(content) =
        three_way_merge(&base.content, &local.content, &remote.content)
    else {
        return None;
    };
    let mut merged = local.clone();
    macro_rules! combine {
        ($field:ident) => {
            if local.$field == base.$field {
                merged.$field = remote.$field.clone();
            } else if remote.$field != base.$field && remote.$field != local.$field {
                return None;
            }
        };
    }
    combine!(is_pinned);
    combine!(is_starred);
    combine!(folder_id);
    combine!(sort_order);
    combine!(paper_style);
    merged.rev = local.rev.max(remote.rev).checked_add(1)?;
    merged.content = content;
    merged.updated_at = Utc::now();
    merged.refresh_derived_fields();
    Some(merged)
}

#[cfg(test)]
mod tests;
