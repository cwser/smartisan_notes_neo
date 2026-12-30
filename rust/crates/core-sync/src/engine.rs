use std::collections::{BTreeMap, BTreeSet};

use anyhow::{Context, Result, bail, ensure};
use chrono::{DateTime, Utc};
use core_domain::{Folder, Note, from_markdown_document, sha256_hex, to_markdown_document};
use core_storage::{NoteStore, repo::sync::SyncCommit};
use serde::{Deserialize, Serialize};
use uuid::Uuid;

use crate::backend::{RemoteObject, SyncBackend, WriteCondition, WriteMode};
use crate::merge::{MergeOutcome, three_way_merge};

const MANIFEST_PATH: &str = "manifest.json";
const MANIFESTS_DIR: &str = "manifests/";
const MAX_LINEAGE: usize = 16;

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
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub lineage: Vec<Uuid>,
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
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub purged_objects: BTreeMap<String, Uuid>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub parents: Vec<String>,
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
            Some(("snap", id)) if id == scope => Some(WriteMode::ImmutableSnapshots),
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
            WriteMode::ImmutableSnapshots => "snap",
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
        let mode = match self.verified_mode(&scope)? {
            Some(mode) => mode,
            None => self.verify(&scope).await?.1,
        };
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

        let mut report = SyncReport::default();
        let mut remote_raw: Option<RemoteObject> = None;
        let mut etag: Option<String> = None;
        let mut manifest_hash: Option<String> = None;
        let mut heads_key_out: Option<String> = None;
        let mut active_head_names: Vec<String> = Vec::new();
        let mut superseded_snap_files: Vec<String> = Vec::new();
        let mut pre_resolved_remote_notes: BTreeMap<String, Note> = BTreeMap::new();
        let mut forced_uploads: Vec<Note> = Vec::new();
        let mut remote_existed = false;
        let mut needs_consolidation = false;

        let local = self.store.sync_snapshot()?;
        let same_scope = local.scope.as_deref() == Some(&scope);

        let mut manifest = if mode == WriteMode::ImmutableSnapshots {
            let mut snap_files = self.list_snapshot_files().await?;
            if !snap_files.is_empty() {
                let heads_key = sha256_hex(snap_files.join("\n").as_bytes());
                if clean
                    && self.store.get_sync_meta("manifest_heads_key")? == Some(heads_key.clone())
                {
                    return unchanged();
                }
                let mut downloaded = self.download_snapshots(&snap_files).await?;
                if downloaded.is_empty() {
                    // Concurrent GC removed every listed snapshot; re-list once.
                    snap_files = self.list_snapshot_files().await?;
                    downloaded = self.download_snapshots(&snap_files).await?;
                }
                ensure!(
                    !downloaded.is_empty(),
                    "无法读取WebDAV 同步清单，已停止同步"
                );
                let referenced: BTreeSet<String> = downloaded
                    .iter()
                    .flat_map(|s| s.manifest.parents.iter().cloned())
                    .collect();
                let mut active = Vec::new();
                for snap in downloaded {
                    if referenced.contains(&snap.name) {
                        superseded_snap_files.push(snap.name);
                    } else {
                        active.push(snap);
                    }
                }
                if active.is_empty() {
                    // Defensive fallback against cyclic or malformed parent references.
                    bail!("WebDAV 同步快照引用异常，已停止同步");
                }
                active_head_names = active.iter().map(|s| s.name.clone()).collect();
                remote_existed = true;
                if active.len() == 1 {
                    let single = active.into_iter().next().unwrap();
                    let hash = sha256_hex(&single.bytes);
                    manifest_hash = Some(hash.clone());
                    if clean
                        && superseded_snap_files.is_empty()
                        && self.store.get_sync_meta("manifest_hash")? == Some(hash)
                    {
                        self.store.set_sync_meta("manifest_heads_key", &heads_key)?;
                        return unchanged();
                    }
                    heads_key_out = Some(heads_key);
                    if !superseded_snap_files.is_empty() {
                        needs_consolidation = true;
                    }
                    single.manifest
                } else {
                    needs_consolidation = true;
                    self.merge_remote_heads(
                        active,
                        same_scope,
                        &mut pre_resolved_remote_notes,
                        &mut forced_uploads,
                        &mut report,
                    )
                    .await?
                }
            } else {
                // First snapshot sync or migration from legacy v1/v2 manifest.json
                let legacy = self.backend.get_bytes(MANIFEST_PATH).await?;
                match legacy {
                    None => {
                        self.backend.ensure_layout().await?;
                        SyncManifest::default()
                    }
                    Some(obj) => {
                        let hash = sha256_hex(&obj.bytes);
                        manifest_hash = Some(hash.clone());
                        if clean && self.store.get_sync_meta("manifest_hash")? == Some(hash) {
                            return unchanged();
                        }
                        let parsed = parse_manifest(&obj.bytes)?;
                        remote_existed = true;
                        self.backend.ensure_layout().await?;
                        parsed
                    }
                }
            }
        } else {
            if clean
                && mode == WriteMode::Conditional
                && let Some(tag) = self.store.get_sync_meta("last_manifest_etag")?
                && crate::webdav::is_strong_tag(&tag)
                && let Ok(Some(current)) = self.backend.head_etag(MANIFEST_PATH).await
                && tag == current
            {
                return unchanged();
            }
            let remote = if mode == WriteMode::ExclusiveDirectory {
                self.backend.get_bytes(MANIFEST_PATH).await?
            } else {
                self.backend.get_versioned(MANIFEST_PATH).await?
            };
            // A collection-only server can return the same ETag for different versions.
            manifest_hash = remote.as_ref().map(|o| sha256_hex(&o.bytes));
            if clean
                && manifest_hash.is_some()
                && self.store.get_sync_meta("manifest_hash")? == manifest_hash
            {
                return unchanged();
            }
            etag = remote.as_ref().and_then(|o| o.etag.clone());
            let parsed = match &remote {
                None => {
                    self.backend.ensure_layout().await?;
                    SyncManifest::default()
                }
                Some(obj) => {
                    remote_existed = true;
                    parse_manifest(&obj.bytes)?
                }
            };
            remote_raw = remote;
            parsed
        };

        let mut commit = SyncCommit {
            folders: merge_folders(&local.folders, &manifest.folders),
            ..Default::default()
        };
        let mut changed =
            !remote_existed || needs_consolidation || manifest.folders != commit.folders;
        manifest.folders.clone_from(&commit.folders);
        let mut uploads = forced_uploads;
        let mut obsolete = Vec::new();
        let ids: BTreeSet<_> = local
            .notes
            .keys()
            .chain(local.dirty.iter())
            .chain(manifest.notes.keys())
            .chain(pre_resolved_remote_notes.keys())
            .cloned()
            .collect();

        for id in ids {
            ensure!(Uuid::parse_str(&id).is_ok(), "同步清单中包含无效便签 ID");
            let note = local.notes.get(&id);
            let entry = manifest.notes.get(&id);
            let pre_resolved = pre_resolved_remote_notes.get(&id);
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
                        || pre_resolved.is_some()
                        || !base.is_some_and(|b| {
                            b.base_rev == entry.rev && b.base_hash == entry.content_hash
                        })
                    {
                        // The purge applies only to the revision the user actually saw.
                        let remote_note = match pre_resolved {
                            Some(n) => n.clone(),
                            None => self.download(entry, &mut report).await?,
                        };
                        commit.notes.push(remote_note);
                        report.conflicts += 1;
                        report.pulled += 1;
                        continue;
                    }
                    obsolete.push(entry.path());
                    if let Some(oid) = entry.object_id {
                        manifest.purged_objects.insert(id.clone(), oid);
                    }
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
            if let Some(resolved) = pre_resolved {
                match note {
                    None => {
                        uploads.push(resolved.clone());
                        report.pulled += 1;
                    }
                    Some(local_note) => {
                        if !dirty && same_scope {
                            uploads.push(resolved.clone());
                            report.pulled += 1;
                        } else if local_note.content_hash == resolved.content_hash
                            && local_note.deleted_at == resolved.deleted_at
                        {
                            uploads.push(resolved.clone());
                        } else if NoteStore::is_pristine_starter(local_note) {
                            uploads.push(resolved.clone());
                            report.pulled += 1;
                        } else {
                            ensure!(
                                !local_note.is_locked && !resolved.is_locked,
                                "私密便签同时在两端发生变化，已保留双方内容，请先备份并处理冲突"
                            );
                            let base = if same_scope {
                                self.store.get_sync_base(&id)?
                            } else {
                                None
                            };
                            let original =
                                base.and_then(|b| from_markdown_document(&b.base_content).ok());
                            if let Some(merged) = original
                                .as_ref()
                                .and_then(|b| merge_notes(b, local_note, resolved))
                            {
                                uploads.push(merged);
                                report.merged += 1;
                            } else {
                                uploads.push(conflict_copy(resolved)?);
                                uploads.push(local_note.clone());
                                report.conflicts += 1;
                            }
                        }
                    }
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
            let condition = match (mode, &remote_raw) {
                (WriteMode::ExclusiveDirectory | WriteMode::ImmutableSnapshots, _) => None,
                (WriteMode::Conditional, None) => Some(WriteCondition::Create),
                (WriteMode::Conditional, Some(_)) => {
                    let tag = etag
                        .as_deref()
                        .filter(|s| crate::webdav::is_strong_tag(s))
                        .context("WebDAV 未提供强 ETag，请重新保存并测试同步设置")?;
                    Some(WriteCondition::Match(tag))
                }
            };
            let note_write_cond = match mode {
                WriteMode::Conditional => WriteCondition::Create,
                WriteMode::ExclusiveDirectory | WriteMode::ImmutableSnapshots => {
                    WriteCondition::Unconditional
                }
            };
            for note in uploads {
                let prev_lineage = manifest
                    .notes
                    .get(&note.id)
                    .map(|old| {
                        if mode == WriteMode::ImmutableSnapshots {
                            // Keep the immediate parent object (1 generation) on remote so
                            // concurrent devices racing on the same base can fetch the true
                            // common ancestor for exact 3-way merges; GC older ancestors.
                            for older_oid in &old.lineage {
                                obsolete.push(format!("notes/{}-{older_oid}.md", old.id));
                            }
                        } else {
                            obsolete.push(old.path());
                        }
                        old.next_lineage()
                    })
                    .unwrap_or_default();
                self.upload(
                    &note,
                    &mut manifest,
                    &mut report,
                    note_write_cond,
                    prev_lineage,
                )
                .await?;
                commit.notes.push(note);
            }
            manifest.version = 2;
            manifest.updated_at = Utc::now();
            manifest.attachments = manifest
                .notes
                .values()
                .flat_map(|e| e.attachments.iter().cloned())
                .collect();
            if mode == WriteMode::ImmutableSnapshots {
                manifest.parents = active_head_names.clone();
                let json = serde_json::to_vec_pretty(&manifest)?;
                let expected_hash = sha256_hex(&json);
                manifest_hash = Some(expected_hash);
                let snap_name = format!(
                    "{:013}-{}.json",
                    Utc::now().timestamp_millis().max(0),
                    Uuid::now_v7()
                );
                let snap_path = format!("{MANIFESTS_DIR}{snap_name}");
                self.backend
                    .put_bytes(
                        &snap_path,
                        json.clone(),
                        "application/json",
                        WriteCondition::Unconditional,
                    )
                    .await?;
                let readback = self.backend.get_bytes(&snap_path).await?;
                ensure!(
                    readback.as_ref().map(|o| o.bytes.as_slice()) == Some(json.as_slice()),
                    "未能核对远端快照，已保留本地更改，请稍后重试"
                );
                etag = None;

                let mut all_cleaned = true;
                for old_snap in active_head_names.iter().chain(superseded_snap_files.iter()) {
                    if self
                        .backend
                        .delete(&format!("{MANIFESTS_DIR}{old_snap}"))
                        .await
                        .is_err()
                    {
                        all_cleaned = false;
                    }
                }
                heads_key_out = if all_cleaned {
                    Some(sha256_hex(snap_name.as_bytes()))
                } else {
                    None
                };
                if active_head_names.len() <= 1 {
                    for path in obsolete {
                        let _ = self.backend.delete(&path).await;
                    }
                }
            } else {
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
                            remote_raw.as_ref().map(|o| o.bytes.as_slice()),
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
        }

        report.synced_at = Utc::now();
        commit.metadata = BTreeMap::from([
            ("last_manifest_etag", etag.unwrap_or_default()),
            ("manifest_hash", manifest_hash.unwrap_or_default()),
            ("manifest_heads_key", heads_key_out.unwrap_or_default()),
            ("folders_hash", folder_hash(&commit.folders)?),
            ("scope_v2", scope),
            ("last_synced_at", report.synced_at.to_rfc3339()),
            ("remote_note_count", manifest.notes.len().to_string()),
            ("conflict_count", report.conflicts.to_string()),
        ]);
        self.store.commit_sync(&local, commit)?;
        Ok(report)
    }

    async fn list_snapshot_files(&self) -> Result<Vec<String>> {
        let mut files: Vec<String> = self
            .backend
            .list_dir(MANIFESTS_DIR)
            .await?
            .into_iter()
            .filter(|name| name.ends_with(".json"))
            .collect();
        files.sort();
        Ok(files)
    }

    async fn download_snapshots(&self, names: &[String]) -> Result<Vec<DownloadedSnapshot>> {
        let mut out = Vec::with_capacity(names.len());
        for name in names {
            if let Some(obj) = self
                .backend
                .get_bytes(&format!("{MANIFESTS_DIR}{name}"))
                .await?
            {
                let manifest = parse_manifest(&obj.bytes)?;
                out.push(DownloadedSnapshot {
                    name: name.clone(),
                    bytes: obj.bytes,
                    manifest,
                });
            }
        }
        Ok(out)
    }

    async fn merge_remote_heads(
        &self,
        heads: Vec<DownloadedSnapshot>,
        same_scope: bool,
        resolved_notes: &mut BTreeMap<String, Note>,
        extra_conflict_copies: &mut Vec<Note>,
        report: &mut SyncReport,
    ) -> Result<SyncManifest> {
        let mut iter = heads.into_iter();
        let mut acc = iter.next().unwrap().manifest;
        for next_snap in iter {
            let next = next_snap.manifest;
            acc.folders = merge_folders(&acc.folders, &next.folders);
            let all_ids: BTreeSet<String> = acc
                .notes
                .keys()
                .chain(next.notes.keys())
                .chain(acc.purged.iter())
                .chain(next.purged.iter())
                .cloned()
                .collect();

            for id in all_ids {
                let left_entry = acc.notes.get(&id).cloned();
                let right_entry = next.notes.get(&id).cloned();
                let left_purged = acc.purged.contains(&id);
                let right_purged = next.purged.contains(&id);

                match (left_entry, right_entry) {
                    (None, None) => {
                        if left_purged || right_purged {
                            acc.purged.insert(id.clone());
                            if let Some(oid) = next.purged_objects.get(&id) {
                                acc.purged_objects.entry(id).or_insert(*oid);
                            }
                        }
                    }
                    (Some(l), None) => {
                        if right_purged {
                            let purged_oid = next.purged_objects.get(&id);
                            let unchanged_since_purge =
                                purged_oid.is_some() && l.object_id.as_ref() == purged_oid;
                            if unchanged_since_purge {
                                acc.notes.remove(&id);
                                resolved_notes.remove(&id);
                                acc.purged.insert(id.clone());
                                if let Some(oid) = purged_oid {
                                    acc.purged_objects.insert(id, *oid);
                                }
                            } else {
                                // Concurrent edit wins over purge of an older revision.
                                report.conflicts += 1;
                            }
                        }
                    }
                    (None, Some(r)) => {
                        if left_purged {
                            let purged_oid = acc.purged_objects.get(&id);
                            let unchanged_since_purge =
                                purged_oid.is_some() && r.object_id.as_ref() == purged_oid;
                            if !unchanged_since_purge {
                                acc.purged.remove(&id);
                                acc.purged_objects.remove(&id);
                                acc.notes.insert(id, r);
                                report.conflicts += 1;
                            }
                        } else {
                            acc.notes.insert(id, r);
                        }
                    }
                    (Some(mut l), Some(mut r)) => {
                        if l.object_id == r.object_id
                            && l.content_hash == r.content_hash
                            && l.rev == r.rev
                            && l.deleted_at == r.deleted_at
                        {
                            continue;
                        }
                        if r.dominates(&l) {
                            resolved_notes.remove(&id);
                            acc.notes.insert(id, r);
                            continue;
                        }
                        if l.dominates(&r) {
                            continue;
                        }
                        let left_note = match resolved_notes.get(&id) {
                            Some(n) => n.clone(),
                            None => self.download(&l, report).await?,
                        };
                        let right_note = self.download(&r, report).await?;
                        if NoteStore::is_pristine_starter(&left_note)
                            && !NoteStore::is_pristine_starter(&right_note)
                        {
                            r.merge_lineage_from(&l);
                            resolved_notes.remove(&id);
                            acc.notes.insert(id, r);
                            continue;
                        }
                        if NoteStore::is_pristine_starter(&right_note)
                            && !NoteStore::is_pristine_starter(&left_note)
                        {
                            l.merge_lineage_from(&r);
                            acc.notes.insert(id, l);
                            continue;
                        }
                        if left_note.is_locked || right_note.is_locked {
                            if left_note.is_locked
                                && right_note.is_locked
                                && left_note.encrypted_payload == right_note.encrypted_payload
                                && left_note.deleted_at == right_note.deleted_at
                            {
                                l.merge_lineage_from(&r);
                                acc.notes.insert(id, l);
                                continue;
                            }
                            bail!("私密便签同时在两端发生变化，已保留双方内容，请先备份并处理冲突");
                        }
                        if left_note.content_hash == right_note.content_hash
                            && left_note.deleted_at == right_note.deleted_at
                            && left_note.folder_id == right_note.folder_id
                            && left_note.is_pinned == right_note.is_pinned
                            && left_note.is_starred == right_note.is_starred
                        {
                            if (r.rev, r.updated_at) > (l.rev, l.updated_at) {
                                r.merge_lineage_from(&l);
                                resolved_notes.remove(&id);
                                acc.notes.insert(id, r);
                            } else {
                                l.merge_lineage_from(&r);
                                acc.notes.insert(id, l);
                            }
                            continue;
                        }

                        // Genuine concurrent edit across two remote heads: try 3-way merge via common ancestor.
                        let common_base =
                            self.load_common_ancestor(&id, &l, &r, same_scope).await?;
                        if let Some(merged) = common_base
                            .as_ref()
                            .and_then(|base| merge_notes(base, &left_note, &right_note))
                        {
                            l.merge_lineage_from(&r);
                            acc.notes.insert(id.clone(), l);
                            resolved_notes.insert(id, merged);
                            report.merged += 1;
                        } else {
                            let (primary_note, secondary_note, mut winner_entry, loser_entry) = if (
                                right_note.updated_at,
                                right_note.rev,
                                &right_note.content_hash,
                            )
                                > (left_note.updated_at, left_note.rev, &left_note.content_hash)
                            {
                                (right_note, left_note, r, l)
                            } else {
                                (left_note, right_note, l, r)
                            };
                            winner_entry.merge_lineage_from(&loser_entry);
                            extra_conflict_copies.push(conflict_copy(&secondary_note)?);
                            acc.notes.insert(id.clone(), winner_entry);
                            resolved_notes.insert(id, primary_note);
                            report.conflicts += 1;
                        }
                    }
                }
            }
        }
        Ok(acc)
    }

    async fn load_common_ancestor(
        &self,
        note_id: &str,
        left: &ManifestNoteEntry,
        right: &ManifestNoteEntry,
        same_scope: bool,
    ) -> Result<Option<Note>> {
        for oid in &left.lineage {
            if right.lineage.contains(oid) {
                let path = format!("notes/{note_id}-{oid}.md");
                if let Ok(Some(obj)) = self.backend.get_bytes(&path).await
                    && let Ok(text) = std::str::from_utf8(&obj.bytes)
                    && let Ok(note) = from_markdown_document(text)
                {
                    return Ok(Some(note));
                }
            }
        }
        if same_scope
            && let Some(base) = self.store.get_sync_base(note_id)?
            && base.base_hash != left.content_hash
            && base.base_hash != right.content_hash
            && base.base_rev <= left.rev.min(right.rev)
            && let Ok(note) = from_markdown_document(&base.base_content)
        {
            return Ok(Some(note));
        }
        Ok(None)
    }

    async fn upload(
        &self,
        note: &Note,
        manifest: &mut SyncManifest,
        report: &mut SyncReport,
        note_write_cond: WriteCondition<'_>,
        lineage: Vec<Uuid>,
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
            lineage,
        };
        self.backend
            .put_bytes(
                &entry.path(),
                doc.into_bytes(),
                "text/markdown; charset=utf-8",
                note_write_cond,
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

struct DownloadedSnapshot {
    name: String,
    bytes: Vec<u8>,
    manifest: SyncManifest,
}

fn parse_manifest(bytes: &[u8]) -> Result<SyncManifest> {
    let parsed: SyncManifest =
        serde_json::from_slice(bytes).context("无法读取WebDAV 同步清单，已停止同步")?;
    ensure!(matches!(parsed.version, 1 | 2), "请更新应用后再同步此目录");
    Ok(parsed)
}

impl ManifestNoteEntry {
    fn path(&self) -> String {
        match self.object_id {
            Some(object) => format!("notes/{}-{object}.md", self.id),
            None => format!("notes/{}.md", self.id),
        }
    }

    fn dominates(&self, other: &ManifestNoteEntry) -> bool {
        other
            .object_id
            .is_some_and(|oid| self.lineage.contains(&oid))
    }

    fn next_lineage(&self) -> Vec<Uuid> {
        let mut out = Vec::with_capacity(MAX_LINEAGE);
        if let Some(oid) = self.object_id {
            out.push(oid);
        }
        for oid in &self.lineage {
            if out.len() >= MAX_LINEAGE {
                break;
            }
            if !out.contains(oid) {
                out.push(*oid);
            }
        }
        out
    }

    fn merge_lineage_from(&mut self, other: &ManifestNoteEntry) {
        for oid in other.next_lineage() {
            if self.lineage.len() >= MAX_LINEAGE {
                break;
            }
            if self.object_id != Some(oid) && !self.lineage.contains(&oid) {
                self.lineage.push(oid);
            }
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
