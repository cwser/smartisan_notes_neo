use std::collections::HashMap;
use std::sync::Mutex;

use async_trait::async_trait;
use core_domain::{NoteFilter, sha256_hex};
use tempfile::TempDir;

use super::*;
use crate::backend::RemoteObject;

type BeforePublish = Box<dyn FnOnce() -> Result<()> + Send>;

struct MockWebDav {
    mode: WriteMode,
    reject_probe: bool,
    before_publish: Mutex<Option<BeforePublish>>,
    files: Mutex<HashMap<String, (Vec<u8>, String)>>,
    get_calls: Mutex<usize>,
    list_calls: Mutex<usize>,
}

impl Default for MockWebDav {
    fn default() -> Self {
        Self {
            mode: WriteMode::Conditional,
            reject_probe: false,
            before_publish: Mutex::new(None),
            files: Mutex::new(HashMap::new()),
            get_calls: Mutex::new(0),
            list_calls: Mutex::new(0),
        }
    }
}

#[async_trait]
impl SyncBackend for MockWebDav {
    fn scope(&self) -> String {
        "mock".into()
    }
    async fn ensure_layout(&self) -> Result<()> {
        Ok(())
    }
    async fn test_connection(&self) -> Result<(String, WriteMode)> {
        ensure!(!self.reject_probe, "条件写入不可用");
        Ok(("ok".into(), self.mode))
    }
    async fn list_dir(&self, rel_dir: &str) -> Result<Vec<String>> {
        *self.list_calls.lock().unwrap() += 1;
        let prefix = if rel_dir.is_empty() || rel_dir.ends_with('/') {
            rel_dir.to_string()
        } else {
            format!("{rel_dir}/")
        };
        let mut names: Vec<String> = self
            .files
            .lock()
            .unwrap()
            .keys()
            .filter_map(|k| k.strip_prefix(&prefix))
            .filter(|rel| !rel.is_empty() && !rel.contains('/'))
            .map(str::to_string)
            .collect();
        names.sort();
        Ok(names)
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
        *self.get_calls.lock().unwrap() += 1;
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
        condition: WriteCondition<'_>,
    ) -> Result<Option<String>> {
        if (rel_path == MANIFEST_PATH || rel_path.starts_with(MANIFESTS_DIR))
            && let Some(action) = self.before_publish.lock().unwrap().take()
        {
            action()?;
        }
        let mut files = self.files.lock().unwrap();
        if self.mode == WriteMode::Conditional {
            match condition {
                WriteCondition::Create => ensure!(!files.contains_key(rel_path)),
                WriteCondition::Match(etag) => {
                    ensure!(files.get(rel_path).is_some_and(|(_, e)| e == etag))
                }
                WriteCondition::Unconditional => {}
            }
        }
        let etag = format!("\"{}\"", sha256_hex(&bytes));
        files.insert(rel_path.to_string(), (bytes, etag.clone()));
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
#[tokio::test]
async fn folders_and_metadata_survive_two_device_sync() -> Result<()> {
    use core_domain::PaperStyle;
    let cloud = MockWebDav::default();
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (left, right) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let (send, receive) = (
        SyncEngine::new(&left, &cloud),
        SyncEngine::new(&right, &cloud),
    );
    let folder = left.create_folder("项目")?;
    let mut note = left.create_note(Some(folder.id.clone()), "同一份正文")?;
    send.sync().await?;
    receive.sync().await?;
    assert_eq!(
        left.get_note(&note.id)?.unwrap().folder_id,
        Some(folder.id.clone())
    );
    assert_eq!(
        right.get_note(&note.id)?.unwrap().folder_id,
        Some(folder.id.clone())
    );
    left.rename_folder(&folder.id, "归档")?;
    send.sync().await?;
    receive.sync().await?;
    assert!(right.list_folders()?.iter().any(|f| f.name == "归档"));
    note.is_pinned = true;
    note.is_starred = true;
    note.paper_style = PaperStyle::Vintage;
    left.update_note(&note, true)?;
    send.sync().await?;
    receive.sync().await?;
    let received = right.get_note(&note.id)?.unwrap();
    assert!(received.is_pinned && received.is_starred);
    assert_eq!(received.paper_style, PaperStyle::Vintage);
    left.delete_folder(&folder.id)?;
    send.sync().await?;
    receive.sync().await?;
    assert_eq!(right.get_note(&note.id)?.unwrap().folder_id, None);
    assert!(!right.list_folders()?.iter().any(|f| f.id == folder.id));
    Ok(())
}

#[tokio::test]
async fn purged_note_stays_deleted_on_both_devices() -> Result<()> {
    let cloud = MockWebDav::default();
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (left, right) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let (send, receive) = (
        SyncEngine::new(&left, &cloud),
        SyncEngine::new(&right, &cloud),
    );
    let note = left.create_note(None, "待删除")?;
    send.sync().await?;
    receive.sync().await?;
    left.soft_delete_note(&note.id)?;
    send.sync().await?;
    receive.sync().await?;
    left.purge_note(&note.id)?;
    send.sync().await?;
    receive.sync().await?;
    assert!(right.get_note(&note.id)?.is_none());
    send.sync().await?;
    assert!(left.get_note(&note.id)?.is_none());
    Ok(())
}

#[tokio::test]
async fn failed_manifest_write_keeps_the_last_published_document_and_pending_change() -> Result<()>
{
    let cloud = MockWebDav::default();
    let dir = TempDir::new()?;
    let store = NoteStore::open(dir.path())?;
    let mut note = store.create_note(None, "原稿")?;
    let engine = SyncEngine::new(&store, &cloud);
    engine.sync().await?;
    let old_manifest = cloud.get_bytes(MANIFEST_PATH).await?.unwrap().bytes;
    let old: SyncManifest = serde_json::from_slice(&old_manifest)?;
    let old_path = old.notes[&note.id].path();
    note.content = "修改稿".into();
    store.update_note(&note, true)?;
    *cloud.before_publish.lock().unwrap() = Some(Box::new(|| bail!("模拟断网")));
    assert!(engine.sync().await.is_err());
    assert_eq!(store.list_dirty_note_ids()?, vec![note.id.clone()]);
    assert_eq!(
        cloud.get_bytes(MANIFEST_PATH).await?.unwrap().bytes,
        old_manifest
    );
    let published = cloud.get_bytes(&old_path).await?.unwrap().bytes;
    assert_eq!(
        from_markdown_document(std::str::from_utf8(&published)?)?.content,
        "原稿"
    );
    assert_eq!(engine.sync().await?.pushed, 1);
    assert!(store.list_dirty_note_ids()?.is_empty());
    assert!(cloud.get_bytes(&old_path).await?.is_none());
    Ok(())
}

#[tokio::test]
async fn typing_during_upload_remains_dirty_after_publication() -> Result<()> {
    let cloud = MockWebDav::default();
    let dir = TempDir::new()?;
    let store = NoteStore::open(dir.path())?;
    let mut note = store.create_note(None, "第一版")?;
    let engine = SyncEngine::new(&store, &cloud);
    engine.sync().await?;
    note.content = "第二版".into();
    let mut latest = store.update_note(&note, true)?;
    let writer = store.clone();
    *cloud.before_publish.lock().unwrap() = Some(Box::new(move || {
        latest.content = "第三版".into();
        writer.update_note(&latest, true)?;
        Ok(())
    }));
    assert!(engine.sync().await.is_err());
    assert_eq!(store.list_dirty_note_ids()?, vec![note.id.clone()]);
    assert_eq!(store.get_note(&note.id)?.unwrap().content, "第三版");
    engine.sync().await?;
    assert_eq!(store.get_note(&note.id)?.unwrap().content, "第三版");
    assert!(store.list_dirty_note_ids()?.is_empty());
    Ok(())
}

#[tokio::test]
async fn legacy_markdown_is_readable_and_corrupt_downloads_do_not_advance_sync() -> Result<()> {
    let cloud = MockWebDav::default();
    let dir = TempDir::new()?;
    let store = NoteStore::open(dir.path())?;
    let note = Note::new(None, "旧版便签", 1.0);
    let manifest = serde_json::json!({
        "version":1, "updated_at":note.updated_at, "folders":[], "attachments":[],
        "notes":{note.id.clone():{
            "id":note.id,"rev":note.rev,"content_hash":note.content_hash,"updated_at":note.updated_at,
            "deleted_at":null,"is_locked":false,"attachments":[]
        }}
    });
    let path = format!("notes/{}.md", note.id);
    cloud
        .put_bytes(
            MANIFEST_PATH,
            serde_json::to_vec(&manifest)?,
            "application/json",
            WriteCondition::Create,
        )
        .await?;
    let engine = SyncEngine::new(&store, &cloud);
    assert!(engine.sync().await.is_err());
    assert!(store.get_sync_meta("last_synced_at")?.is_none());
    let doc = to_markdown_document(&note)?;
    cloud
        .put_bytes(
            &path,
            doc.replace("旧版便签", "损坏内容").into_bytes(),
            "text/plain",
            WriteCondition::Create,
        )
        .await?;
    assert!(engine.sync().await.is_err());
    assert!(store.get_note(&note.id)?.is_none());
    cloud
        .put_bytes(
            &path,
            doc.into_bytes(),
            "text/plain",
            WriteCondition::Unconditional,
        )
        .await?;
    engine.sync().await?;
    assert_eq!(store.get_note(&note.id)?.unwrap().content, "旧版便签");
    Ok(())
}

#[tokio::test]
async fn missing_or_corrupt_attachment_aborts_sync_until_repaired() -> Result<()> {
    let cloud = MockWebDav::default();
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (left, right) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let (send, receive) = (
        SyncEngine::new(&left, &cloud),
        SyncEngine::new(&right, &cloud),
    );
    let bytes = b"image bytes";
    let hash = sha256_hex(bytes);
    let note = left.create_note(None, format!("![图片](attachment://{hash})"))?;
    assert!(send.sync().await.is_err());
    left.save_attachment(bytes, "image/png", None, None)?;
    send.sync().await?;
    let path = format!("attachments/{hash}.bin");
    cloud
        .put_bytes(
            &path,
            b"broken".to_vec(),
            "image/png",
            WriteCondition::Unconditional,
        )
        .await?;
    assert!(receive.sync().await.is_err());
    assert!(right.get_note(&note.id)?.is_none());
    cloud
        .put_bytes(
            &path,
            bytes.to_vec(),
            "image/png",
            WriteCondition::Unconditional,
        )
        .await?;
    assert_eq!(receive.sync().await?.attachments_downloaded, 1);
    assert_eq!(right.read_attachment(&hash)?.unwrap(), bytes);
    Ok(())
}

#[tokio::test]
async fn private_note_roundtrip_excludes_title_text_and_attachment_metadata() -> Result<()> {
    let cloud = MockWebDav::default();
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (left, right) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let (send, receive) = (
        SyncEngine::new(&left, &cloud),
        SyncEngine::new(&right, &cloud),
    );
    let hash = sha256_hex(b"private bytes");
    let plain = format!("绝密标题\n绝密正文\n![图片](attachment://{hash})");
    let note = left.create_note(None, &plain)?;
    left.lock_note(&note.id, "passphrase")?;
    send.sync().await?;
    for (path, (bytes, _)) in cloud.files.lock().unwrap().iter() {
        assert!(!path.contains(&hash));
        let doc = std::str::from_utf8(bytes)?;
        assert!(!doc.contains("绝密") && !doc.contains(&hash));
    }
    receive.sync().await?;
    assert_eq!(
        right.decrypt_locked_note_content(&note.id, "passphrase")?,
        plain
    );
    assert!(
        right
            .get_sync_base(&note.id)?
            .unwrap()
            .base_content
            .is_empty()
    );
    left.update_locked_note_content(&note.id, "passphrase", "改过的私密便签")?;
    send.sync().await?;
    receive.sync().await?;
    assert_eq!(
        right.decrypt_locked_note_content(&note.id, "passphrase")?,
        "改过的私密便签"
    );
    Ok(())
}

#[tokio::test]
async fn unverified_server_cannot_receive_note_content() -> Result<()> {
    let cloud = MockWebDav {
        reject_probe: true,
        ..Default::default()
    };
    let dir = TempDir::new()?;
    let store = NoteStore::open(dir.path())?;
    store.create_note(None, "本地草稿")?;
    let pending = store.list_dirty_note_ids()?;
    let engine = SyncEngine::new(&store, &cloud);
    assert!(
        engine
            .sync()
            .await
            .unwrap_err()
            .to_string()
            .contains("条件写入")
    );
    assert!(cloud.files.lock().unwrap().is_empty());
    assert_eq!(store.list_dirty_note_ids()?, pending);
    assert!(store.get_sync_meta("verified_write_scope")?.is_none());
    Ok(())
}

#[tokio::test]
async fn starter_notes_and_folders_only_appear_once_and_keep_edits_on_either_side() -> Result<()> {
    let cloud = MockWebDav::default();
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (left, right) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let starters = left.list_notes(&NoteFilter::default())?;
    assert_eq!(starters.len(), 3);
    let mut remote = left.get_note(&starters[0].id)?.unwrap();
    let mut local = right.get_note(&starters[1].id)?.unwrap();
    remote.content = "第一台设备修改了置顶便签".into();
    local.content = "第二台设备修改了自己的便签".into();
    left.update_note(&remote, true)?;
    right.update_note(&local, true)?;
    left.rename_folder(&remote.folder_id.clone().unwrap(), "重要")?;
    let (send, receive) = (
        SyncEngine::new(&left, &cloud),
        SyncEngine::new(&right, &cloud),
    );
    send.sync().await?;
    let report = receive.sync().await?;
    assert_eq!((report.pulled, report.pushed, report.conflicts), (1, 1, 0));
    send.sync().await?;
    for store in [&left, &right] {
        assert_eq!(store.list_notes(&NoteFilter::default())?.len(), 3);
        assert_eq!(store.list_folders()?.len(), 2);
        assert!(
            store
                .list_folders()?
                .iter()
                .any(|folder| folder.name == "重要")
        );
        assert_eq!(store.get_note(&remote.id)?.unwrap().content, remote.content);
        assert_eq!(store.get_note(&local.id)?.unwrap().content, local.content);
        assert!(store.list_dirty_note_ids()?.is_empty());
    }
    Ok(())
}

#[tokio::test]
async fn concurrent_starter_edits_are_both_kept_and_deleted_samples_do_not_reappear() -> Result<()>
{
    let cloud = MockWebDav::default();
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (left, right) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let starters = left.list_notes(&NoteFilter::default())?;
    let mut note = left.get_note(&starters[0].id)?.unwrap();
    let (send, receive) = (
        SyncEngine::new(&left, &cloud),
        SyncEngine::new(&right, &cloud),
    );
    note.content = "甲的修改".into();
    left.update_note(&note, true)?;
    note.content = "乙的修改".into();
    right.update_note(&note, true)?;
    send.sync().await?;
    left.purge_note(&starters[1].id)?;
    send.sync().await?;
    assert_eq!(receive.sync().await?.conflicts, 1);
    send.sync().await?;
    for store in [&left, &right] {
        assert!(store.get_note(&starters[1].id)?.is_none());
        let all = store.sync_snapshot()?;
        assert_eq!(all.notes.len(), 3);
        for text in ["甲的修改", "乙的修改"] {
            assert!(all.notes.values().any(|note| note.content.contains(text)));
        }
    }
    drop(right);
    let reopened = NoteStore::open(b.path())?;
    assert!(reopened.get_note(&starters[1].id)?.is_none());
    assert_eq!(reopened.list_notes(&NoteFilter::default())?.len(), 3);
    Ok(())
}

#[tokio::test]
async fn immutable_snapshots_concurrent_race_merges_without_lost_writes_and_idle_is_one_request()
-> Result<()> {
    let cloud = MockWebDav {
        mode: WriteMode::ImmutableSnapshots,
        ..Default::default()
    };
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (store_a, store_b) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);
    let eng_a = SyncEngine::new(&store_a, &cloud);
    let eng_b = SyncEngine::new(&store_b, &cloud);

    let shared = store_a.create_note(None, "# 共同笔记\n第一行\n第二行\n第三行\n")?;
    let note2 = store_a.create_note(None, "便签二原文")?;
    let note3 = store_a.create_note(None, "待验证删除与并发编辑")?;
    eng_a.sync().await?;
    eng_b.sync().await?;

    // Idle sync on ImmutableSnapshots must only do 1 list_dir and 0 get_bytes.
    *cloud.list_calls.lock().unwrap() = 0;
    *cloud.get_calls.lock().unwrap() = 0;
    let idle = eng_b.sync().await?;
    assert!(idle.skipped_no_change);
    assert_eq!(*cloud.list_calls.lock().unwrap(), 1);
    assert_eq!(*cloud.get_calls.lock().unwrap(), 0);

    // Snapshot the remote files BEFORE the simultaneous race so we can simulate
    // both devices reading M0 concurrently on a lockless server like Nutstore.
    let before_race_snap: Vec<(String, (Vec<u8>, String))> = cloud
        .files
        .lock()
        .unwrap()
        .iter()
        .filter(|(k, _)| k.starts_with(MANIFESTS_DIR))
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    assert_eq!(before_race_snap.len(), 1);

    // Device A edits shared line 1, creates a new note, and edits note3.
    let mut s_a = store_a.get_note(&shared.id)?.unwrap();
    s_a.content = "# 共同笔记\n第一行-A修改\n第二行\n第三行\n".into();
    store_a.update_note(&s_a, true)?;
    let only_a = store_a.create_note(None, "仅来自设备A")?;
    let mut n3_a = store_a.get_note(&note3.id)?.unwrap();
    n3_a.content = "设备A编辑了这条便签".into();
    store_a.update_note(&n3_a, true)?;
    eng_a.sync().await?;

    // Capture Device A's newly published snapshot, then restore M0 temporarily
    // so Device B syncs strictly against M0 (simulating exact simultaneous write).
    let snap_a: Vec<(String, (Vec<u8>, String))> = cloud
        .files
        .lock()
        .unwrap()
        .iter()
        .filter(|(k, _)| k.starts_with(MANIFESTS_DIR))
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    assert_eq!(snap_a.len(), 1);
    {
        let mut files = cloud.files.lock().unwrap();
        for (k, _) in &snap_a {
            files.remove(k);
        }
        for (k, v) in &before_race_snap {
            files.insert(k.clone(), v.clone());
        }
    }

    // Device B edits shared line 3, edits note2, and purges note3 concurrently.
    let mut s_b = store_b.get_note(&shared.id)?.unwrap();
    s_b.content = "# 共同笔记\n第一行\n第二行\n第三行-B修改\n".into();
    store_b.update_note(&s_b, true)?;
    let mut n2_b = store_b.get_note(&note2.id)?.unwrap();
    n2_b.content = "便签二-B修改".into();
    store_b.update_note(&n2_b, true)?;
    store_b.purge_note(&note3.id)?;
    eng_b.sync().await?;

    // Put Device A's snapshot back alongside Device B's snapshot (as Nutstore would
    // naturally hold both immutable files in manifests/ after a simultaneous write).
    {
        let mut files = cloud.files.lock().unwrap();
        for (k, v) in snap_a {
            files.insert(k, v);
        }
    }
    assert_eq!(cloud.list_dir(MANIFESTS_DIR).await?.len(), 2);

    // Next sync on Device A consolidates both snapshots cleanly with zero lost writes.
    let consolidated = eng_a.sync().await?;
    assert_eq!(consolidated.merged, 1);
    assert_eq!(cloud.list_dir(MANIFESTS_DIR).await?.len(), 1);

    // Device B pulls the consolidated snapshot.
    eng_b.sync().await?;

    for store in [&store_a, &store_b] {
        let merged = store.get_note(&shared.id)?.unwrap();
        assert!(
            merged.content.contains("第一行-A修改"),
            "{}",
            merged.content
        );
        assert!(
            merged.content.contains("第三行-B修改"),
            "{}",
            merged.content
        );
        assert_eq!(store.get_note(&note2.id)?.unwrap().content, "便签二-B修改");
        assert_eq!(store.get_note(&only_a.id)?.unwrap().content, "仅来自设备A");
        // Concurrent edit on note3 must beat stale purge so user work is not lost.
        assert_eq!(
            store.get_note(&note3.id)?.unwrap().content,
            "设备A编辑了这条便签"
        );
    }

    // Now simulate an overlapping same-line simultaneous race -> must keep both via conflict copy.
    let before_overlap: Vec<(String, (Vec<u8>, String))> = cloud
        .files
        .lock()
        .unwrap()
        .iter()
        .filter(|(k, _)| k.starts_with(MANIFESTS_DIR))
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    let mut ov_a = store_a.get_note(&note2.id)?.unwrap();
    ov_a.content = "同行冲突-A版本".into();
    store_a.update_note(&ov_a, true)?;
    eng_a.sync().await?;
    let snap_ov_a: Vec<(String, (Vec<u8>, String))> = cloud
        .files
        .lock()
        .unwrap()
        .iter()
        .filter(|(k, _)| k.starts_with(MANIFESTS_DIR))
        .map(|(k, v)| (k.clone(), v.clone()))
        .collect();
    {
        let mut files = cloud.files.lock().unwrap();
        for (k, _) in &snap_ov_a {
            files.remove(k);
        }
        for (k, v) in &before_overlap {
            files.insert(k.clone(), v.clone());
        }
    }
    let mut ov_b = store_b.get_note(&note2.id)?.unwrap();
    ov_b.content = "同行冲突-B版本".into();
    store_b.update_note(&ov_b, true)?;
    eng_b.sync().await?;
    {
        let mut files = cloud.files.lock().unwrap();
        for (k, v) in snap_ov_a {
            files.insert(k, v);
        }
    }
    assert_eq!(cloud.list_dir(MANIFESTS_DIR).await?.len(), 2);
    let overlap_res = eng_a.sync().await?;
    assert!(overlap_res.conflicts >= 1);
    eng_b.sync().await?;
    for store in [&store_a, &store_b] {
        let snap = store.sync_snapshot()?;
        assert!(
            snap.notes
                .values()
                .any(|n| n.content.contains("同行冲突-A版本"))
        );
        assert!(
            snap.notes
                .values()
                .any(|n| n.content.contains("同行冲突-B版本"))
        );
        assert!(
            snap.notes
                .values()
                .any(|n| n.title.contains("同步冲突副本"))
        );
    }
    Ok(())
}

#[tokio::test]
async fn immutable_snapshots_migrates_legacy_manifest_seamlessly() -> Result<()> {
    let cloud = MockWebDav {
        mode: WriteMode::ImmutableSnapshots,
        ..Default::default()
    };
    let (a, b) = (TempDir::new()?, TempDir::new()?);
    let (store_a, store_b) = (NoteStore::open(a.path())?, NoteStore::open(b.path())?);

    // Seed legacy v2 manifest.json at root (no manifests/ directory yet).
    let legacy_note = Note::new(None, "旧版同步便签", 1.0);
    let doc = to_markdown_document(&legacy_note)?;
    let oid = Uuid::now_v7();
    let note_path = format!("notes/{}-{oid}.md", legacy_note.id);
    cloud
        .put_bytes(
            &note_path,
            doc.as_bytes().to_vec(),
            "text/markdown",
            WriteCondition::Unconditional,
        )
        .await?;
    let mut legacy_manifest = SyncManifest {
        version: 2,
        updated_at: legacy_note.updated_at,
        ..Default::default()
    };
    legacy_manifest.notes.insert(
        legacy_note.id.clone(),
        ManifestNoteEntry {
            id: legacy_note.id.clone(),
            rev: legacy_note.rev,
            content_hash: legacy_note.content_hash.clone(),
            updated_at: legacy_note.updated_at,
            deleted_at: None,
            is_locked: false,
            attachments: vec![],
            object_id: Some(oid),
            document_hash: Some(sha256_hex(doc.as_bytes())),
            lineage: vec![],
        },
    );
    cloud
        .put_bytes(
            MANIFEST_PATH,
            serde_json::to_vec(&legacy_manifest)?,
            "application/json",
            WriteCondition::Unconditional,
        )
        .await?;

    // Device A connects in ImmutableSnapshots mode: pulls legacy note, adds a new note, publishes into manifests/.
    let eng_a = SyncEngine::new(&store_a, &cloud);
    eng_a.sync().await?;
    assert_eq!(
        store_a.get_note(&legacy_note.id)?.unwrap().content,
        "旧版同步便签"
    );
    assert_eq!(cloud.list_dir(MANIFESTS_DIR).await?.len(), 1);

    // Device B joins from manifests/ and sees the migrated legacy note cleanly.
    let eng_b = SyncEngine::new(&store_b, &cloud);
    eng_b.sync().await?;
    assert_eq!(
        store_b.get_note(&legacy_note.id)?.unwrap().content,
        "旧版同步便签"
    );
    Ok(())
}
