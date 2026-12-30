pub mod provider;
pub mod tools;
mod web_search;

pub use provider::{
    AiChatMessage, AiProfile, AiProviderKind, AiStreamChunk, AiStreamResult, AiWebSource,
    AiWriteAction, ReasoningEffort, list_models, stream_ai_write, stream_chat, stream_chat_events,
};
pub use tools::{
    cosine_similarity, download_remote_image, embed_texts, fetch_page_title, ocr_image,
    transcribe_audio,
};
