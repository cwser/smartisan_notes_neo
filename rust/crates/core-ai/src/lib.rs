pub mod provider;
pub mod rag;

pub use provider::{
    AiChatMessage, AiProfile, AiProviderKind, AiWriteAction, create_embeddings, stream_ai_write,
    stream_chat,
};
pub use rag::{RagCitation, RagIndexStats, chunk_markdown, hybrid_retrieve, index_all_notes, stream_rag_answer};
