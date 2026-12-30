use anyhow::Result;
use async_trait::async_trait;

#[derive(Debug, Clone)]
pub struct RemoteObject {
    pub bytes: Vec<u8>,
    pub etag: Option<String>,
}

#[derive(Clone, Copy)]
pub enum WriteCondition<'a> {
    Unconditional,
    Create,
    Match(&'a str),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WriteMode {
    Conditional,
    ExclusiveDirectory,
    ImmutableSnapshots,
}

#[async_trait]
pub trait SyncBackend: Send + Sync {
    fn scope(&self) -> String;
    async fn ensure_layout(&self) -> Result<()>;
    async fn test_connection(&self) -> Result<(String, WriteMode)>;
    async fn list_dir(&self, _rel_dir: &str) -> Result<Vec<String>> {
        anyhow::bail!("服务器未提供目录列表查询")
    }
    async fn publish_exclusive(
        &self,
        _path: &str,
        _previous: Option<&[u8]>,
        _next: &[u8],
    ) -> Result<()> {
        anyhow::bail!("服务器未提供目录互斥写入")
    }
    async fn head_etag(&self, rel_path: &str) -> Result<Option<String>>;
    async fn get_bytes(&self, rel_path: &str) -> Result<Option<RemoteObject>>;
    async fn get_versioned(&self, rel_path: &str) -> Result<Option<RemoteObject>> {
        let object = self.get_bytes(rel_path).await?;
        // Apache may mark freshly written files weak during the first second.
        // Re-read the complete object so a changed version can never guard stale bytes.
        if object
            .as_ref()
            .and_then(|o| o.etag.as_deref())
            .is_some_and(|tag| tag.starts_with("W/"))
        {
            tokio::time::sleep(std::time::Duration::from_millis(1100)).await;
            return self.get_bytes(rel_path).await;
        }
        Ok(object)
    }
    async fn put_bytes(
        &self,
        rel_path: &str,
        bytes: Vec<u8>,
        content_type: &str,
        condition: WriteCondition<'_>,
    ) -> Result<Option<String>>;
    async fn delete(&self, rel_path: &str) -> Result<()>;
}
