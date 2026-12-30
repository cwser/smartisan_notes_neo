use std::time::Duration;

use anyhow::{Context, Result, anyhow, ensure};
use async_trait::async_trait;
use reqwest::{Client, Method, StatusCode};
use url::Url;
use uuid::Uuid;

use crate::backend::{RemoteObject, SyncBackend, WriteCondition, WriteMode};

const LOCK_DIR: &str = "neo-manifest-write-lock/";

pub struct WebDavBackend {
    client: Client,
    base_url: Url,
    username: String,
    password: String,
}

impl WebDavBackend {
    pub fn new(
        base_url: &str,
        username: impl Into<String>,
        password: impl Into<String>,
    ) -> Result<Self> {
        let parsed = Self::parse_url(base_url)?;
        let client = Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .user_agent("SmartisanNotesNeo/1.0")
            .timeout(Duration::from_secs(30))
            .connect_timeout(Duration::from_secs(12))
            .build()?;
        Ok(Self {
            client,
            base_url: parsed,
            username: username.into(),
            password: password.into(),
        })
    }

    fn parse_url(base_url: &str) -> Result<Url> {
        let mut normalized = base_url.trim().to_string();
        if !normalized.ends_with('/') {
            normalized.push('/');
        }
        let parsed = Url::parse(&normalized).context("请输入完整的 WebDAV 目录地址")?;
        let local = matches!(parsed.host_str(), Some("localhost" | "127.0.0.1" | "[::1]"));
        ensure!(
            parsed.scheme() == "https" || (local && parsed.scheme() == "http"),
            "请使用 HTTPS WebDAV 地址，避免明文发送 WebDAV 凭据"
        );
        ensure!(
            parsed.username().is_empty()
                && parsed.password().is_none()
                && parsed.query().is_none()
                && parsed.fragment().is_none(),
            "请使用不包含用户名、密码或查询参数的 WebDAV 目录地址"
        );
        Ok(parsed)
    }

    pub fn scope_for(base_url: &str, username: &str) -> Result<String> {
        Ok(scope_key(&Self::parse_url(base_url)?, username))
    }

    fn resolve(&self, rel_path: &str) -> Result<Url> {
        let url = self
            .base_url
            .join(rel_path)
            .context("Failed to resolve WebDAV path")?;
        ensure!(
            url.as_str().starts_with(self.base_url.as_str())
                && url.query().is_none()
                && url.fragment().is_none(),
            "WebDAV 路径超出指定目录"
        );
        Ok(url)
    }

    async fn send_with_retry<F>(&self, mut build: F) -> Result<reqwest::Response>
    where
        F: FnMut() -> reqwest::RequestBuilder,
    {
        let mut attempt = 0u32;
        loop {
            let resp = build()
                .basic_auth(&self.username, Some(&self.password))
                .send()
                .await
                .map_err(|e| {
                    if e.is_timeout() {
                        anyhow!("WebDAV 连接超时，请检查网络及服务器地址")
                    } else if e.is_connect() {
                        anyhow!("无法连接 WebDAV，请检查域名、端口、HTTPS 证书和本地网络权限")
                    } else {
                        anyhow!("WebDAV 请求失败：{}", e.without_url())
                    }
                })?;
            let status = resp.status();
            if (status == StatusCode::TOO_MANY_REQUESTS
                || status == StatusCode::SERVICE_UNAVAILABLE)
                && attempt < 4
            {
                let wait_secs = resp
                    .headers()
                    .get("retry-after")
                    .and_then(|v| v.to_str().ok())
                    .and_then(|s| s.parse::<u64>().ok())
                    .unwrap_or(1u64 << attempt);
                if wait_secs > 20 {
                    return Err(anyhow!(
                        "WebDAV 请求过多或服务繁忙，请在 {wait_secs} 秒后再试"
                    ));
                }
                drop(resp);
                tokio::time::sleep(Duration::from_secs(wait_secs)).await;
                attempt += 1;
                continue;
            }
            match status {
                StatusCode::UNAUTHORIZED => {
                    return Err(anyhow!("认证失败（401），请检查用户名和应用专用密码"));
                }
                StatusCode::FORBIDDEN => {
                    return Err(anyhow!(
                        "访问被拒绝（403），请检查目录权限、可用空间和请求限额"
                    ));
                }
                StatusCode::INSUFFICIENT_STORAGE => {
                    return Err(anyhow!("WebDAV 空间不足（507），请先释放空间"));
                }
                StatusCode::LOCKED => return Err(anyhow!("WebDAV 文件已锁定（423），请稍后再试")),
                StatusCode::TOO_MANY_REQUESTS | StatusCode::SERVICE_UNAVAILABLE => {
                    return Err(anyhow!("WebDAV 请求过多或服务繁忙，请稍后再试"));
                }
                code if code.is_redirection() => {
                    return Err(anyhow!(
                        "服务器返回重定向，请直接填写最终的 WebDAV 目录地址"
                    ));
                }
                _ => return Ok(resp),
            }
        }
    }

    async fn directory_status(&self) -> Result<StatusCode> {
        let propfind = Method::from_bytes(b"PROPFIND")?;
        let response = self
            .send_with_retry(|| {
                self.client
                    .request(propfind.clone(), self.base_url.clone())
                    .header("Depth", "0")
            })
            .await?;
        Ok(response.status())
    }

    async fn create_collection(&self, rel_dir: &str) -> Result<StatusCode> {
        let url = self.resolve(rel_dir)?;
        let mkcol = Method::from_bytes(b"MKCOL")?;
        let resp = self
            .send_with_retry(|| self.client.request(mkcol.clone(), url.clone()))
            .await?;
        Ok(resp.status())
    }

    async fn mkcol(&self, rel_dir: &str) -> Result<()> {
        let st = self.create_collection(rel_dir).await?;
        if st.is_success() || st == StatusCode::METHOD_NOT_ALLOWED {
            Ok(())
        } else if st == StatusCode::CONFLICT {
            Err(anyhow!(
                "无法创建同步目录，请先确认上级 WebDAV 目录存在且有写入权限"
            ))
        } else {
            Err(anyhow!("无法创建 WebDAV 目录（HTTP {st}）"))
        }
    }

    async fn verify_conditions(&self, path: &str) -> Result<WriteMode> {
        let probe = self
            .get_versioned(path)
            .await?
            .context("无法读取 WebDAV 测试文件")?;
        ensure!(
            probe.bytes == path.as_bytes(),
            "WebDAV 读写校验失败，请检查目录地址"
        );
        let Some(tag) = probe.etag.as_deref().filter(|v| is_strong_tag(v)) else {
            return self
                .verify_exclusion()
                .await
                .context("服务器未提供强 ETag，也未通过目录互斥校验");
        };
        let accepted = self
            .put(
                path,
                vec![2],
                "application/octet-stream",
                WriteCondition::Match(tag),
            )
            .await?;
        ensure!(
            accepted.status().is_success(),
            "服务器拒绝按 ETag 更新文件（HTTP {}），请检查 WebDAV 服务",
            accepted.status()
        );
        for condition in [WriteCondition::Create, WriteCondition::Match(tag)] {
            let response = self
                .put(path, vec![1], "application/octet-stream", condition)
                .await?;
            let status = response.status();
            if status.is_success() {
                return self
                    .verify_exclusion()
                    .await
                    .context("服务器忽略条件写入，且未通过目录互斥校验");
            }
            ensure!(
                status == StatusCode::PRECONDITION_FAILED,
                "条件写入校验失败（HTTP {status}）"
            );
        }
        Ok(WriteMode::Conditional)
    }

    async fn verify_exclusion(&self) -> Result<WriteMode> {
        let probe = format!("sync-check-{}/", Uuid::new_v4());
        let status = self.create_collection(&probe).await?;
        ensure!(
            status == StatusCode::CREATED,
            "无法创建互斥测试目录（HTTP {status}）"
        );
        let duplicate = self.create_collection(&probe).await;
        self.delete(&probe).await.context("无法清理互斥测试目录")?;
        let status = duplicate?;
        ensure!(
            matches!(
                status,
                StatusCode::METHOD_NOT_ALLOWED | StatusCode::CONFLICT
            ),
            "服务器允许重复创建同名目录（HTTP {status}），已停止以免覆盖便签"
        );
        Ok(WriteMode::ExclusiveDirectory)
    }

    // Only the manifest is mutable. Stage unique note objects first and hold
    // the lock solely for comparing and publishing this one small document.
    async fn write_locked(&self, path: &str, previous: Option<&[u8]>, next: &[u8]) -> Result<()> {
        let current = self.get_bytes(path).await?;
        ensure!(
            current.as_ref().map(|v| v.bytes.as_slice()) == previous,
            "其他设备刚刚更新了同步目录，请重新同步"
        );
        self.put_bytes(
            path,
            next.to_vec(),
            "application/json",
            WriteCondition::Unconditional,
        )
        .await?;
        let published = self.get_bytes(path).await?;
        ensure!(
            published.as_ref().map(|v| v.bytes.as_slice()) == Some(next),
            "未能核对远端清单，已保留本地更改，请稍后重试"
        );
        Ok(())
    }

    async fn put(
        &self,
        rel_path: &str,
        bytes: Vec<u8>,
        content_type: &str,
        condition: WriteCondition<'_>,
    ) -> Result<reqwest::Response> {
        let url = self.resolve(rel_path)?;
        let ct = content_type.to_string();
        self.send_with_retry(|| {
            let request = self
                .client
                .put(url.clone())
                .header("Content-Type", ct.clone())
                .body(bytes.clone());
            match condition {
                WriteCondition::Unconditional => request,
                WriteCondition::Create => request.header("If-None-Match", "*"),
                WriteCondition::Match(tag) => request.header("If-Match", tag),
            }
        })
        .await
    }
}

#[async_trait]
impl SyncBackend for WebDavBackend {
    fn scope(&self) -> String {
        scope_key(&self.base_url, &self.username)
    }

    async fn ensure_layout(&self) -> Result<()> {
        let status = self.directory_status().await?;
        if status == StatusCode::NOT_FOUND {
            self.mkcol("").await?;
        } else {
            ensure!(
                status == StatusCode::MULTI_STATUS,
                "请填写 WebDAV 目录地址（HTTP {status}）"
            );
        }
        self.mkcol("notes/").await?;
        self.mkcol("attachments/").await?;
        Ok(())
    }

    async fn test_connection(&self) -> Result<(String, WriteMode)> {
        let mut status = self.directory_status().await?;
        let created = status == StatusCode::NOT_FOUND;
        if created {
            self.mkcol("").await?;
            status = self.directory_status().await?;
        }
        ensure!(
            status == StatusCode::MULTI_STATUS,
            "请填写 WebDAV 目录地址（HTTP {status}）"
        );
        let path = format!("sync-test-{}.bin", Uuid::new_v4());
        self.put_bytes(
            &path,
            path.as_bytes().to_vec(),
            "application/octet-stream",
            WriteCondition::Create,
        )
        .await?;
        let result = self.verify_conditions(&path).await;
        self.delete(&path)
            .await
            .context("无法删除 WebDAV 测试文件，请检查删除权限")?;
        let mode = result?;
        let message = if mode == WriteMode::ExclusiveDirectory {
            "读写校验通过，已启用兼容同步"
        } else if created {
            "已自动创建同步目录，读写校验通过"
        } else {
            "连接成功，读写校验通过"
        };
        Ok((message.to_string(), mode))
    }

    async fn publish_exclusive(
        &self,
        path: &str,
        previous: Option<&[u8]>,
        next: &[u8],
    ) -> Result<()> {
        let status = self.create_collection(LOCK_DIR).await?;
        ensure!(
            status == StatusCode::CREATED,
            "同步目录正在使用，请稍后再试（HTTP {status}）"
        );
        let result = self.write_locked(path, previous, next).await;
        // Never retry this DELETE. After a lost reply a new writer may own the directory.
        let released = self
            .client
            .delete(self.resolve(LOCK_DIR)?)
            .basic_auth(&self.username, Some(&self.password))
            .send()
            .await
            .map_err(|_| anyhow!("无法确认同步锁已释放，请检查网络"))?;
        ensure!(
            matches!(released.status(), StatusCode::OK | StatusCode::NO_CONTENT),
            "无法释放同步锁（HTTP {}），请检查目录权限",
            released.status()
        );
        result
    }

    async fn head_etag(&self, rel_path: &str) -> Result<Option<String>> {
        let url = self.resolve(rel_path)?;
        let resp = self
            .send_with_retry(|| self.client.head(url.clone()))
            .await?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        if !resp.status().is_success() {
            return Err(anyhow!("读取 WebDAV 版本失败（HTTP {}）", resp.status()));
        }
        Ok(extract_etag(&resp))
    }

    async fn get_bytes(&self, rel_path: &str) -> Result<Option<RemoteObject>> {
        let url = self.resolve(rel_path)?;
        let resp = self
            .send_with_retry(|| self.client.get(url.clone()))
            .await?;
        if resp.status() == StatusCode::NOT_FOUND {
            return Ok(None);
        }
        if !resp.status().is_success() {
            return Err(anyhow!("下载文件失败（HTTP {}）", resp.status()));
        }
        let etag = extract_etag(&resp);
        let bytes = resp.bytes().await?.to_vec();
        Ok(Some(RemoteObject { bytes, etag }))
    }

    async fn put_bytes(
        &self,
        rel_path: &str,
        bytes: Vec<u8>,
        content_type: &str,
        condition: WriteCondition<'_>,
    ) -> Result<Option<String>> {
        let resp = self.put(rel_path, bytes, content_type, condition).await?;
        if resp.status() == StatusCode::PRECONDITION_FAILED {
            return Err(anyhow!("其他设备刚刚更新了同步目录，请重新同步"));
        }
        if !resp.status().is_success() {
            return Err(anyhow!("上传文件失败（HTTP {}）", resp.status()));
        }
        Ok(extract_etag(&resp))
    }

    async fn delete(&self, rel_path: &str) -> Result<()> {
        let url = self.resolve(rel_path)?;
        let resp = self
            .send_with_retry(|| self.client.delete(url.clone()))
            .await?;
        if resp.status() == StatusCode::NOT_FOUND || resp.status().is_success() {
            Ok(())
        } else {
            Err(anyhow!("删除远端文件失败（HTTP {}）", resp.status()))
        }
    }
}

fn scope_key(url: &Url, username: &str) -> String {
    core_domain::sha256_hex(format!("{url}\0{username}").as_bytes())
}

// Some DAV servers expect their opaque version token verbatim, without HTTP quotes.
pub(crate) fn is_strong_tag(tag: &str) -> bool {
    match tag.strip_prefix('"').and_then(|v| v.strip_suffix('"')) {
        Some(token) => token.bytes().all(|b| b.is_ascii_graphic() && b != b'"'),
        None => {
            !tag.is_empty()
                && tag
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"-._:".contains(&b))
        }
    }
}

fn extract_etag(resp: &reqwest::Response) -> Option<String> {
    resp.headers()
        .get("etag")
        .and_then(|v| v.to_str().ok())
        .map(str::to_owned)
}

#[cfg(test)]
mod tests {
    use std::io::{BufRead, BufReader, Read, Write};
    use std::net::TcpListener;

    use super::*;

    #[test]
    fn confines_credentials_to_the_configured_https_directory() -> Result<()> {
        assert!(WebDavBackend::new("http://example.org/dav/", "me", "secret").is_err());
        assert!(WebDavBackend::new("https://me:pw@example.org/dav/", "me", "secret").is_err());
        let backend = WebDavBackend::new("https://example.org/dav/", "me", "secret")?;
        assert!(backend.resolve("../manifest.json").is_err());
        assert!(backend.resolve("https://other.example/").is_err());
        assert_ne!(
            backend.scope(),
            WebDavBackend::new("https://example.org/dav/", "other", "secret")?.scope()
        );
        assert_ne!(
            backend.scope(),
            WebDavBackend::new("https://example.org/other/", "me", "secret")?.scope()
        );
        Ok(())
    }

    #[tokio::test]
    async fn webdav_preserves_etag_quotes_and_rejects_a_racing_writer() -> Result<()> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let url = format!("http://{}/dav", listener.local_addr()?);
        let server = std::thread::spawn(move || -> Result<()> {
            for (method, header, response) in [
                ("PUT", "if-none-match: *", "201 Created"),
                ("GET", "authorization: basic", "200 OK"),
                ("PUT", "if-match: \"version-1\"", "412 Precondition Failed"),
            ] {
                let (mut socket, _) = listener.accept()?;
                let request: Vec<_> = BufReader::new(&socket)
                    .lines()
                    .map_while(Result::ok)
                    .take_while(|s| !s.is_empty())
                    .collect();
                assert!(request[0].starts_with(&format!("{method} /dav/manifest.json ")));
                assert!(
                    request
                        .iter()
                        .any(|s| s.to_ascii_lowercase().starts_with(header))
                );
                write!(
                    socket,
                    "HTTP/1.1 {response}\r\nETag: \"version-1\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                )?;
            }
            Ok(())
        });
        let backend = WebDavBackend::new(&url, "local", "test")?;
        backend
            .put_bytes(
                "manifest.json",
                vec![],
                "application/json",
                WriteCondition::Create,
            )
            .await?;
        let obj = backend.get_bytes("manifest.json").await?.unwrap();
        let tag = obj.etag.unwrap();
        assert_eq!(tag, "\"version-1\"");
        let result = backend
            .put_bytes(
                "manifest.json",
                vec![],
                "application/json",
                WriteCondition::Match(&tag),
            )
            .await;
        assert!(result.unwrap_err().to_string().contains("其他设备"));
        server.join().unwrap()?;
        Ok(())
    }

    #[test]
    fn weak_and_wildcard_validators_never_authorize_writes() {
        for tag in ["", "*", "W/\"abc\"", "W/abc", "\"a\",\"b\"", "x,y", "x *"] {
            assert!(!is_strong_tag(tag));
        }
    }

    async fn probe_server(
        etag: &'static str,
        stale_code: u16,
        freshly_written: bool,
        duplicate: u16,
    ) -> Result<String> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let url = format!("http://{}/dav/SmartisanNotes", listener.local_addr()?);
        let server = std::thread::spawn(move || -> Result<()> {
            let mut actions = vec![
                ("PROPFIND", "depth: 0".to_string(), 404),
                ("MKCOL", "".into(), 201),
                ("PROPFIND", "depth: 0".into(), 207),
                ("PUT", "if-none-match: *".into(), 201),
                ("GET", "".into(), 200),
            ];
            if freshly_written || etag.starts_with("W/") {
                actions.push(("GET", "".into(), 200));
            }
            if !etag.starts_with("W/") {
                actions.extend([
                    ("PUT", format!("if-match: {etag}"), 204),
                    ("PUT", "if-none-match: *".into(), 412),
                    ("PUT", format!("if-match: {etag}"), stale_code),
                ]);
            }
            if etag.starts_with("W/") || stale_code == 204 {
                actions.extend([
                    ("MKCOL", "".into(), 201),
                    ("MKCOL", "".into(), duplicate),
                    ("DELETE", "".into(), 204),
                ]);
            }
            actions.push(("DELETE", "".into(), 204));
            let mut check = None;
            let mut path = String::new();
            let mut bytes = vec![];
            let mut first_read = freshly_written;
            for (method, header, status) in actions {
                let (mut socket, _) = listener.accept()?;
                let mut input = BufReader::new(&socket);
                let request: Vec<_> = input
                    .by_ref()
                    .lines()
                    .map_while(Result::ok)
                    .take_while(|s| !s.is_empty())
                    .collect();
                if method == "PUT" && path.is_empty() {
                    path = request[0]
                        .split_whitespace()
                        .nth(1)
                        .unwrap()
                        .strip_prefix("/dav/SmartisanNotes/")
                        .unwrap()
                        .to_string();
                    assert!(path.starts_with("sync-test-"));
                }
                let target = if request[0].contains("/sync-check-") {
                    let url = request[0].split_whitespace().nth(1).unwrap();
                    check.get_or_insert_with(|| url.to_owned()).clone()
                } else {
                    format!("/dav/SmartisanNotes/{path}")
                };
                assert_eq!(request[0], format!("{method} {target} HTTP/1.1"));
                assert!(
                    request
                        .iter()
                        .any(|h| h.to_ascii_lowercase().starts_with(&header))
                );
                if method == "PUT" {
                    let size: usize = request
                        .iter()
                        .find_map(|s| s.strip_prefix("content-length: "))
                        .unwrap()
                        .parse()?;
                    bytes.resize(size, 0);
                    input.read_exact(&mut bytes)?;
                }
                let response = if method == "GET" { &bytes[..] } else { &[] };
                let prefix = if method == "GET" && std::mem::take(&mut first_read) {
                    "W/"
                } else {
                    ""
                };
                write!(
                    socket,
                    "HTTP/1.1 {status} OK\r\nETag: {prefix}{etag}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    response.len()
                )?;
                socket.write_all(response)?;
            }
            Ok(())
        });
        let result = WebDavBackend::new(&url, "local", "test")?
            .test_connection()
            .await
            .map(|(message, _)| message);
        server.join().unwrap()?;
        result
    }

    #[tokio::test]
    async fn creates_directory_and_probes_conditional_writes_with_server_native_etags() -> Result<()>
    {
        for tag in ["\"version-1\"", "b281e2fea739"] {
            assert!(
                probe_server(tag, 412, false, 405)
                    .await?
                    .contains("已自动创建")
            );
        }
        Ok(())
    }

    #[tokio::test]
    async fn fresh_webdav_file_becomes_strong_after_rereading() -> Result<()> {
        assert!(
            probe_server("\"v1\"", 412, true, 405)
                .await?
                .contains("校验通过")
        );
        Ok(())
    }

    #[tokio::test]
    async fn ignores_stale_match_or_lacks_strong_tags_but_supports_exclusive_mkcol() -> Result<()> {
        for tag in ["\"v1\"", "W/\"v1\""] {
            assert!(
                probe_server(tag, 204, false, 405)
                    .await?
                    .contains("兼容同步")
            );
        }
        Ok(())
    }

    #[tokio::test]
    async fn rejects_weak_or_ignored_preconditions_and_cleans_up_probe() {
        assert!(
            probe_server("W/\"weak\"", 412, false, 201)
                .await
                .unwrap_err()
                .to_string()
                .contains("强 ETag")
        );
        assert!(
            probe_server("\"v1\"", 204, false, 201)
                .await
                .unwrap_err()
                .to_string()
                .contains("条件写入")
        );
    }

    #[tokio::test]
    async fn exclusive_publication_rechecks_manifest_checks_readback_and_releases_only_its_lock()
    -> Result<()> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let url = format!("http://{}/dav/", listener.local_addr()?);
        let server = std::thread::spawn(move || -> Result<()> {
            let lock = "neo-manifest-write-lock/";
            let doc = "manifest.json";
            for (method, path, status, body) in [
                // A lock held by another writer must not be released or modified.
                ("MKCOL", lock, 405, ""),
                // The other writer published a new manifest before acquisition.
                ("MKCOL", lock, 201, ""),
                ("GET", doc, 200, "other"),
                ("DELETE", lock, 204, ""),
                // A backend that acknowledges but discards a PUT must not advance sync.
                ("MKCOL", lock, 201, ""),
                ("GET", doc, 200, "old"),
                ("PUT", doc, 204, ""),
                ("GET", doc, 200, "old"),
                ("DELETE", lock, 204, ""),
                // A fresh directory can create its first manifest.
                ("MKCOL", lock, 201, ""),
                ("GET", doc, 404, ""),
                ("PUT", doc, 201, ""),
                ("GET", doc, 200, "next"),
                ("DELETE", lock, 204, ""),
            ] {
                let (mut socket, _) = listener.accept()?;
                let mut input = BufReader::new(&socket);
                let headers: Vec<_> = input
                    .by_ref()
                    .lines()
                    .map_while(Result::ok)
                    .take_while(|s| !s.is_empty())
                    .collect();
                assert_eq!(headers[0], format!("{method} /dav/{path} HTTP/1.1"));
                if method == "PUT" {
                    let mut buf = [0; 4];
                    input.read_exact(&mut buf)?;
                    assert_eq!(&buf, b"next");
                }
                write!(
                    socket,
                    "HTTP/1.1 {status} OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                )?;
            }
            Ok(())
        });
        let b = WebDavBackend::new(&url, "local", "test")?;
        for reason in ["正在使用", "其他设备", "未能核对"] {
            let err = b
                .publish_exclusive("manifest.json", Some(b"old"), b"next")
                .await
                .unwrap_err();
            assert!(err.to_string().contains(reason), "{err}");
        }
        b.publish_exclusive("manifest.json", None, b"next").await?;
        server.join().unwrap()?;
        Ok(())
    }

    #[tokio::test]
    async fn rejects_html_login_pages_redirects_and_long_rate_limits() -> Result<()> {
        for (status, message) in [
            (200, "目录地址"),
            (301, "重定向"),
            (401, "认证失败"),
            (429, "120 秒"),
        ] {
            let listener = TcpListener::bind("127.0.0.1:0")?;
            let url = format!("http://{}/dav", listener.local_addr()?);
            let server = std::thread::spawn(move || -> Result<()> {
                let (mut socket, _) = listener.accept()?;
                BufReader::new(&socket)
                    .lines()
                    .map_while(Result::ok)
                    .take_while(|s| !s.is_empty())
                    .for_each(drop);
                write!(
                    socket,
                    "HTTP/1.1 {status} response\r\nRetry-After: 120\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                )?;
                Ok(())
            });
            let err = WebDavBackend::new(&url, "local", "test")?
                .test_connection()
                .await
                .unwrap_err();
            assert!(err.to_string().contains(message));
            server.join().unwrap()?;
        }
        Ok(())
    }
}
