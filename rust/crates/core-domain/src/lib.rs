pub mod diff;
pub mod markdown;
pub mod model;

pub use diff::{DiffHunk, DiffLine, DiffTag, compute_line_diff};
pub use markdown::{
    ParsedMarkdownMeta, extract_markdown_meta, from_markdown_document, to_markdown_document,
};
pub use model::{
    AttachmentMeta, Folder, FolderKind, Note, NoteFilter, NoteSortBy, NoteSummary, NoteVersion,
    PaperStyle, SearchHit, SyncStatus, TodoItem, sha256_hex,
};
