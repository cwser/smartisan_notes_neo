use anyhow::Result;
use async_trait::async_trait;

#[derive(Debug, Clone)]
pub struct RemoteObject {
    pub bytes: Vec<u8>,
    pub etag: Option<String>,
}

#[async_trait]
pub trait SyncBackend: Send + Sync {
    async fn ensure_layout(&self) -> Result<()>;
    async fn test_connection(&self) -> Result<String>;
    async fn head_etag(&self, rel_path: &str) -> Result<Option<String>>;
    async fn get_bytes(&self, rel_path: &str) -> Result<Option<RemoteObject>>;
    async fn put_bytes(
        &self,
        rel_path: &str,
        bytes: Vec<u8>,
        content_type: &str,
    ) -> Result<Option<String>>;
    async fn delete(&self, rel_path: &str) -> Result<()>;
}
