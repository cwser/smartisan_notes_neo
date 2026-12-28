use std::collections::HashMap;

use anyhow::Result;
use core_domain::{NoteFilter, sha256_hex};
use core_storage::{EmbeddingChunk, NoteStore};
use serde::{Deserialize, Serialize};
use tokio::sync::mpsc;

use crate::provider::{AiChatMessage, AiProfile, create_embeddings, stream_chat};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RagCitation {
    pub index: usize,
    pub note_id: String,
    pub note_title: String,
    pub snippet: String,
    pub score: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
pub struct RagIndexStats {
    pub indexed_notes: usize,
    pub indexed_chunks: usize,
    pub skipped_locked: usize,
}

pub fn chunk_markdown(text: &str, max_chars: usize, overlap: usize) -> Vec<String> {
    let mut chunks = Vec::new();
    let mut current = String::new();

    for para in text.split("\n\n") {
        let p = para.trim();
        if p.is_empty() {
            continue;
        }
        if !current.is_empty() && current.chars().count() + p.chars().count() + 2 > max_chars {
            chunks.push(current.clone());
            let tail: String = current
                .chars()
                .rev()
                .take(overlap)
                .collect::<String>()
                .chars()
                .rev()
                .collect();
            current = if tail.is_empty() {
                p.to_string()
            } else {
                format!("{tail}\n\n{p}")
            };
        } else {
            if !current.is_empty() {
                current.push_str("\n\n");
            }
            current.push_str(p);
        }
    }
    if !current.trim().is_empty() {
        chunks.push(current);
    }
    chunks
}

pub async fn index_all_notes(store: &NoteStore, profile: &AiProfile) -> Result<RagIndexStats> {
    let mut stats = RagIndexStats::default();
    if profile.embedding_model.trim().is_empty() {
        return Ok(stats);
    }

    let existing = store.load_all_embeddings(&profile.embedding_model)?;
    let mut existing_hashes: HashMap<String, String> = HashMap::new();
    for ch in existing {
        existing_hashes.insert(ch.note_id.clone(), ch.content_hash);
    }

    let summaries = store.list_notes(&NoteFilter::default())?;
    for summary in summaries {
        if summary.is_locked {
            stats.skipped_locked += 1;
            continue;
        }
        let Some(note) = store.get_note(&summary.id)? else {
            continue;
        };
        if existing_hashes.get(&note.id) == Some(&note.content_hash) {
            continue;
        }
        let parts = chunk_markdown(&note.content, 480, 64);
        if parts.is_empty() {
            continue;
        }
        let vectors = create_embeddings(profile, &parts).await?;
        let mut records = Vec::with_capacity(vectors.len());
        for (idx, (text, vector)) in parts.into_iter().zip(vectors.into_iter()).enumerate() {
            let dims = vector.len();
            records.push(EmbeddingChunk {
                chunk_id: format!("{}:{}", note.id, idx),
                note_id: note.id.clone(),
                chunk_index: idx as i64,
                chunk_text: text,
                content_hash: note.content_hash.clone(),
                model_id: profile.embedding_model.clone(),
                dims,
                vector,
            });
        }
        stats.indexed_chunks += records.len();
        stats.indexed_notes += 1;
        store.replace_note_embeddings(&note.id, &records)?;
    }

    Ok(stats)
}

pub async fn hybrid_retrieve(
    store: &NoteStore,
    profile: &AiProfile,
    query: &str,
    top_k: usize,
) -> Result<Vec<RagCitation>> {
    let mut rrf_scores: HashMap<String, (f64, String, String)> = HashMap::new();
    const K: f64 = 60.0;

    if let Ok(fts_hits) = store.search_notes(query, top_k * 2) {
        for (rank, hit) in fts_hits.into_iter().enumerate() {
            let score = 1.0 / (K + (rank as f64) + 1.0);
            let snippet = if hit.snippet.is_empty() {
                hit.note.excerpt.clone()
            } else {
                hit.snippet
            };
            rrf_scores
                .entry(hit.note.id.clone())
                .and_modify(|e| e.0 += score)
                .or_insert((score, hit.note.title, snippet));
        }
    }

    if !profile.embedding_model.trim().is_empty() {
        let chunks = store.load_all_embeddings(&profile.embedding_model)?;
        if !chunks.is_empty() {
            if let Ok(mut q_vecs) = create_embeddings(profile, &[query.to_string()]).await {
                if let Some(q_vec) = q_vecs.pop() {
                    let mut scored: Vec<(f32, &EmbeddingChunk)> = chunks
                        .iter()
                        .map(|c| (cosine_similarity(&q_vec, &c.vector), c))
                        .collect();
                    scored.sort_by(|a, b| b.0.total_cmp(&a.0));

                    for (rank, (sim, ch)) in scored.into_iter().take(top_k * 2).enumerate() {
                        if sim <= 0.15 {
                            continue;
                        }
                        let rrf = 1.0 / (K + (rank as f64) + 1.0);
                        let title = store
                            .get_note(&ch.note_id)?
                            .map(|n| n.title)
                            .unwrap_or_else(|| "无标题便签".to_string());
                        let snip: String = ch.chunk_text.chars().take(220).collect();
                        rrf_scores
                            .entry(ch.note_id.clone())
                            .and_modify(|e| {
                                e.0 += rrf;
                                e.2 = snip.clone();
                            })
                            .or_insert((rrf, title, snip));
                    }
                }
            }
        }
    }

    if rrf_scores.is_empty() {
        let recent = store.list_notes(&NoteFilter::default())?;
        for (rank, summary) in recent.into_iter().filter(|n| !n.is_locked).take(top_k).enumerate() {
            let full_snip = store
                .get_note(&summary.id)?
                .map(|n| n.content.chars().take(240).collect())
                .unwrap_or(summary.excerpt);
            rrf_scores.insert(summary.id, (0.01 / ((rank + 1) as f64), summary.title, full_snip));
        }
    }

    let mut ranked: Vec<(String, f64, String, String)> = rrf_scores
        .into_iter()
        .map(|(id, (score, title, snip))| (id, score, title, snip))
        .collect();
    ranked.sort_by(|a, b| b.1.total_cmp(&a.1));

    Ok(ranked
        .into_iter()
        .take(top_k)
        .enumerate()
        .map(|(i, (note_id, score, note_title, snippet))| RagCitation {
            index: i + 1,
            note_id,
            note_title,
            snippet,
            score,
        })
        .collect())
}

pub async fn stream_rag_answer(
    store: &NoteStore,
    profile: &AiProfile,
    question: &str,
    history: &[AiChatMessage],
    tx: mpsc::Sender<String>,
) -> Result<(String, Vec<RagCitation>)> {
    let citations = hybrid_retrieve(store, profile, question, 5).await?;
    let mut context_block = String::new();
    for c in &citations {
        let full_body = store
            .get_note(&c.note_id)?
            .map(|n| n.content.chars().take(900).collect::<String>())
            .unwrap_or_else(|| c.snippet.clone());
        context_block.push_str(&format!(
            "[{}] 标题：{}\n{}\n\n",
            c.index, c.note_title, full_body
        ));
    }

    let mut messages = vec![AiChatMessage {
        role: "system".to_string(),
        content: format!(
            "你是锤子便签 Neo 的本地知识库问答助手。请优先基于下方检索到的用户私人笔记回答问题，在引用处标注 `[1]`、`[2]` 等对应序号；若笔记中未提及，请坦诚说明。\n\n相关笔记摘录：\n{context_block}"
        ),
    }];
    messages.extend(history.iter().cloned());
    messages.push(AiChatMessage {
        role: "user".to_string(),
        content: question.to_string(),
    });

    let answer = stream_chat(profile, &messages, tx).await?;
    let _ = sha256_hex(answer.as_bytes());
    Ok((answer, citations))
}

fn cosine_similarity(a: &[f32], b: &[f32]) -> f32 {
    if a.len() != b.len() || a.is_empty() {
        return 0.0;
    }
    let mut dot = 0.0f32;
    let mut na = 0.0f32;
    let mut nb = 0.0f32;
    for (&x, &y) in a.iter().zip(b.iter()) {
        dot += x * y;
        na += x * x;
        nb += y * y;
    }
    let denom = na.sqrt() * nb.sqrt();
    if denom == 0.0 { 0.0 } else { dot / denom }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[tokio::test]
    async fn hybrid_retrieval_works_offline_without_embedding_model() {
        let dir = TempDir::new().unwrap();
        let store = NoteStore::open(dir.path()).unwrap();
        let profile = AiProfile::default();
        let hits = hybrid_retrieve(&store, &profile, "坚果云", 3).await.unwrap();
        assert!(!hits.is_empty());
    }
}
