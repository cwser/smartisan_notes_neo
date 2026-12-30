use std::collections::HashSet;
use std::time::Duration;

use anyhow::{Context, Result, ensure};
use futures::StreamExt;
use reqwest::{Client, StatusCode};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use url::Url;

use crate::web_search::{
    extract_search_query, inject_search_context, search_bing_rss, validate_http_url,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum AiProviderKind {
    #[default]
    OpenAiCompatible,
    Anthropic,
    Gemini,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, Default, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum ReasoningEffort {
    #[default]
    Auto,
    Low,
    Medium,
    High,
    Max,
}

impl ReasoningEffort {
    fn budget(self) -> u32 {
        match self {
            Self::Auto => 0,
            Self::Low => 1024,
            Self::Medium => 4096,
            Self::High => 8192,
            Self::Max => 16384,
        }
    }

    fn as_str(self) -> &'static str {
        match self {
            Self::Auto => "auto",
            Self::Low => "low",
            Self::Medium => "medium",
            Self::High => "high",
            Self::Max => "max",
        }
    }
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
    pub reasoning_effort: ReasoningEffort,
    pub web_search: bool,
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
            reasoning_effort: ReasoningEffort::Auto,
            web_search: false,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AiChatMessage {
    pub role: String,
    pub content: String,
    #[serde(default, skip_serializing)]
    pub images: Vec<String>,
}

impl AiChatMessage {
    fn parts(&self, provider: AiProviderKind) -> Value {
        use AiProviderKind::*;
        if self.images.is_empty() && !matches!(provider, Gemini) {
            return json!(self.content);
        }
        let mut parts = vec![match provider {
            Gemini => json!({"text": self.content}),
            _ => json!({"type":"text", "text":self.content}),
        }];
        for data in &self.images {
            parts.push(match provider {
                OpenAiCompatible => json!({"type":"image_url", "image_url":{"url":format!("data:image/jpeg;base64,{data}")}}),
                Anthropic => json!({"type":"image", "source":{"type":"base64","media_type":"image/jpeg","data":data}}),
                Gemini => json!({"inlineData":{"mimeType":"image/jpeg","data":data}}),
            });
        }
        Value::Array(parts)
    }

    fn responses_content(&self) -> Value {
        if self.images.is_empty() {
            return json!(self.content);
        }
        let mut parts = vec![json!({"type": "input_text", "text": self.content})];
        for data in &self.images {
            parts.push(json!({
                "type": "input_image",
                "image_url": format!("data:image/jpeg;base64,{data}")
            }));
        }
        Value::Array(parts)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AiWebSource {
    pub title: String,
    pub url: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AiStreamChunk {
    Status(String),
    Thinking(String),
    Text(String),
    Sources(Vec<AiWebSource>),
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct AiStreamResult {
    pub text: String,
    pub thinking: String,
    pub sources: Vec<AiWebSource>,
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
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(120))
        .connect_timeout(Duration::from_secs(15))
        .build()?)
}

pub async fn stream_ai_write(
    profile: &AiProfile,
    action: &AiWriteAction,
    selected_text: &str,
    emit: impl FnMut(&str),
) -> Result<String> {
    let mut write_profile = profile.clone();
    write_profile.web_search = false;
    let user_prompt = format!(
        "{}\n\n待处理内容：\n{}",
        action.instruction(),
        selected_text
    );
    let messages = vec![
        AiChatMessage {
            role: "system".to_string(),
            images: vec![],
            content:
                "你是锤子便签 Neo 内置的私人写作助手，擅长中文审美、精炼表达与清晰 Markdown 排版。"
                    .to_string(),
        },
        AiChatMessage {
            role: "user".to_string(),
            content: user_prompt,
            images: vec![],
        },
    ];
    stream_chat(&write_profile, &messages, emit).await
}

pub(crate) fn validate_endpoint(profile: &AiProfile) -> Result<reqwest::Url> {
    let url = reqwest::Url::parse(&profile.base_url).context("请填写有效的 AI 地址")?;
    let local = matches!(url.host_str(), Some("localhost" | "127.0.0.1" | "[::1]"));
    ensure!(
        url.username().is_empty()
            && url.password().is_none()
            && url.query().is_none()
            && url.fragment().is_none()
            && (url.scheme() == "https" || (local && url.scheme() == "http")),
        "请使用 HTTPS 或本机 AI 地址，不要在地址里填写密钥"
    );
    ensure!(
        local || !profile.api_key.trim().is_empty(),
        "请填写 API Key"
    );
    Ok(url)
}

fn siliconflow(host: Option<&str>) -> bool {
    matches!(host, Some("api.siliconflow.cn" | "api.siliconflow.com"))
}

fn openrouter(host: Option<&str>) -> bool {
    matches!(host, Some("openrouter.ai" | "api.openrouter.ai"))
}

fn dashscope(host: Option<&str>) -> bool {
    matches!(
        host,
        Some("dashscope.aliyuncs.com" | "dashscope-intl.aliyuncs.com")
    )
}

fn zhipu(host: Option<&str>) -> bool {
    matches!(host, Some("open.bigmodel.cn"))
}

fn is_fallback_http_status(status: StatusCode) -> bool {
    matches!(
        status,
        StatusCode::BAD_REQUEST
            | StatusCode::NOT_FOUND
            | StatusCode::METHOD_NOT_ALLOWED
            | StatusCode::UNPROCESSABLE_ENTITY
    )
}

pub async fn list_models(profile: &AiProfile) -> Result<Vec<String>> {
    Ok(model_catalog(profile).await?.into_keys().collect())
}

// Endpoints can advertise a combined context window or just an input ceiling.
// Treat either as a ceiling and keep an output reserve on the client.
fn model_window(item: &Value) -> Option<u64> {
    [
        "context_length",
        "context_window",
        "max_context_length",
        "max_model_len",
        "inputTokenLimit",
        "max_input_tokens",
        "max_input_length",
    ]
    .into_iter()
    .map(|field| &item[field])
    .chain([
        &item["top_provider"]["context_length"],
        &item["limits"]["context_window"],
    ])
    .filter_map(|v| v.as_u64().or_else(|| v.as_str()?.trim().parse().ok()))
    .filter(|n| (1..=100_000_000).contains(n))
    .min()
}

pub async fn model_catalog(
    profile: &AiProfile,
) -> Result<std::collections::BTreeMap<String, Option<u64>>> {
    use AiProviderKind::*;
    let endpoint = validate_endpoint(profile)?;
    let base = profile.base_url.trim_end_matches('/');
    let path = match profile.kind {
        OpenAiCompatible => "models",
        Anthropic => "v1/models",
        Gemini => "v1beta/models",
    };
    let client = http_client()?;
    let mut models = std::collections::BTreeMap::new();
    let mut cursors = std::collections::HashSet::new();
    let mut cursor = String::new();
    loop {
        let mut req = client
            .get(format!("{base}/{path}"))
            .timeout(Duration::from_secs(20));
        let key = profile.api_key.trim();
        match profile.kind {
            OpenAiCompatible => {
                if !key.is_empty() {
                    req = req.bearer_auth(key);
                }
                if siliconflow(endpoint.host_str()) {
                    req = req.query(&[("sub_type", "chat")]);
                }
            }
            Anthropic => {
                req = req
                    .header("x-api-key", key)
                    .header("anthropic-version", "2023-06-01")
                    .query(&[("limit", "100")]);
                if !cursor.is_empty() {
                    req = req.query(&[("after_id", &cursor)]);
                }
            }
            Gemini => {
                req = req
                    .header("x-goog-api-key", key)
                    .query(&[("pageSize", "1000")]);
                if !cursor.is_empty() {
                    req = req.query(&[("pageToken", &cursor)]);
                }
            }
        }
        let mut resp = req.send().await.context("连接失败，请检查网络和接口地址")?;
        ensure!(
            resp.status().is_success(),
            "模型列表返回 HTTP {}，请检查地址和密钥，或手动填写模型",
            resp.status().as_u16()
        );
        let mut bytes = Vec::new();
        while let Some(chunk) = resp.chunk().await.context("模型列表传输中断")? {
            ensure!(bytes.len() + chunk.len() <= 8 * 1024 * 1024, "模型列表过大");
            bytes.extend_from_slice(&chunk);
        }
        let json: Value = serde_json::from_slice(&bytes).context("模型列表格式不正确")?;
        let gemini = profile.kind == Gemini;
        let items = json[if gemini { "models" } else { "data" }]
            .as_array()
            .context("未找到模型列表，可手动填写模型")?;
        for item in items {
            if gemini
                && item["supportedGenerationMethods"]
                    .as_array()
                    .is_some_and(|methods| !methods.iter().any(|m| m == "generateContent"))
            {
                continue;
            }
            if let Some(id) = item[if gemini { "name" } else { "id" }].as_str() {
                let id = id.trim();
                let id = if gemini {
                    id.strip_prefix("models/").unwrap_or(id)
                } else {
                    id
                };
                if !id.is_empty() && id.len() <= 512 && !id.contains(char::is_control) {
                    let window = model_window(item);
                    models
                        .entry(id.to_owned())
                        .and_modify(|old: &mut Option<u64>| {
                            *old = old.iter().chain(window.iter()).copied().min();
                        })
                        .or_insert(window);
                }
            }
        }
        let next = match profile.kind {
            Anthropic if json["has_more"] == true => json["last_id"].as_str(),
            Gemini => json["nextPageToken"].as_str(),
            _ => None,
        };
        let Some(next) = next.filter(|s| !s.is_empty()) else {
            break;
        };
        ensure!(
            cursors.len() < 20 && cursors.insert(next.to_owned()),
            "模型列表分页异常"
        );
        cursor = next.to_owned();
    }
    ensure!(!models.is_empty(), "暂无可用模型，请检查密钥权限或手动填写");
    Ok(models)
}

pub async fn stream_chat(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    mut emit: impl FnMut(&str),
) -> Result<String> {
    let result = stream_chat_events(profile, messages, |chunk| {
        if let AiStreamChunk::Text(delta) = chunk {
            emit(&delta);
        }
    })
    .await?;
    Ok(result.text)
}

pub async fn stream_chat_events(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    mut emit: impl FnMut(AiStreamChunk),
) -> Result<AiStreamResult> {
    let endpoint = validate_endpoint(profile)?;
    ensure!(!profile.chat_model.trim().is_empty(), "请填写模型名称");
    for message in messages {
        ensure!(
            message.images.is_empty() || message.role == "user",
            "图片只能随问题发送"
        );
        ensure!(
            message.images.len() <= 6
                && message.images.iter().map(String::len).sum::<usize>() <= 16 * 1024 * 1024,
            "图片过大，请减少附件"
        );
    }
    match profile.kind {
        AiProviderKind::OpenAiCompatible => {
            stream_openai_compatible(profile, endpoint.host_str(), messages, &mut emit).await
        }
        AiProviderKind::Anthropic => stream_anthropic(profile, messages, &mut emit).await,
        AiProviderKind::Gemini => stream_gemini(profile, messages, &mut emit).await,
    }
}

async fn run_client_web_search(
    messages: &[AiChatMessage],
    emit: &mut impl FnMut(AiStreamChunk),
) -> (Vec<AiChatMessage>, Vec<AiWebSource>) {
    let Some(query) = extract_search_query(messages) else {
        return (messages.to_vec(), Vec::new());
    };
    emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
    match search_bing_rss(&query, 5).await {
        Ok(snippets) if !snippets.is_empty() => {
            let enriched = inject_search_context(messages, &snippets);
            let sources: Vec<AiWebSource> = snippets.into_iter().map(|s| s.into_source()).collect();
            emit(AiStreamChunk::Sources(sources.clone()));
            (enriched, sources)
        }
        _ => (messages.to_vec(), Vec::new()),
    }
}

fn openai_body(
    profile: &AiProfile,
    host: Option<&str>,
    messages: &[AiChatMessage],
    native_web_search: bool,
) -> Value {
    use ReasoningEffort::*;
    let messages: Vec<_> = messages
        .iter()
        .map(|m| json!({"role":m.role,"content":m.parts(AiProviderKind::OpenAiCompatible)}))
        .collect();
    let mut body = json!({"model":profile.chat_model,"messages":messages,"stream":true});
    let effort = profile.reasoning_effort;
    let model = profile.chat_model.to_ascii_lowercase();
    let openai = host == Some("api.openai.com");
    if effort == Auto {
        if !openai
            || !(model.starts_with("gpt-5") || model.starts_with("gpt-6") || model.starts_with('o'))
        {
            body["temperature"] = json!(profile.temperature);
        }
    } else if siliconflow(host) {
        body["enable_thinking"] = json!(true);
        if model.contains("deepseek-v4") || model.contains("glm-5.2") {
            body["reasoning_effort"] = json!(if effort == Max { "max" } else { "high" });
        } else {
            body["thinking_budget"] = json!(effort.budget());
        }
    } else if host == Some("api.deepseek.com") {
        body["thinking"] = json!({"type":"enabled"});
        body["reasoning_effort"] = json!(if effort == Max { "max" } else { "high" });
    } else if dashscope(host) {
        body["enable_thinking"] = json!(true);
        body["thinking_budget"] = json!(effort.budget());
    } else if zhipu(host) {
        body["thinking"] = json!({"type": "enabled"});
    } else if openrouter(host) {
        body["reasoning"] = json!({"effort": effort});
    } else {
        body["reasoning_effort"] = json!(effort);
    }

    if native_web_search {
        if openrouter(host) {
            body["plugins"] = json!([{"id": "web"}]);
        } else if dashscope(host) {
            body["enable_search"] = json!(true);
        } else if zhipu(host) {
            body["tools"] = json!([{
                "type": "web_search",
                "web_search": {"enable": true, "search_result": true}
            }]);
        }
    }

    if openai {
        body["max_completion_tokens"] = json!(profile.max_tokens.saturating_add(effort.budget()));
    } else if effort != Auto {
        body["max_tokens"] = json!(profile.max_tokens.saturating_add(effort.budget().min(6144)));
    } else {
        body["max_tokens"] = json!(profile.max_tokens);
    }
    body
}

fn responses_api_url(base_url: &str, host: Option<&str>) -> String {
    let base = base_url.trim_end_matches('/');
    if host == Some("api.deepseek.com") {
        let root = base.strip_suffix("/v1").unwrap_or(base);
        format!("{root}/responses")
    } else {
        format!("{base}/responses")
    }
}

fn responses_api_body(
    profile: &AiProfile,
    host: Option<&str>,
    messages: &[AiChatMessage],
) -> Value {
    use ReasoningEffort::*;
    let instructions = messages
        .iter()
        .filter(|m| m.role == "system")
        .map(|m| m.content.as_str())
        .collect::<Vec<_>>()
        .join("\n");
    let input: Vec<Value> = messages
        .iter()
        .filter(|m| m.role != "system")
        .map(|m| {
            json!({
                "role": m.role,
                "content": m.responses_content(),
            })
        })
        .collect();
    let effort = profile.reasoning_effort;
    let mut body = json!({
        "model": profile.chat_model,
        "input": input,
        "stream": true,
        "tools": [{"type": "web_search"}],
        "max_output_tokens": profile.max_tokens.saturating_add(effort.budget()),
    });
    if !instructions.is_empty() {
        body["instructions"] = json!(instructions);
    }
    if effort != Auto {
        if host == Some("api.deepseek.com") {
            body["thinking"] = json!({"type": "enabled"});
        } else {
            let mapped = if effort == Max {
                "high"
            } else {
                effort.as_str()
            };
            body["reasoning"] = json!({"effort": mapped, "summary": "auto"});
        }
    } else {
        let model = profile.chat_model.to_ascii_lowercase();
        let is_reasoning_only = host == Some("api.openai.com")
            && (model.starts_with("gpt-5") || model.starts_with("gpt-6") || model.starts_with('o'));
        if !is_reasoning_only {
            body["temperature"] = json!(profile.temperature);
        }
    }
    body
}

async fn send_openai_chat(
    profile: &AiProfile,
    host: Option<&str>,
    messages: &[AiChatMessage],
    native_web_search: bool,
) -> Result<reqwest::Response> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!("{base}/chat/completions");
    let client = http_client()?;
    let mut req = client
        .post(&url)
        .json(&openai_body(profile, host, messages, native_web_search));
    if !profile.api_key.trim().is_empty() {
        req = req.bearer_auth(profile.api_key.trim());
    }
    req.send().await.context("连接失败，请检查网络和接口地址")
}

async fn stream_openai_compatible(
    profile: &AiProfile,
    host: Option<&str>,
    messages: &[AiChatMessage],
    emit: &mut impl FnMut(AiStreamChunk),
) -> Result<AiStreamResult> {
    if profile.web_search {
        // 1. Official Responses API native web search for OpenAI and DeepSeek.
        if matches!(host, Some("api.openai.com" | "api.deepseek.com")) {
            let url = responses_api_url(&profile.base_url, host);
            let client = http_client()?;
            let mut req = client
                .post(&url)
                .json(&responses_api_body(profile, host, messages));
            if !profile.api_key.trim().is_empty() {
                req = req.bearer_auth(profile.api_key.trim());
            }
            emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
            let resp = req.send().await.context("连接失败，请检查网络和接口地址")?;
            if resp.status().is_success() {
                return read_sse(resp, StreamWireKind::OpenAiResponses, Vec::new(), emit).await;
            }
            if !is_fallback_http_status(resp.status()) {
                return read_sse(resp, StreamWireKind::OpenAiResponses, Vec::new(), emit).await;
            }
            // Fall through to universal client-side search if this endpoint/model doesn't support Responses API.
        } else if openrouter(host) || dashscope(host) || zhipu(host) {
            // 2. Native Chat Completions search flags for OpenRouter / DashScope / Zhipu.
            emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
            let resp = send_openai_chat(profile, host, messages, true).await?;
            if resp.status().is_success() || !is_fallback_http_status(resp.status()) {
                return read_sse(resp, StreamWireKind::OpenAiChat, Vec::new(), emit).await;
            }
        }

        // 3. Universal client-side web search (SiliconFlow, TokenRhythm, Ollama, custom, or fallback).
        let (enriched, pre_sources) = run_client_web_search(messages, emit).await;
        let resp = send_openai_chat(profile, host, &enriched, false).await?;
        return read_sse(resp, StreamWireKind::OpenAiChat, pre_sources, emit).await;
    }

    let resp = send_openai_chat(profile, host, messages, false).await?;
    read_sse(resp, StreamWireKind::OpenAiChat, Vec::new(), emit).await
}

fn anthropic_body(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    native_web_search: bool,
) -> Value {
    let system_msg = messages
        .iter()
        .filter(|m| m.role == "system")
        .map(|m| m.content.as_str())
        .collect::<Vec<_>>()
        .join("\n");
    let convo: Vec<Value> = messages
        .iter()
        .filter(|m| m.role != "system")
        .map(|m| json!({"role": m.role, "content": m.parts(AiProviderKind::Anthropic)}))
        .collect();

    let mut body = json!({
        "model": profile.chat_model,
        "max_tokens": profile.max_tokens,
        "system": system_msg,
        "messages": convo,
        "stream": true
    });
    if profile.reasoning_effort != ReasoningEffort::Auto {
        body["output_config"] = json!({"effort": profile.reasoning_effort});
        body["thinking"] = json!({"type":"adaptive"});
        body["max_tokens"] = json!(
            profile
                .max_tokens
                .saturating_add(profile.reasoning_effort.budget())
        );
    }
    if native_web_search {
        body["tools"] = json!([{
            "type": "web_search_20250305",
            "name": "web_search",
            "max_uses": 5
        }]);
    }
    body
}

async fn send_anthropic(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    native_web_search: bool,
) -> Result<reqwest::Response> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!("{base}/v1/messages");
    http_client()?
        .post(&url)
        .header("x-api-key", profile.api_key.trim())
        .header("anthropic-version", "2023-06-01")
        .json(&anthropic_body(profile, messages, native_web_search))
        .send()
        .await
        .context("无法连接 Claude 接口")
}

async fn stream_anthropic(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    emit: &mut impl FnMut(AiStreamChunk),
) -> Result<AiStreamResult> {
    if profile.web_search {
        let resp = send_anthropic(profile, messages, true).await?;
        if resp.status().is_success() || !is_fallback_http_status(resp.status()) {
            return read_sse(resp, StreamWireKind::Anthropic, Vec::new(), emit).await;
        }
        let (enriched, pre_sources) = run_client_web_search(messages, emit).await;
        let fallback_resp = send_anthropic(profile, &enriched, false).await?;
        return read_sse(fallback_resp, StreamWireKind::Anthropic, pre_sources, emit).await;
    }

    let resp = send_anthropic(profile, messages, false).await?;
    read_sse(resp, StreamWireKind::Anthropic, Vec::new(), emit).await
}

fn gemini_body(profile: &AiProfile, messages: &[AiChatMessage], native_web_search: bool) -> Value {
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
            let role = if m.role == "assistant" {
                "model"
            } else {
                "user"
            };
            json!({"role": role, "parts": m.parts(AiProviderKind::Gemini)})
        })
        .collect();

    let mut body = json!({
        "contents": contents,
        "generationConfig": {
            "temperature": profile.temperature,
            "maxOutputTokens": profile.max_tokens
        }
    });
    let effort = profile.reasoning_effort;
    if effort != ReasoningEffort::Auto {
        body["generationConfig"]["thinkingConfig"] = if profile.chat_model.starts_with("gemini-2.5")
        {
            json!({"thinkingBudget": effort.budget(), "includeThoughts": true})
        } else {
            json!({"thinkingLevel": effort, "includeThoughts": true})
        };
        body["generationConfig"]["maxOutputTokens"] =
            json!(profile.max_tokens.saturating_add(effort.budget()));
    }
    if native_web_search {
        body["tools"] = json!([{"google_search": {}}]);
    }
    if !system_text.is_empty() {
        body["systemInstruction"] = json!({"parts": [{"text": system_text}]});
    }
    body
}

async fn send_gemini(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    native_web_search: bool,
) -> Result<reqwest::Response> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!(
        "{base}/v1beta/models/{}:streamGenerateContent?alt=sse",
        profile.chat_model
    );
    http_client()?
        .post(&url)
        .header("x-goog-api-key", profile.api_key.trim())
        .json(&gemini_body(profile, messages, native_web_search))
        .send()
        .await
        .context("无法连接 Gemini 接口")
}

async fn stream_gemini(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    emit: &mut impl FnMut(AiStreamChunk),
) -> Result<AiStreamResult> {
    if profile.web_search {
        emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
        let resp = send_gemini(profile, messages, true).await?;
        if resp.status().is_success() || !is_fallback_http_status(resp.status()) {
            return read_sse(resp, StreamWireKind::Gemini, Vec::new(), emit).await;
        }
        let (enriched, pre_sources) = run_client_web_search(messages, emit).await;
        let fallback_resp = send_gemini(profile, &enriched, false).await?;
        return read_sse(fallback_resp, StreamWireKind::Gemini, pre_sources, emit).await;
    }

    let resp = send_gemini(profile, messages, false).await?;
    read_sse(resp, StreamWireKind::Gemini, Vec::new(), emit).await
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum StreamWireKind {
    OpenAiChat,
    OpenAiResponses,
    Anthropic,
    Gemini,
}

async fn read_sse(
    resp: reqwest::Response,
    kind: StreamWireKind,
    initial_sources: Vec<AiWebSource>,
    emit: &mut impl FnMut(AiStreamChunk),
) -> Result<AiStreamResult> {
    ensure!(
        resp.status().is_success(),
        "AI 接口返回 HTTP {}，请检查地址、密钥和模型，或将推理强度设为自动",
        resp.status()
    );
    let mut stream = resp.bytes_stream();
    let mut decoder = SseDecoder::with_sources(initial_sources);
    while let Some(chunk) = stream.next().await {
        if decoder.push(&chunk?, kind, emit)? {
            break;
        }
    }
    if !decoder.pending.is_empty() {
        decoder.push(b"\n", kind, emit)?;
    }
    decoder.finish(emit);
    ensure!(
        !decoder.full.trim().is_empty(),
        "模型没有返回正文，请检查接口的流式响应格式"
    );
    Ok(AiStreamResult {
        text: decoder.full,
        thinking: decoder.thinking,
        sources: decoder.sources,
    })
}

#[derive(Default)]
enum ThinkTagState {
    #[default]
    PendingStart,
    InThink,
    Plain {
        strip_leading_newlines: bool,
    },
}

#[derive(Default)]
struct ThinkTagSplitter {
    state: ThinkTagState,
    buf: String,
}

impl ThinkTagSplitter {
    fn trailing_close_prefix_len(s: &str) -> usize {
        const CLOSE: &str = "</think>";
        let max = s.len().min(CLOSE.len() - 1);
        for len in (1..=max).rev() {
            let start = s.len() - len;
            if s.is_char_boundary(start) && CLOSE.starts_with(&s[start..]) {
                return len;
            }
        }
        0
    }

    fn push(&mut self, delta: &str, emit: &mut impl FnMut(bool, &str)) {
        if delta.is_empty() {
            return;
        }
        match &mut self.state {
            ThinkTagState::Plain {
                strip_leading_newlines,
            } => {
                if *strip_leading_newlines {
                    let trimmed = delta.trim_start_matches(['\r', '\n']);
                    if !trimmed.is_empty() {
                        *strip_leading_newlines = false;
                        emit(false, trimmed);
                    }
                } else {
                    emit(false, delta);
                }
            }
            ThinkTagState::PendingStart => {
                const OPEN: &str = "<think>";
                self.buf.push_str(delta);
                let trimmed = self.buf.trim_start();
                if trimmed.is_empty() {
                    if self.buf.len() > 32 {
                        let flushed = std::mem::take(&mut self.buf);
                        self.state = ThinkTagState::Plain {
                            strip_leading_newlines: false,
                        };
                        emit(false, &flushed);
                    }
                    return;
                }
                if let Some(rest) = trimmed.strip_prefix(OPEN) {
                    let rest = rest.to_string();
                    self.buf.clear();
                    self.state = ThinkTagState::InThink;
                    self.feed_in_think(&rest, emit);
                } else if !OPEN.starts_with(trimmed) {
                    let flushed = std::mem::take(&mut self.buf);
                    self.state = ThinkTagState::Plain {
                        strip_leading_newlines: false,
                    };
                    emit(false, &flushed);
                }
            }
            ThinkTagState::InThink => {
                self.feed_in_think(delta, emit);
            }
        }
    }

    fn feed_in_think(&mut self, delta: &str, emit: &mut impl FnMut(bool, &str)) {
        const CLOSE: &str = "</think>";
        self.buf.push_str(delta);
        if let Some(idx) = self.buf.find(CLOSE) {
            let thought = self.buf[..idx].to_string();
            let after = self.buf[idx + CLOSE.len()..].to_string();
            self.buf.clear();
            if !thought.is_empty() {
                emit(true, &thought);
            }
            let trimmed_after = after.trim_start_matches(['\r', '\n']);
            if trimmed_after.is_empty() {
                self.state = ThinkTagState::Plain {
                    strip_leading_newlines: true,
                };
            } else {
                self.state = ThinkTagState::Plain {
                    strip_leading_newlines: false,
                };
                emit(false, trimmed_after);
            }
        } else {
            let keep = Self::trailing_close_prefix_len(&self.buf);
            let flush_len = self.buf.len() - keep;
            if flush_len > 0 {
                let thought = self.buf[..flush_len].to_string();
                self.buf.drain(..flush_len);
                emit(true, &thought);
            }
        }
    }

    fn finish(&mut self, emit: &mut impl FnMut(bool, &str)) {
        if self.buf.is_empty() {
            return;
        }
        let leftover = std::mem::take(&mut self.buf);
        match self.state {
            ThinkTagState::InThink => emit(true, &leftover),
            ThinkTagState::PendingStart | ThinkTagState::Plain { .. } => emit(false, &leftover),
        }
    }
}

#[derive(Default)]
struct SseDecoder {
    pending: Vec<u8>,
    full: String,
    thinking: String,
    sources: Vec<AiWebSource>,
    seen_urls: HashSet<String>,
    think_splitter: ThinkTagSplitter,
    emitted_search_status: bool,
}

impl SseDecoder {
    fn with_sources(initial: Vec<AiWebSource>) -> Self {
        let mut decoder = Self::default();
        for src in initial {
            decoder.record_source(&src.title, &src.url);
        }
        decoder
    }

    fn record_source(&mut self, raw_title: &str, raw_url: &str) -> bool {
        let Some(url) = validate_http_url(raw_url) else {
            return false;
        };
        if !self.seen_urls.insert(url.clone()) {
            return false;
        }
        let title = raw_title.trim();
        let final_title = if title.is_empty() {
            Url::parse(&url)
                .ok()
                .and_then(|u| u.host_str().map(str::to_string))
                .unwrap_or_else(|| url.clone())
        } else {
            title.to_string()
        };
        self.sources.push(AiWebSource {
            title: final_title,
            url,
        });
        true
    }

    fn harvest_annotations(&mut self, list: Option<&Vec<Value>>) -> bool {
        let Some(items) = list else {
            return false;
        };
        let mut added = false;
        for item in items {
            if item["type"] == "url_citation" {
                let target = if item.get("url_citation").is_some() {
                    &item["url_citation"]
                } else {
                    item
                };
                if let Some(url) = target["url"].as_str() {
                    let title = target["title"].as_str().unwrap_or("");
                    added |= self.record_source(title, url);
                }
            }
        }
        added
    }

    fn finish(&mut self, emit: &mut impl FnMut(AiStreamChunk)) {
        let full = &mut self.full;
        let thinking = &mut self.thinking;
        self.think_splitter.finish(&mut |is_thinking, delta| {
            if is_thinking {
                thinking.push_str(delta);
                emit(AiStreamChunk::Thinking(delta.to_string()));
            } else {
                full.push_str(delta);
                emit(AiStreamChunk::Text(delta.to_string()));
            }
        });
    }

    fn push(
        &mut self,
        chunk: &[u8],
        kind: StreamWireKind,
        emit: &mut impl FnMut(AiStreamChunk),
    ) -> Result<bool> {
        for part in chunk.split_inclusive(|b| *b == b'\n') {
            self.pending.extend_from_slice(part);
            ensure!(self.pending.len() <= 4 * 1024 * 1024, "AI 响应行过长");
            if !part.ends_with(b"\n") {
                continue;
            }
            let line = std::mem::take(&mut self.pending);
            let Some(data) = std::str::from_utf8(&line)?
                .trim()
                .strip_prefix("data:")
                .map(str::trim)
            else {
                continue;
            };
            if data == "[DONE]" {
                return Ok(true);
            }
            if data.is_empty() {
                continue;
            }
            let event: Value = serde_json::from_str(data).context("AI 流式响应格式错误")?;
            if let Some(err) = event.get("error").filter(|v| !v.is_null()) {
                let msg = err["message"]
                    .as_str()
                    .filter(|s| !s.trim().is_empty())
                    .unwrap_or("AI 服务中断，请检查模型或额度");
                anyhow::bail!("{msg}");
            }
            let mut sources_changed = false;
            match kind {
                StreamWireKind::OpenAiChat => {
                    let delta = &event["choices"][0]["delta"];
                    if let Some(thought) = delta["reasoning_content"]
                        .as_str()
                        .or_else(|| delta["reasoning"].as_str())
                        && !thought.is_empty()
                    {
                        self.thinking.push_str(thought);
                        emit(AiStreamChunk::Thinking(thought.to_string()));
                    }
                    if let Some(content) = delta["content"].as_str()
                        && !content.is_empty()
                    {
                        let full = &mut self.full;
                        let thinking = &mut self.thinking;
                        self.think_splitter.push(content, &mut |is_thinking, s| {
                            if is_thinking {
                                thinking.push_str(s);
                                emit(AiStreamChunk::Thinking(s.to_string()));
                            } else {
                                full.push_str(s);
                                emit(AiStreamChunk::Text(s.to_string()));
                            }
                        });
                    }
                    sources_changed |= self.harvest_annotations(delta["annotations"].as_array());
                    sources_changed |= self.harvest_annotations(
                        event["choices"][0]["message"]["annotations"].as_array(),
                    );
                    if let Some(ws) = event["web_search"].as_array() {
                        for item in ws {
                            if let Some(url) =
                                item["link"].as_str().or_else(|| item["url"].as_str())
                            {
                                let title = item["title"].as_str().unwrap_or("");
                                sources_changed |= self.record_source(title, url);
                            }
                        }
                    }
                    if let Some(cites) = event["citations"].as_array() {
                        for item in cites {
                            if let Some(url) = item.as_str() {
                                sources_changed |= self.record_source("", url);
                            }
                        }
                    }
                }
                StreamWireKind::OpenAiResponses => {
                    let ev_type = event["type"].as_str().unwrap_or("");
                    match ev_type {
                        "response.reasoning_summary_text.delta"
                        | "response.reasoning_text.delta" => {
                            if let Some(thought) = event["delta"].as_str()
                                && !thought.is_empty()
                            {
                                self.thinking.push_str(thought);
                                emit(AiStreamChunk::Thinking(thought.to_string()));
                            }
                        }
                        "response.output_text.delta" => {
                            if let Some(delta) = event["delta"].as_str()
                                && !delta.is_empty()
                            {
                                self.full.push_str(delta);
                                emit(AiStreamChunk::Text(delta.to_string()));
                            }
                        }
                        "response.web_search_call.in_progress"
                        | "response.web_search_call.searching" => {
                            if !self.emitted_search_status {
                                self.emitted_search_status = true;
                                emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
                            }
                        }
                        "response.output_item.added" => {
                            if event["item"]["type"] == "web_search_call"
                                && !self.emitted_search_status
                            {
                                self.emitted_search_status = true;
                                emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
                            }
                        }
                        "response.output_text.annotation.added" => {
                            let ann = &event["annotation"];
                            if ann["type"] == "url_citation"
                                && let Some(url) = ann["url"].as_str()
                            {
                                let title = ann["title"].as_str().unwrap_or("");
                                sources_changed |= self.record_source(title, url);
                            }
                        }
                        "response.output_item.done" => {
                            if event["item"]["type"] == "web_search_call"
                                && let Some(srcs) = event["item"]["action"]["sources"].as_array()
                            {
                                for src in srcs {
                                    if let Some(url) = src["url"].as_str() {
                                        let title = src["title"].as_str().unwrap_or("");
                                        sources_changed |= self.record_source(title, url);
                                    }
                                }
                            }
                        }
                        "response.completed" => {
                            if let Some(outputs) = event["response"]["output"].as_array() {
                                for out in outputs {
                                    if let Some(contents) = out["content"].as_array() {
                                        for c in contents {
                                            sources_changed |= self
                                                .harvest_annotations(c["annotations"].as_array());
                                        }
                                    }
                                }
                            }
                            if sources_changed {
                                emit(AiStreamChunk::Sources(self.sources.clone()));
                            }
                            return Ok(true);
                        }
                        "response.failed" => {
                            let msg = event["response"]["error"]["message"]
                                .as_str()
                                .unwrap_or("AI 服务中断，请检查模型或额度");
                            anyhow::bail!("{msg}");
                        }
                        _ => {}
                    }
                }
                StreamWireKind::Anthropic => {
                    let ev_type = event["type"].as_str().unwrap_or("");
                    if ev_type == "message_stop" {
                        return Ok(true);
                    }
                    if ev_type == "content_block_start" {
                        let block = &event["content_block"];
                        if block["type"] == "server_tool_use"
                            && block["name"] == "web_search"
                            && !self.emitted_search_status
                        {
                            self.emitted_search_status = true;
                            emit(AiStreamChunk::Status("正在联网搜索…".to_string()));
                        } else if block["type"] == "web_search_tool_result"
                            && let Some(items) = block["content"].as_array()
                        {
                            for item in items {
                                if item["type"] == "web_search_result"
                                    && let Some(url) = item["url"].as_str()
                                {
                                    let title = item["title"].as_str().unwrap_or("");
                                    sources_changed |= self.record_source(title, url);
                                }
                            }
                        }
                    } else if ev_type == "content_block_delta" {
                        let delta = &event["delta"];
                        if let Some(thought) = delta["thinking"].as_str()
                            && !thought.is_empty()
                        {
                            self.thinking.push_str(thought);
                            emit(AiStreamChunk::Thinking(thought.to_string()));
                        }
                        if let Some(text) = delta["text"].as_str()
                            && !text.is_empty()
                        {
                            self.full.push_str(text);
                            emit(AiStreamChunk::Text(text.to_string()));
                        }
                        if let Some(url) = delta["citation"]["url"].as_str() {
                            let title = delta["citation"]["title"].as_str().unwrap_or("");
                            sources_changed |= self.record_source(title, url);
                        }
                    }
                }
                StreamWireKind::Gemini => {
                    let candidate = &event["candidates"][0];
                    if let Some(parts) = candidate["content"]["parts"].as_array() {
                        for part in parts {
                            if let Some(text) = part["text"].as_str()
                                && !text.is_empty()
                            {
                                if part["thought"] == true {
                                    self.thinking.push_str(text);
                                    emit(AiStreamChunk::Thinking(text.to_string()));
                                } else {
                                    self.full.push_str(text);
                                    emit(AiStreamChunk::Text(text.to_string()));
                                }
                            }
                        }
                    }
                    if let Some(chunks) =
                        candidate["groundingMetadata"]["groundingChunks"].as_array()
                    {
                        for chunk in chunks {
                            if let Some(url) = chunk["web"]["uri"].as_str() {
                                let title = chunk["web"]["title"].as_str().unwrap_or("");
                                sources_changed |= self.record_source(title, url);
                            }
                        }
                    }
                }
            }
            if sources_changed {
                emit(AiStreamChunk::Sources(self.sources.clone()));
            }
        }
        Ok(false)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preserves_chinese_and_emoji_across_packet_boundaries() -> Result<()> {
        for (kind, event) in [
            (
                StreamWireKind::OpenAiChat,
                json!({"choices":[{"delta":{"content":"便签🍀"}}]}),
            ),
            (
                StreamWireKind::Anthropic,
                json!({"type":"content_block_delta","delta":{"text":"便签🍀"}}),
            ),
            (
                StreamWireKind::Gemini,
                json!({"candidates":[{"content":{"parts":[{"text":"便"},{"text":"签🍀"}]}}]}),
            ),
        ] {
            let wire = format!("event: message\r\ndata: {event}\r\n\ndata: [DONE]\n");
            let mut out = String::new();
            let mut decoder = SseDecoder::default();
            for byte in wire.as_bytes().chunks(1) {
                decoder.push(byte, kind, &mut |chunk| {
                    if let AiStreamChunk::Text(s) = chunk {
                        out.push_str(&s);
                    }
                })?;
            }
            decoder.finish(&mut |chunk| {
                if let AiStreamChunk::Text(s) = chunk {
                    out.push_str(&s);
                }
            });
            assert_eq!(out, "便签🍀");
            assert_eq!(out, decoder.full);
        }
        Ok(())
    }

    #[test]
    fn decodes_thinking_and_web_sources_for_all_providers() -> Result<()> {
        // 1. OpenAI-compatible reasoning_content + inline <think>
        let openai_wire = concat!(
            "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"先分析问题\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"最终结论\"}}]}\n\n",
            "data: [DONE]\n"
        );
        let mut dec = SseDecoder::default();
        dec.push(
            openai_wire.as_bytes(),
            StreamWireKind::OpenAiChat,
            &mut |_| {},
        )?;
        dec.finish(&mut |_| {});
        assert_eq!(dec.thinking, "先分析问题");
        assert_eq!(dec.full, "最终结论");

        // 2. Inline <think>...</think> across 1-byte chunks (Ollama / local models)
        let inline_wire = "data: {\"choices\":[{\"delta\":{\"content\":\"<think>步骤一🍀</think>\\n\\n正文内容\"}}]}\n\ndata: [DONE]\n";
        let mut dec2 = SseDecoder::default();
        for b in inline_wire.as_bytes().chunks(1) {
            dec2.push(b, StreamWireKind::OpenAiChat, &mut |_| {})?;
        }
        dec2.finish(&mut |_| {});
        assert_eq!(dec2.thinking, "步骤一🍀");
        assert_eq!(dec2.full, "正文内容");

        // 3. Anthropic thinking + web_search_tool_result
        let claude_wire = concat!(
            "data: {\"type\":\"content_block_start\",\"content_block\":{\"type\":\"server_tool_use\",\"name\":\"web_search\"}}\n\n",
            "data: {\"type\":\"content_block_start\",\"content_block\":{\"type\":\"web_search_tool_result\",\"content\":[{\"type\":\"web_search_result\",\"title\":\"Anthropic Docs\",\"url\":\"https://docs.anthropic.com\"}]}}\n\n",
            "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"thinking_delta\",\"thinking\":\"核对来源\"}}\n\n",
            "data: {\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"结论\"}}\n\n",
            "data: {\"type\":\"message_stop\"}\n\n"
        );
        let mut dec3 = SseDecoder::default();
        let mut statuses = Vec::new();
        dec3.push(
            claude_wire.as_bytes(),
            StreamWireKind::Anthropic,
            &mut |c| {
                if let AiStreamChunk::Status(s) = c {
                    statuses.push(s);
                }
            },
        )?;
        assert_eq!(statuses, vec!["正在联网搜索…"]);
        assert_eq!(dec3.thinking, "核对来源");
        assert_eq!(dec3.full, "结论");
        assert_eq!(dec3.sources.len(), 1);
        assert_eq!(dec3.sources[0].url, "https://docs.anthropic.com");

        // 4. Gemini thoughts + groundingMetadata
        let gemini_wire = concat!(
            "data: {\"candidates\":[{\"content\":{\"parts\":[{\"thought\":true,\"text\":\"推理过程\"},{\"text\":\"答案\"}]},\"groundingMetadata\":{\"groundingChunks\":[{\"web\":{\"title\":\"Google\",\"uri\":\"https://ai.google.dev\"}}]}}]}\n\n",
            "data: [DONE]\n"
        );
        let mut dec4 = SseDecoder::default();
        dec4.push(gemini_wire.as_bytes(), StreamWireKind::Gemini, &mut |_| {})?;
        assert_eq!(dec4.thinking, "推理过程");
        assert_eq!(dec4.full, "答案");
        assert_eq!(dec4.sources.len(), 1);
        assert_eq!(dec4.sources[0].title, "Google");

        // 5. OpenAI / DeepSeek Responses API
        let resp_wire = concat!(
            "data: {\"type\":\"response.web_search_call.searching\"}\n\n",
            "data: {\"type\":\"response.reasoning_summary_text.delta\",\"delta\":\"检索摘要\"}\n\n",
            "data: {\"type\":\"response.output_text.delta\",\"delta\":\"最新消息\"}\n\n",
            "data: {\"type\":\"response.output_text.annotation.added\",\"annotation\":{\"type\":\"url_citation\",\"title\":\"OpenAI\",\"url\":\"https://openai.com\"}}\n\n",
            "data: {\"type\":\"response.completed\",\"response\":{\"output\":[]}}\n\n"
        );
        let mut dec5 = SseDecoder::default();
        let mut resp_statuses = Vec::new();
        let done = dec5.push(
            resp_wire.as_bytes(),
            StreamWireKind::OpenAiResponses,
            &mut |c| {
                if let AiStreamChunk::Status(s) = c {
                    resp_statuses.push(s);
                }
            },
        )?;
        assert!(done);
        assert_eq!(resp_statuses, vec!["正在联网搜索…"]);
        assert_eq!(dec5.thinking, "检索摘要");
        assert_eq!(dec5.full, "最新消息");
        assert_eq!(dec5.sources.len(), 1);
        assert_eq!(dec5.sources[0].url, "https://openai.com");
        Ok(())
    }

    #[test]
    fn builds_thinking_and_search_payloads_per_provider() {
        let msgs = vec![AiChatMessage {
            role: "user".into(),
            content: "今天有什么新闻".into(),
            images: vec![],
        }];
        let mut gemini = AiProfile {
            kind: AiProviderKind::Gemini,
            base_url: "https://generativelanguage.googleapis.com".into(),
            chat_model: "gemini-2.5-flash".into(),
            reasoning_effort: ReasoningEffort::High,
            web_search: true,
            ..Default::default()
        };
        let g_body = gemini_body(&gemini, &msgs, true);
        assert_eq!(
            g_body["generationConfig"]["thinkingConfig"]["includeThoughts"],
            true
        );
        assert_eq!(g_body["tools"][0]["google_search"], json!({}));

        gemini.kind = AiProviderKind::Anthropic;
        let a_body = anthropic_body(&gemini, &msgs, true);
        assert_eq!(a_body["tools"][0]["type"], "web_search_20250305");
        assert_eq!(a_body["thinking"]["type"], "adaptive");

        let ds = AiProfile {
            base_url: "https://api.deepseek.com/v1".into(),
            chat_model: "deepseek-chat".into(),
            reasoning_effort: ReasoningEffort::High,
            web_search: true,
            ..Default::default()
        };
        assert_eq!(
            responses_api_url(&ds.base_url, Some("api.deepseek.com")),
            "https://api.deepseek.com/responses"
        );
        let r_body = responses_api_body(&ds, Some("api.deepseek.com"), &msgs);
        assert_eq!(r_body["tools"][0]["type"], "web_search");
        assert_eq!(r_body["thinking"]["type"], "enabled");
    }
}

#[test]
fn provider_image_parts() {
    let m = AiChatMessage {
        role: "user".into(),
        content: "照片".into(),
        images: vec!["abc".into()],
    };
    assert_eq!(
        m.parts(AiProviderKind::Gemini)[1]["inlineData"]["data"],
        "abc"
    );
    assert_eq!(
        m.parts(AiProviderKind::Anthropic)[1]["source"]["media_type"],
        "image/jpeg"
    );
    assert_eq!(
        m.parts(AiProviderKind::OpenAiCompatible)[1]["image_url"]["url"],
        "data:image/jpeg;base64,abc"
    );
}

#[test]
fn context_limits_are_discovered_without_guessing_from_model_names() {
    assert_eq!(
        model_window(&json!({"inputTokenLimit":1048576})),
        Some(1048576)
    );
    assert_eq!(
        model_window(&json!({"context_length":"500000","top_provider":{"context_length":300000}})),
        Some(300000)
    );
    assert_eq!(
        model_window(&json!({"id":"example-1m","max_tokens":1000})),
        None
    );
}
