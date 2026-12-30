use std::collections::HashMap;
use std::ffi::{CStr, CString, c_char};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use anyhow::{Context, Result, anyhow};
use base64::{Engine as _, engine::general_purpose::STANDARD as B64};
use core_ai::{
    AiChatMessage, AiProfile, AiStreamChunk, AiWriteAction, ReasoningEffort, cosine_similarity,
    download_remote_image, embed_texts, fetch_page_title, ocr_image, stream_ai_write,
    stream_chat_events, transcribe_audio,
};
use core_crypto::{create_passphrase_verifier, verify_passphrase};
use core_domain::{NoteFilter, PaperStyle, SyncStatus, compute_line_diff, to_markdown_document};
use core_storage::{EmbeddingChunk, NoteStore};
use core_sync::{SyncConfig, SyncEngine, WebDavBackend};
use serde::Deserialize;
use serde_json::{Value, json};
use tokio::runtime::Runtime;
use tokio::sync::oneshot;

struct AppRuntime {
    store: NoteStore,
    rt: Runtime,
    streams: Mutex<HashMap<u64, oneshot::Sender<()>>>,
    next_stream_id: AtomicU64,
}

static RUNTIME: OnceLock<Mutex<Option<Arc<AppRuntime>>>> = OnceLock::new();

fn runtime_slot() -> &'static Mutex<Option<Arc<AppRuntime>>> {
    RUNTIME.get_or_init(|| Mutex::new(None))
}

fn current_runtime() -> Result<Arc<AppRuntime>> {
    runtime_slot()
        .lock()
        .map_err(|_| anyhow!("Runtime mutex poisoned"))?
        .clone()
        .ok_or_else(|| anyhow!("Core runtime not initialized"))
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{\"ok\":false,\"error\":\"null byte in json\"}").unwrap())
        .into_raw()
}

fn ok_json(val: Value) -> *mut c_char {
    to_c_string(json!({ "ok": true, "data": val }).to_string())
}

fn err_json(msg: impl std::fmt::Display) -> *mut c_char {
    to_c_string(json!({ "ok": false, "error": format!("{msg:#}") }).to_string())
}

fn read_c_str(ptr: *const c_char) -> Result<String> {
    if ptr.is_null() {
        return Ok(String::new());
    }
    let s = unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|e| anyhow!("Invalid UTF-8 from FFI: {e}"))?;
    Ok(s.to_string())
}

#[unsafe(no_mangle)]
pub extern "C" fn sn_init(data_dir: *const c_char) -> *mut c_char {
    match init_internal(data_dir) {
        Ok(val) => ok_json(val),
        Err(e) => err_json(e),
    }
}

fn init_internal(data_dir: *const c_char) -> Result<Value> {
    let dir = read_c_str(data_dir)?;
    let store = NoteStore::open(&dir)?;
    let rt = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(4)
        .enable_all()
        .build()?;
    let app = Arc::new(AppRuntime {
        store,
        rt,
        streams: Mutex::new(HashMap::new()),
        next_stream_id: AtomicU64::new(1),
    });
    let mut slot = runtime_slot()
        .lock()
        .map_err(|_| anyhow!("Runtime mutex poisoned"))?;
    *slot = Some(app);
    Ok(json!({ "ready": true, "data_dir": dir }))
}

#[unsafe(no_mangle)]
pub extern "C" fn sn_call(method: *const c_char, payload_json: *const c_char) -> *mut c_char {
    let res = (|| -> Result<Value> {
        let method_name = read_c_str(method)?;
        let raw_payload = read_c_str(payload_json)?;
        let payload: Value = if raw_payload.trim().is_empty() {
            Value::Null
        } else {
            serde_json::from_str(&raw_payload)?
        };
        let app = current_runtime()?;
        dispatch_call(&app, &method_name, payload)
    })();

    match res {
        Ok(v) => ok_json(v),
        Err(e) => err_json(e),
    }
}

pub type StreamCallback = extern "C" fn(*mut c_char);

#[unsafe(no_mangle)]
pub extern "C" fn sn_stream_start(
    method: *const c_char,
    payload_json: *const c_char,
    cb: StreamCallback,
) -> u64 {
    let setup = (|| -> Result<(Arc<AppRuntime>, String, Value)> {
        let method_name = read_c_str(method)?;
        let raw_payload = read_c_str(payload_json)?;
        let payload: Value = if raw_payload.trim().is_empty() {
            Value::Null
        } else {
            serde_json::from_str(&raw_payload)?
        };
        let app = current_runtime()?;
        Ok((app, method_name, payload))
    })();

    let (app, method_name, payload) = match setup {
        Ok(v) => v,
        Err(e) => {
            emit_event(cb, json!({ "type": "error", "message": e.to_string() }));
            return 0;
        }
    };

    let stream_id = app.next_stream_id.fetch_add(1, Ordering::Relaxed);
    let app_clone = Arc::clone(&app);
    let (cancel_tx, cancel_rx) = oneshot::channel();
    let Ok(mut streams) = app.streams.lock() else {
        emit_event(cb, json!({"type":"error","message":"无法启动 AI 任务"}));
        return 0;
    };
    streams.insert(stream_id, cancel_tx);
    drop(streams);
    app.rt.spawn(async move {
        let terminal = tokio::select! {
            biased;
            _ = cancel_rx => json!({"type":"cancelled"}),
            result = run_stream(&method_name, payload, cb) => match result {
                Ok(event) => event,
                Err(e) => json!({"type":"error","message":e.to_string()}),
            }
        };
        if let Ok(mut map) = app_clone.streams.lock() {
            map.remove(&stream_id);
        }
        emit_event(cb, terminal);
    });
    stream_id
}

#[unsafe(no_mangle)]
pub extern "C" fn sn_stream_cancel(stream_id: u64) {
    if let Ok(app) = current_runtime() {
        if let Ok(mut map) = app.streams.lock() {
            if let Some(h) = map.remove(&stream_id) {
                let _ = h.send(());
            }
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn sn_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

fn emit_event(cb: StreamCallback, payload: Value) {
    cb(to_c_string(payload.to_string()));
}

fn dispatch_call(app: &AppRuntime, method: &str, p: Value) -> Result<Value> {
    let store = &app.store;
    match method {
        "stats.counts" => {
            let (all, starred, locked, trash) = store.count_stats()?;
            Ok(json!({
                "all": all,
                "starred": starred,
                "locked": locked,
                "trash": trash,
            }))
        }
        "folders.list" => Ok(serde_json::to_value(store.list_folders()?)?),
        "folders.create" => {
            let name = req_str(&p, "name")?;
            Ok(serde_json::to_value(store.create_folder(name)?)?)
        }
        "folders.rename" => {
            let id = req_str(&p, "id")?;
            let name = req_str(&p, "name")?;
            store.rename_folder(&id, &name)?;
            Ok(json!({ "ok": true }))
        }
        "folders.delete" => {
            let id = req_str(&p, "id")?;
            store.delete_folder(&id)?;
            Ok(json!({ "ok": true }))
        }
        "notes.list" => {
            let filter: NoteFilter = if p.is_null() {
                NoteFilter::default()
            } else {
                serde_json::from_value(p)?
            };
            Ok(serde_json::to_value(store.list_notes(&filter)?)?)
        }
        "notes.get" => {
            let id = req_str(&p, "id")?;
            Ok(serde_json::to_value(store.get_note(&id)?)?)
        }
        "notes.export" => {
            let ids = serde_json::from_value(p["ids"].clone())?;
            let notes = store.export_notes(p["folder_id"].as_str(), ids)?;
            Ok(Value::Array(notes))
        }
        "notes.transfer_keys" => Ok(serde_json::to_value(store.transfer_keys()?)?),
        "notes.import" => {
            let mut payload = p;
            let notes = serde_json::from_value(payload["notes"].take())?;
            Ok(json!({"imported": store.import_notes(notes)?}))
        }
        "notes.create" => {
            let folder_id = p
                .get("folder_id")
                .and_then(|v| v.as_str())
                .map(|s| s.to_string());
            let content = p
                .get("content")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let note = store.create_note(folder_id, content)?;
            Ok(serde_json::to_value(note)?)
        }
        "notes.apply_ai_edit" => {
            let note = store.apply_ai_edit(
                &req_str(&p, "id")?,
                p["rev"].as_i64().context("缺少版本号")?,
                &req_str(&p, "original")?,
                &req_str(&p, "content")?,
            )?;
            Ok(serde_json::to_value(note)?)
        }
        "notes.update" => {
            let id = req_str(&p, "id")?;
            let mut note = store
                .get_note(&id)?
                .ok_or_else(|| anyhow!("Note not found: {id}"))?;
            let mut content_changed = false;
            let mut folder_changed = false;
            if let Some(content) = p.get("content").and_then(|v| v.as_str()) {
                anyhow::ensure!(!note.is_locked, "请先解密私密便签");
                if note.content != content {
                    note.content = content.to_string();
                    content_changed = true;
                }
            }
            if let Some(folder_val) = p.get("folder_id") {
                note.folder_id = folder_val.as_str().map(|s| s.to_string());
                folder_changed = true;
            }
            if let Some(style) = p.get("paper_style").and_then(|v| v.as_str()) {
                note.paper_style = PaperStyle::parse(style);
            }
            if let Some(pinned) = p.get("is_pinned").and_then(|v| v.as_bool()) {
                note.is_pinned = pinned;
            }
            if let Some(starred) = p.get("is_starred").and_then(|v| v.as_bool()) {
                note.is_starred = starred;
            }
            let updated = store.update_note_with_options(
                &note,
                true,
                content_changed || folder_changed,
                content_changed,
            )?;
            Ok(serde_json::to_value(updated)?)
        }
        "notes.reorder" => {
            let ids: Vec<String> = serde_json::from_value(
                p.get("ids")
                    .cloned()
                    .ok_or_else(|| anyhow!("Missing ids"))?,
            )?;
            store.reorder_notes(&ids)?;
            Ok(json!({ "ok": true }))
        }
        "notes.soft_delete" => {
            let id = req_str(&p, "id")?;
            store.soft_delete_note(&id)?;
            Ok(json!({ "ok": true }))
        }
        "notes.restore" => {
            let id = req_str(&p, "id")?;
            store.restore_note(&id)?;
            Ok(json!({ "ok": true }))
        }
        "notes.purge" => {
            let id = req_str(&p, "id")?;
            store.purge_note(&id)?;
            Ok(json!({ "ok": true }))
        }
        "notes.search" => {
            let query = req_str(&p, "query")?;
            let limit = p.get("limit").and_then(|v| v.as_u64()).unwrap_or(40) as usize;
            let folder_id = p.get("folder_id").and_then(|v| v.as_str());
            let starred = p
                .get("starred_only")
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            Ok(serde_json::to_value(
                store.search_in_scope(&query, limit, folder_id, starred)?,
            )?)
        }
        "tags.list" => Ok(serde_json::to_value(store.list_tags()?)?),
        "notes.backlinks" => {
            let title = req_str(&p, "title")?;
            Ok(serde_json::to_value(store.get_backlinks(&title)?)?)
        }
        "todos.list" => Ok(serde_json::to_value(store.list_todos()?)?),
        "todos.toggle" => {
            let note_id = req_str(&p, "note_id")?;
            let line_index =
                p.get("line_index")
                    .and_then(|v| v.as_u64())
                    .ok_or_else(|| anyhow!("Missing line_index"))? as usize;
            let checked = p
                .get("checked")
                .and_then(|v| v.as_bool())
                .ok_or_else(|| anyhow!("Missing checked"))?;
            Ok(serde_json::to_value(
                store.toggle_todo_item(&note_id, line_index, checked)?,
            )?)
        }
        "notes.dates" => {
            let year = p
                .get("year")
                .and_then(|v| v.as_i64())
                .ok_or_else(|| anyhow!("Missing year"))? as i32;
            let month = p
                .get("month")
                .and_then(|v| v.as_u64())
                .ok_or_else(|| anyhow!("Missing month"))? as u32;
            Ok(serde_json::to_value(store.list_note_dates(year, month)?)?)
        }
        "notes.batch_update" => {
            let ids: Vec<String> = serde_json::from_value(
                p.get("ids")
                    .cloned()
                    .ok_or_else(|| anyhow!("Missing ids"))?,
            )?;
            let folder_id = if p.get("update_folder").and_then(|v| v.as_bool()) == Some(true) {
                Some(
                    p.get("folder_id")
                        .and_then(|v| v.as_str())
                        .map(str::to_string),
                )
            } else {
                None
            };
            let is_pinned = p.get("is_pinned").and_then(|v| v.as_bool());
            let is_starred = p.get("is_starred").and_then(|v| v.as_bool());
            let soft_delete = p
                .get("soft_delete")
                .and_then(|v| v.as_bool())
                .unwrap_or(false);
            let updated =
                store.batch_update_notes(&ids, folder_id, is_pinned, is_starred, soft_delete)?;
            Ok(json!({ "updated": updated }))
        }
        "notes.merge" => {
            let ids: Vec<String> = serde_json::from_value(
                p.get("ids")
                    .cloned()
                    .ok_or_else(|| anyhow!("Missing ids"))?,
            )?;
            let folder_id = p
                .get("folder_id")
                .and_then(|v| v.as_str())
                .map(str::to_string);
            Ok(serde_json::to_value(store.merge_notes(&ids, folder_id)?)?)
        }
        "backups.dir" => {
            let dir = store.backups_dir()?;
            Ok(json!({ "path": dir.to_string_lossy() }))
        }
        "web.fetch_title" => {
            let url = req_str(&p, "url")?;
            let title = app.rt.block_on(fetch_page_title(&url))?;
            Ok(json!({ "title": title }))
        }
        "attachments.download_remote" => {
            let url = req_str(&p, "url")?;
            let (bytes, mime) = app.rt.block_on(download_remote_image(&url))?;
            let meta = store.save_attachment(&bytes, &mime, None, None)?;
            let path = store.attachment_path(&meta.sha256);
            Ok(json!({
                "meta": meta,
                "path": path.to_string_lossy(),
            }))
        }
        "ai.ocr_image" => {
            let profile: AiProfile =
                serde_json::from_value(p["profile"].clone()).context("请先配置 AI 接口")?;
            let image_base64 = req_str(&p, "image_base64")?;
            let text = app.rt.block_on(ocr_image(&profile, &image_base64))?;
            Ok(json!({ "text": text }))
        }
        "ai.transcribe_audio" => {
            let profile: AiProfile =
                serde_json::from_value(p["profile"].clone()).context("请先配置 AI 接口")?;
            let b64 = req_str(&p, "audio_base64")?;
            let filename = p
                .get("filename")
                .and_then(|v| v.as_str())
                .unwrap_or("voice.m4a");
            let model_override = p.get("model").and_then(|v| v.as_str());
            let bytes = B64.decode(b64.trim())?;
            let text =
                app.rt
                    .block_on(transcribe_audio(&profile, &bytes, filename, model_override))?;
            Ok(json!({ "text": text }))
        }
        "ai.retrieve_notes" => {
            let query = req_str(&p, "query")?;
            let limit = p.get("limit").and_then(|v| v.as_u64()).unwrap_or(5) as usize;
            let profile: Option<AiProfile> = p
                .get("profile")
                .and_then(|v| serde_json::from_value(v.clone()).ok());
            Ok(retrieve_notes_for_rag(
                app,
                &query,
                limit.clamp(1, 12),
                profile.as_ref(),
            )?)
        }
        "notes.versions" => {
            let id = req_str(&p, "id")?;
            Ok(serde_json::to_value(store.list_versions(&id)?)?)
        }
        "notes.restore_version" => {
            let note_id = req_str(&p, "note_id")?;
            let version_id = req_str(&p, "version_id")?;
            let restored = store.restore_version(&note_id, &version_id)?;
            Ok(serde_json::to_value(restored)?)
        }
        "notes.diff" => {
            let old_text = req_str(&p, "old_text")?;
            let new_text = req_str(&p, "new_text")?;
            Ok(serde_json::to_value(compute_line_diff(
                &old_text, &new_text,
            ))?)
        }
        "notes.export_markdown" => {
            let id = req_str(&p, "id")?;
            let note = store
                .get_note(&id)?
                .ok_or_else(|| anyhow!("Note not found"))?;
            Ok(json!({ "markdown": to_markdown_document(&note)?, "content": note.content }))
        }
        "vault.has_passphrase" => {
            let has = store.get_setting("vault_verifier")?.is_some();
            Ok(json!({ "configured": has }))
        }
        "vault.change_passphrase" => {
            store.change_passphrase(&req_str(&p, "old")?, &req_str(&p, "new")?)?;
            Ok(json!({"configured":true}))
        }
        "vault.set_passphrase" => {
            anyhow::ensure!(
                store.get_setting("vault_verifier")?.is_none(),
                "已有密码，请使用修改密码"
            );
            let pass = req_str(&p, "passphrase")?;
            let verifier = create_passphrase_verifier(&pass).map_err(|e| anyhow!(e.to_string()))?;
            store.set_setting("vault_verifier", &verifier)?;
            Ok(json!({ "configured": true }))
        }
        "vault.verify_passphrase" => {
            let pass = req_str(&p, "passphrase")?;
            let valid = match store.get_setting("vault_verifier")? {
                Some(v) => verify_passphrase(&pass, &v),
                None => false,
            };
            Ok(json!({ "valid": valid }))
        }
        "notes.lock" => {
            let id = req_str(&p, "id")?;
            let pass = req_str(&p, "passphrase")?;
            let note = store.lock_note(&id, &pass)?;
            Ok(serde_json::to_value(note)?)
        }
        "notes.decrypt" => {
            let id = req_str(&p, "id")?;
            let pass = req_str(&p, "passphrase")?;
            let content = store.decrypt_locked_note_content(&id, &pass)?;
            Ok(json!({ "content": content }))
        }
        "notes.unlock_permanently" => {
            let id = req_str(&p, "id")?;
            let pass = req_str(&p, "passphrase")?;
            let note = store.unlock_note_permanently(&id, &pass)?;
            Ok(serde_json::to_value(note)?)
        }
        "notes.update_locked" => {
            let id = req_str(&p, "id")?;
            let pass = req_str(&p, "passphrase")?;
            let content = req_str(&p, "content")?;
            let note = store.update_locked_note_content(&id, &pass, &content)?;
            Ok(serde_json::to_value(note)?)
        }
        "attachments.save_base64" => {
            let b64 = req_str(&p, "base64")?;
            let mime = p
                .get("mime_type")
                .and_then(|v| v.as_str())
                .unwrap_or("image/png");
            let width = p.get("width").and_then(|v| v.as_u64()).map(|v| v as u32);
            let height = p.get("height").and_then(|v| v.as_u64()).map(|v| v as u32);
            let bytes = B64.decode(b64.trim())?;
            let meta = store.save_attachment(&bytes, mime, width, height)?;
            let path = store.attachment_path(&meta.sha256);
            Ok(json!({
                "meta": meta,
                "path": path.to_string_lossy(),
            }))
        }
        "attachments.path" => {
            let hash = req_str(&p, "sha256")?;
            let path = store.attachment_path(&hash);
            Ok(json!({
                "exists": path.exists(),
                "path": path.to_string_lossy(),
            }))
        }
        "settings.get" => {
            let key = req_str(&p, "key")?;
            Ok(json!({ "value": store.get_setting(&key)? }))
        }
        "settings.set" => {
            let key = req_str(&p, "key")?;
            let value = req_str(&p, "value")?;
            store.set_setting(&key, &value)?;
            Ok(json!({ "ok": true }))
        }
        "ai.model_catalog" => {
            let profile: AiProfile = serde_json::from_value(p)?;
            Ok(json!(
                app.rt
                    .block_on(core_ai::provider::model_catalog(&profile))?
            ))
        }
        "ai.list_models" => {
            let profile: AiProfile = serde_json::from_value(p)?;
            Ok(json!(app.rt.block_on(core_ai::list_models(&profile))?))
        }
        "sync.test_connection" => {
            let cfg: SyncConfig = serde_json::from_value(p)?;
            let backend = WebDavBackend::new(&cfg.server_url, cfg.username, cfg.password)?;
            let engine = SyncEngine::new(store, &backend);
            let msg = app.rt.block_on(engine.test_connection())?;
            Ok(json!({ "message": msg }))
        }
        "sync.run" => {
            let cfg: SyncConfig = serde_json::from_value(p)?;
            anyhow::ensure!(cfg.enabled, "同步已关闭");
            if cfg.username.trim().is_empty() || cfg.password.trim().is_empty() {
                return Err(anyhow!("请填写 WebDAV 用户名与应用专用密码"));
            }
            let backend = WebDavBackend::new(&cfg.server_url, cfg.username, cfg.password)?;
            let engine = SyncEngine::new(store, &backend);
            let report = app.rt.block_on(engine.sync())?;
            Ok(serde_json::to_value(report)?)
        }
        "sync.status" => {
            let pending = store.list_dirty_note_ids()?.len() as i64;
            let mut status = SyncStatus {
                is_syncing: false,
                last_synced_at: None,
                pending_changes: pending,
                last_error: None,
                remote_note_count: 0,
                conflict_count: 0,
            };
            if let (Some(url), Some(username)) = (p["server_url"].as_str(), p["username"].as_str())
                && let Ok(scope) = WebDavBackend::scope_for(url, username)
                && store.get_sync_meta("scope_v2")?.as_ref() == Some(&scope)
            {
                status.last_synced_at = store
                    .get_sync_meta("last_synced_at")?
                    .and_then(|s| chrono::DateTime::parse_from_rfc3339(&s).ok())
                    .map(|d| d.with_timezone(&chrono::Utc));
                status.remote_note_count = store
                    .get_sync_meta("remote_note_count")?
                    .and_then(|s| s.parse().ok())
                    .unwrap_or_default();
                status.conflict_count = store
                    .get_sync_meta("conflict_count")?
                    .and_then(|s| s.parse().ok())
                    .unwrap_or_default();
            }
            Ok(serde_json::to_value(status)?)
        }
        _ => Err(anyhow!("Unknown FFI method: {method}")),
    }
}

async fn run_stream(method: &str, mut p: Value, cb: StreamCallback) -> Result<Value> {
    let mut profile: AiProfile =
        serde_json::from_value(p["profile"].take()).context("请先配置 AI 接口")?;
    if let Some(ws) = p.get("web_search").and_then(Value::as_bool) {
        profile.web_search = ws;
    }
    if let Some(effort_val) = p.get("reasoning_effort")
        && let Ok(effort) = serde_json::from_value::<ReasoningEffort>(effort_val.clone())
    {
        profile.reasoning_effort = effort;
    }
    match method {
        "ai.stream_write" => {
            profile.web_search = false;
            #[derive(Deserialize)]
            struct WritePayload {
                action: AiWriteAction,
                selected_text: String,
            }
            let wp: WritePayload = serde_json::from_value(p)?;
            let emit = |delta: &str| emit_event(cb, json!({"type":"delta","text":delta}));
            let full = stream_ai_write(&profile, &wp.action, &wp.selected_text, emit).await?;
            Ok(json!({"type":"done","full_text":full}))
        }
        "ai.stream_chat" => {
            let messages: Vec<AiChatMessage> = serde_json::from_value(
                p.get("messages")
                    .cloned()
                    .ok_or_else(|| anyhow!("Missing messages"))?,
            )?;
            let res = stream_chat_events(&profile, &messages, |chunk| match chunk {
                AiStreamChunk::Status(text) => {
                    emit_event(cb, json!({"type": "status", "text": text}));
                }
                AiStreamChunk::Thinking(text) => {
                    emit_event(cb, json!({"type": "thinking", "text": text}));
                }
                AiStreamChunk::Text(text) => {
                    emit_event(cb, json!({"type": "delta", "text": text}));
                }
                AiStreamChunk::Sources(sources) => {
                    emit_event(cb, json!({"type": "sources", "sources": sources}));
                }
            })
            .await?;
            Ok(json!({
                "type": "done",
                "full_text": res.text,
                "thinking": res.thinking,
                "sources": res.sources,
            }))
        }
        _ => Err(anyhow!("Unknown stream method: {method}")),
    }
}

fn retrieve_notes_for_rag(
    app: &AppRuntime,
    query: &str,
    limit: usize,
    profile: Option<&AiProfile>,
) -> Result<Value> {
    let store = &app.store;
    let q = query.trim();
    if q.is_empty() {
        return Ok(json!([]));
    }
    let mut scores: HashMap<String, f64> = HashMap::new();
    for hit in store.search_notes(q, limit * 4)? {
        scores
            .entry(hit.note.id.clone())
            .and_modify(|s| *s = s.max(hit.score))
            .or_insert(hit.score);
    }
    // Recall fallback for multi-clause questions: search shorter keywords extracted from query.
    if scores.len() < limit {
        for piece in q
            .split(|c: char| {
                c.is_whitespace()
                    || matches!(
                        c,
                        '，' | '。'
                            | '？'
                            | '！'
                            | '、'
                            | ','
                            | '.'
                            | '?'
                            | '!'
                            | ';'
                            | '；'
                            | ':'
                            | '：'
                    )
            })
            .filter(|s| s.chars().count() >= 2)
            .take(6)
        {
            for hit in store.search_notes(piece, limit * 2)? {
                scores
                    .entry(hit.note.id.clone())
                    .and_modify(|s| *s += hit.score * 0.6)
                    .or_insert(hit.score * 0.6);
            }
        }
    }

    // Optional vector reranking when an embedding model is configured.
    if let Some(prof) = profile
        && !prof.embedding_model.trim().is_empty()
    {
        let model_id = prof.embedding_model.trim().to_string();
        let plain_notes = store.list_plain_notes(80)?;
        let cached = store.load_all_embeddings(&model_id).unwrap_or_default();
        let mut cached_map: HashMap<String, EmbeddingChunk> =
            cached.into_iter().map(|c| (c.note_id.clone(), c)).collect();
        let mut stale = Vec::new();
        for note in &plain_notes {
            let needs = cached_map
                .get(&note.id)
                .is_none_or(|c| c.content_hash != note.content_hash);
            if needs && !note.content.trim().is_empty() {
                stale.push(note);
            }
        }
        if !stale.is_empty() {
            let batch: Vec<_> = stale.into_iter().take(24).collect();
            let inputs: Vec<String> = batch
                .iter()
                .map(|n| n.content.chars().take(1200).collect())
                .collect();
            if let Ok(vectors) = app.rt.block_on(embed_texts(prof, &inputs)) {
                for (note, vec) in batch.into_iter().zip(vectors.into_iter()) {
                    let chunk = EmbeddingChunk {
                        chunk_id: format!("{}:0", note.id),
                        note_id: note.id.clone(),
                        chunk_index: 0,
                        chunk_text: note.excerpt.clone(),
                        content_hash: note.content_hash.clone(),
                        model_id: model_id.clone(),
                        dims: vec.len(),
                        vector: vec,
                    };
                    let _ = store.replace_note_embeddings(&note.id, std::slice::from_ref(&chunk));
                    cached_map.insert(note.id.clone(), chunk);
                }
            }
        }
        if !cached_map.is_empty()
            && let Ok(q_vecs) = app.rt.block_on(embed_texts(prof, &[q.to_string()]))
            && let Some(q_vec) = q_vecs.first()
        {
            for (note_id, chunk) in &cached_map {
                let sim = cosine_similarity(q_vec, &chunk.vector) as f64;
                if sim > 0.25 {
                    scores
                        .entry(note_id.clone())
                        .and_modify(|s| *s += sim * 100.0)
                        .or_insert(sim * 100.0);
                }
            }
        }
    }

    // If still empty (e.g. generic summary question like "总结我最近记录了什么"), include latest notes.
    if scores.is_empty() {
        for (idx, note) in store.list_plain_notes(limit)?.into_iter().enumerate() {
            scores.insert(note.id, (limit - idx) as f64);
        }
    }

    let mut ranked: Vec<(String, f64)> = scores.into_iter().collect();
    ranked.sort_by(|a, b| b.1.total_cmp(&a.1));
    let mut results = Vec::new();
    for (id, score) in ranked.into_iter().take(limit) {
        if let Ok(Some(note)) = store.get_note(&id)
            && !note.is_locked
            && note.deleted_at.is_none()
        {
            results.push(json!({
                "id": note.id,
                "title": note.title,
                "excerpt": note.excerpt,
                "content": note.content,
                "score": score,
                "updated_at": note.updated_at.to_rfc3339(),
            }));
        }
    }
    Ok(Value::Array(results))
}

fn req_str(v: &Value, key: &str) -> Result<String> {
    v.get(key)
        .and_then(|x| x.as_str())
        .map(|s| s.to_string())
        .ok_or_else(|| anyhow!("Missing required string field: {key}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn ffi_init_and_crud_roundtrip() {
        let dir = TempDir::new().unwrap();
        let c_dir = CString::new(dir.path().to_str().unwrap()).unwrap();
        let init_res = sn_init(c_dir.as_ptr());
        let init_str = unsafe { CStr::from_ptr(init_res) }
            .to_str()
            .unwrap()
            .to_string();
        sn_free_string(init_res);
        assert!(init_str.contains("\"ok\":true"));

        let m = CString::new("notes.list").unwrap();
        let p = CString::new("{}").unwrap();
        let res = sn_call(m.as_ptr(), p.as_ptr());
        let res_str = unsafe { CStr::from_ptr(res) }.to_str().unwrap().to_string();
        sn_free_string(res);
        assert!(res_str.contains("欢迎使用锤子便签"));
    }
}
