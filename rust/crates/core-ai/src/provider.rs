use std::time::Duration;

use anyhow::{Context, Result, anyhow};
use futures::StreamExt;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::sync::mpsc;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum AiProviderKind {
    #[default]
    OpenAiCompatible,
    Anthropic,
    Gemini,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct AiProfile {
    pub id: String,
    pub name: String,
    pub kind: AiProviderKind,
    pub base_url: String,
    pub api_key: String,
    pub chat_model: String,
    pub embedding_model: String,
    pub temperature: f32,
    pub max_tokens: u32,
}

impl Default for AiProfile {
    fn default() -> Self {
        Self {
            id: "default".to_string(),
            name: "DeepSeek / OpenAI 兼容".to_string(),
            kind: AiProviderKind::OpenAiCompatible,
            base_url: "https://api.deepseek.com/v1".to_string(),
            api_key: String::new(),
            chat_model: "deepseek-chat".to_string(),
            embedding_model: String::new(),
            temperature: 0.7,
            max_tokens: 2048,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AiChatMessage {
    pub role: String,
    pub content: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AiWriteAction {
    Polish,
    Expand,
    Summarize,
    TranslateZhEn,
    FixGrammar,
    ExtractTodos,
    ChangeTone(String),
    Custom(String),
}

impl AiWriteAction {
    pub fn instruction(&self) -> String {
        match self {
            AiWriteAction::Polish => {
                "请对以下内容进行文字润色，保持原意、语言精炼优雅，直接输出改写后的 Markdown 正文，不要附加解释。".to_string()
            }
            AiWriteAction::Expand => {
                "请基于以下内容进行自然扩写与细节补充，逻辑连贯、保留 Markdown 格式，直接输出正文。".to_string()
            }
            AiWriteAction::Summarize => {
                "请提炼以下内容的核心要点，用清晰的 Markdown 列表输出精炼摘要。".to_string()
            }
            AiWriteAction::TranslateZhEn => {
                "请智能翻译以下文本（中文译为地道英文，英文译为流畅中文），保留原有 Markdown 格式，直接输出译文。".to_string()
            }
            AiWriteAction::FixGrammar => {
                "请修正以下文本的错别字、标点与语病，尽量保留原句风格与排版，直接输出修正后全文。".to_string()
            }
            AiWriteAction::ExtractTodos => {
                "请从以下笔记中提取所有可执行待办事项，以 Markdown 复选框清单（`- [ ] ...`）格式输出。".to_string()
            }
            AiWriteAction::ChangeTone(tone) => {
                format!("请将以下文本改写为「{tone}」语气，保留核心信息与 Markdown 排版，直接输出正文。")
            }
            AiWriteAction::Custom(prompt) => prompt.clone(),
        }
    }
}

fn http_client() -> Result<Client> {
    Ok(Client::builder()
        .timeout(Duration::from_secs(120))
        .connect_timeout(Duration::from_secs(15))
        .build()?)
}

pub async fn stream_ai_write(
    profile: &AiProfile,
    action: &AiWriteAction,
    selected_text: &str,
    full_note_context: Option<&str>,
    tx: mpsc::Sender<String>,
) -> Result<String> {
    let mut user_prompt = format!("{}\n\n待处理内容：\n{}", action.instruction(), selected_text);
    if let Some(ctx) = full_note_context {
        if !ctx.trim().is_empty() && ctx != selected_text {
            let trimmed: String = ctx.chars().take(1500).collect();
            user_prompt.push_str(&format!("\n\n（上下文参考，无需重复输出）：\n{trimmed}"));
        }
    }

    let messages = vec![
        AiChatMessage {
            role: "system".to_string(),
            content: "你是锤子便签 Neo 内置的私人写作助手，擅长中文审美、精炼表达与清晰 Markdown 排版。".to_string(),
        },
        AiChatMessage {
            role: "user".to_string(),
            content: user_prompt,
        },
    ];
    stream_chat(profile, &messages, tx).await
}

pub async fn stream_chat(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    tx: mpsc::Sender<String>,
) -> Result<String> {
    match profile.kind {
        AiProviderKind::OpenAiCompatible => stream_openai_compatible(profile, messages, tx).await,
        AiProviderKind::Anthropic => stream_anthropic(profile, messages, tx).await,
        AiProviderKind::Gemini => stream_gemini(profile, messages, tx).await,
    }
}

async fn stream_openai_compatible(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    tx: mpsc::Sender<String>,
) -> Result<String> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!("{base}/chat/completions");
    let client = http_client()?;

    let mut req = client.post(&url).json(&json!({
        "model": profile.chat_model,
        "messages": messages,
        "temperature": profile.temperature,
        "max_tokens": profile.max_tokens,
        "stream": true
    }));
    if !profile.api_key.trim().is_empty() {
        req = req.bearer_auth(profile.api_key.trim());
    }

    let resp = req.send().await.context("Failed to reach OpenAI-compatible endpoint")?;
    if !resp.status().is_success() {
        let status = resp.status();
        let body = resp.text().await.unwrap_or_default();
        return Err(anyhow!("AI 接口返回错误 HTTP {status}: {body}"));
    }

    let mut full = String::new();
    let mut buffer = String::new();
    let mut stream = resp.bytes_stream();
    while let Some(chunk) = stream.next().await {
        let bytes = chunk?;
        buffer.push_str(&String::from_utf8_lossy(&bytes));
        while let Some(pos) = buffer.find('\n') {
            let line = buffer[..pos].trim().to_string();
            buffer.drain(..=pos);
            if let Some(payload) = line.strip_prefix("data:") {
                let data = payload.trim();
                if data == "[DONE]" || data.is_empty() {
                    continue;
                }
                if let Ok(v) = serde_json::from_str::<Value>(data) {
                    if let Some(delta) = v["choices"][0]["delta"]["content"].as_str() {
                        full.push_str(delta);
                        let _ = tx.send(delta.to_string()).await;
                    }
                }
            }
        }
    }
    Ok(full)
}

async fn stream_anthropic(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    tx: mpsc::Sender<String>,
) -> Result<String> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!("{base}/v1/messages");
    let system_msg = messages
        .iter()
        .filter(|m| m.role == "system")
        .map(|m| m.content.as_str())
        .collect::<Vec<_>>()
        .join("\n");
    let convo: Vec<Value> = messages
        .iter()
        .filter(|m| m.role != "system")
        .map(|m| json!({"role": m.role, "content": m.content}))
        .collect();

    let client = http_client()?;
    let resp = client
        .post(&url)
        .header("x-api-key", profile.api_key.trim())
        .header("anthropic-version", "2023-06-01")
        .json(&json!({
            "model": profile.chat_model,
            "max_tokens": profile.max_tokens,
            "temperature": profile.temperature,
            "system": system_msg,
            "messages": convo,
            "stream": true
        }))
        .send()
        .await?;

    if !resp.status().is_success() {
        let status = resp.status();
        let body = resp.text().await.unwrap_or_default();
        return Err(anyhow!("Anthropic 接口错误 HTTP {status}: {body}"));
    }

    let mut full = String::new();
    let mut buffer = String::new();
    let mut stream = resp.bytes_stream();
    while let Some(chunk) = stream.next().await {
        let bytes = chunk?;
        buffer.push_str(&String::from_utf8_lossy(&bytes));
        while let Some(pos) = buffer.find('\n') {
            let line = buffer[..pos].trim().to_string();
            buffer.drain(..=pos);
            if let Some(payload) = line.strip_prefix("data:") {
                if let Ok(v) = serde_json::from_str::<Value>(payload.trim()) {
                    if v["type"].as_str() == Some("content_block_delta") {
                        if let Some(delta) = v["delta"]["text"].as_str() {
                            full.push_str(delta);
                            let _ = tx.send(delta.to_string()).await;
                        }
                    }
                }
            }
        }
    }
    Ok(full)
}

async fn stream_gemini(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    tx: mpsc::Sender<String>,
) -> Result<String> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!(
        "{base}/v1beta/models/{}:streamGenerateContent?alt=sse&key={}",
        profile.chat_model,
        profile.api_key.trim()
    );
    let system_text = messages
        .iter()
        .filter(|m| m.role == "system")
        .map(|m| m.content.as_str())
        .collect::<Vec<_>>()
        .join("\n");
    let contents: Vec<Value> = messages
        .iter()
        .filter(|m| m.role != "system")
        .map(|m| {
            let role = if m.role == "assistant" { "model" } else { "user" };
            json!({"role": role, "parts": [{"text": m.content}]})
        })
        .collect();

    let mut body = json!({
        "contents": contents,
        "generationConfig": {
            "temperature": profile.temperature,
            "maxOutputTokens": profile.max_tokens
        }
    });
    if !system_text.is_empty() {
        body["systemInstruction"] = json!({"parts": [{"text": system_text}]});
    }

    let client = http_client()?;
    let resp = client.post(&url).json(&body).send().await?;
    if !resp.status().is_success() {
        let status = resp.status();
        let err_body = resp.text().await.unwrap_or_default();
        return Err(anyhow!("Gemini 接口错误 HTTP {status}: {err_body}"));
    }

    let mut full = String::new();
    let mut buffer = String::new();
    let mut stream = resp.bytes_stream();
    while let Some(chunk) = stream.next().await {
        let bytes = chunk?;
        buffer.push_str(&String::from_utf8_lossy(&bytes));
        while let Some(pos) = buffer.find('\n') {
            let line = buffer[..pos].trim().to_string();
            buffer.drain(..=pos);
            if let Some(payload) = line.strip_prefix("data:") {
                if let Ok(v) = serde_json::from_str::<Value>(payload.trim()) {
                    if let Some(delta) = v["candidates"][0]["content"]["parts"][0]["text"].as_str() {
                        full.push_str(delta);
                        let _ = tx.send(delta.to_string()).await;
                    }
                }
            }
        }
    }
    Ok(full)
}

pub async fn create_embeddings(profile: &AiProfile, inputs: &[String]) -> Result<Vec<Vec<f32>>> {
    if profile.embedding_model.trim().is_empty() {
        return Err(anyhow!("未配置 Embedding 模型"));
    }
    let client = http_client()?;
    match profile.kind {
        AiProviderKind::OpenAiCompatible | AiProviderKind::Anthropic => {
            let base = profile.base_url.trim_end_matches('/');
            let url = format!("{base}/embeddings");
            let mut req = client.post(&url).json(&json!({
                "model": profile.embedding_model,
                "input": inputs
            }));
            if !profile.api_key.trim().is_empty() {
                req = req.bearer_auth(profile.api_key.trim());
            }
            let resp = req.send().await?;
            if !resp.status().is_success() {
                let st = resp.status();
                let txt = resp.text().await.unwrap_or_default();
                return Err(anyhow!("Embedding 接口错误 HTTP {st}: {txt}"));
            }
            let v: Value = resp.json().await?;
            let arr = v["data"]
                .as_array()
                .ok_or_else(|| anyhow!("Invalid embeddings response"))?;
            let mut out = Vec::with_capacity(arr.len());
            for item in arr {
                let vec: Vec<f32> = item["embedding"]
                    .as_array()
                    .ok_or_else(|| anyhow!("Missing embedding vector"))?
                    .iter()
                    .filter_map(|x| x.as_f64().map(|f| f as f32))
                    .collect();
                out.push(vec);
            }
            Ok(out)
        }
        AiProviderKind::Gemini => {
            let base = profile.base_url.trim_end_matches('/');
            let mut out = Vec::with_capacity(inputs.len());
            for text in inputs {
                let url = format!(
                    "{base}/v1beta/models/{}:embedContent?key={}",
                    profile.embedding_model,
                    profile.api_key.trim()
                );
                let resp = client
                    .post(&url)
                    .json(&json!({"content": {"parts": [{"text": text}]}}))
                    .send()
                    .await?;
                if !resp.status().is_success() {
                    let st = resp.status();
                    let txt = resp.text().await.unwrap_or_default();
                    return Err(anyhow!("Gemini Embedding 错误 HTTP {st}: {txt}"));
                }
                let v: Value = resp.json().await?;
                let vec: Vec<f32> = v["embedding"]["values"]
                    .as_array()
                    .ok_or_else(|| anyhow!("Missing Gemini embedding values"))?
                    .iter()
                    .filter_map(|x| x.as_f64().map(|f| f as f32))
                    .collect();
                out.push(vec);
            }
            Ok(out)
        }
    }
}
