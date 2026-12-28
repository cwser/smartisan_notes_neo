use std::time::Duration;

use anyhow::{Context, Result, anyhow};
use async_trait::async_trait;
use reqwest::{Client, Method, StatusCode};
use url::Url;

use crate::backend::{RemoteObject, SyncBackend};

pub struct WebDavBackend {
    client: Client,
    base_url: Url,
    username: String,
    password: String,
}

impl WebDavBackend {
    pub fn new(base_url: &str, username: impl Into<String>, password: impl Into<String>) -> Result<Self> {
        let mut normalized = base_url.trim().to_string();
        if !normalized.ends_with('/') {
            normalized.push('/');
        }
        let parsed = Url::parse(&normalized).context("Invalid WebDAV base URL")?;
        let client = Client::builder()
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

    fn resolve(&self, rel_path: &str) -> Result<Url> {
        let clean = rel_path.trim_start_matches('/');
        self.base_url
            .join(clean)
            .context("Failed to resolve WebDAV path")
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
                .await?;
            let status = resp.status();
            if (status == StatusCode::TOO_MANY_REQUESTS || status == StatusCode::SERVICE_UNAVAILABLE)
                && attempt < 4
            {
                let wait_secs = resp
                    .headers()
                    .get("retry-after")
                    .and_then(|v| v.to_str().ok())
                    .and_then(|s| s.parse::<u64>().ok())
                    .unwrap_or(1u64 << attempt)
                    .min(20);
                tokio::time::sleep(Duration::from_secs(wait_secs)).await;
                attempt += 1;
                continue;
            }
            return Ok(resp);
        }
    }

    async fn mkcol(&self, rel_dir: &str) -> Result<()> {
        let url = self.resolve(rel_dir)?;
        let mkcol = Method::from_bytes(b"MKCOL")?;
        let resp = self
            .send_with_retry(|| self.client.request(mkcol.clone(), url.clone()))
            .await?;
        let st = resp.status();
        if st.is_success() || st == StatusCode::METHOD_NOT_ALLOWED || st == StatusCode::CONFLICT {
            Ok(())
        } else {
            Err(anyhow!("MKCOL {rel_dir} failed with HTTP {st}"))
        }
    }
}

#[async_trait]
impl SyncBackend for WebDavBackend {
    async fn ensure_layout(&self) -> Result<()> {
        let _ = self.mkcol("").await;
        self.mkcol("notes/").await?;
        self.mkcol("attachments/").await?;
        Ok(())
    }

    async fn test_connection(&self) -> Result<String> {
        let propfind = Method::from_bytes(b"PROPFIND")?;
        let url = self.base_url.clone();
        let resp = self
            .send_with_retry(|| {
                self.client
                    .request(propfind.clone(), url.clone())
                    .header("Depth", "0")
            })
            .await?;
        let status = resp.status();
        if status.is_success() || status == StatusCode::MULTI_STATUS {
            return Ok("连接成功（WebDAV 目录可访问）".to_string());
        }
        if status == StatusCode::NOT_FOUND {
            self.ensure_layout().await?;
            return Ok("连接成功（已自动创建同步目录）".to_string());
        }
        if status == StatusCode::UNAUTHORIZED || status == StatusCode::FORBIDDEN {
            return Err(anyhow!("认证失败（HTTP {status}），请检查账号与应用专用密码"));
        }
        Err(anyhow!("WebDAV 连接异常（HTTP {status}）"))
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
            return Err(anyhow!("HEAD {rel_path} failed: HTTP {}", resp.status()));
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
            return Err(anyhow!("GET {rel_path} failed: HTTP {}", resp.status()));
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
    ) -> Result<Option<String>> {
        let url = self.resolve(rel_path)?;
        let ct = content_type.to_string();
        let resp = self
            .send_with_retry(|| {
                self.client
                    .put(url.clone())
                    .header("Content-Type", ct.clone())
                    .body(bytes.clone())
            })
            .await?;
        if !resp.status().is_success() {
            return Err(anyhow!("PUT {rel_path} failed: HTTP {}", resp.status()));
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
            Err(anyhow!("DELETE {rel_path} failed: HTTP {}", resp.status()))
        }
    }
}

fn extract_etag(resp: &reqwest::Response) -> Option<String> {
    resp.headers()
        .get("etag")
        .and_then(|v| v.to_str().ok())
        .map(|s| s.trim_matches('"').to_string())
}
