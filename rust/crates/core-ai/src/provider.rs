use std::time::Duration;

use anyhow::{Context, Result, ensure};
use futures::StreamExt;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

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
    stream_chat(profile, &messages, emit).await
}

fn validate_endpoint(profile: &AiProfile) -> Result<reqwest::Url> {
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
    emit: impl FnMut(&str),
) -> Result<String> {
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
            stream_openai_compatible(profile, endpoint.host_str(), messages, emit).await
        }
        AiProviderKind::Anthropic => stream_anthropic(profile, messages, emit).await,
        AiProviderKind::Gemini => stream_gemini(profile, messages, emit).await,
    }
}

fn openai_body(profile: &AiProfile, host: Option<&str>, messages: &[AiChatMessage]) -> Value {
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
    } else {
        body["reasoning_effort"] = json!(effort);
    }
    if openai {
        body["max_completion_tokens"] = json!(profile.max_tokens.saturating_add(effort.budget()));
    } else {
        body["max_tokens"] = json!(profile.max_tokens);
    }
    body
}

async fn stream_openai_compatible(
    profile: &AiProfile,
    host: Option<&str>,
    messages: &[AiChatMessage],
    emit: impl FnMut(&str),
) -> Result<String> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!("{base}/chat/completions");
    let client = http_client()?;

    let mut req = client
        .post(&url)
        .json(&openai_body(profile, host, messages));
    if !profile.api_key.trim().is_empty() {
        req = req.bearer_auth(profile.api_key.trim());
    }

    let resp = req.send().await.context("连接失败，请检查网络和接口地址")?;
    read_sse(resp, AiProviderKind::OpenAiCompatible, emit).await
}

async fn stream_anthropic(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    emit: impl FnMut(&str),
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
    let resp = http_client()?
        .post(&url)
        .header("x-api-key", profile.api_key.trim())
        .header("anthropic-version", "2023-06-01")
        .json(&body)
        .send()
        .await
        .context("无法连接 Claude 接口")?;

    read_sse(resp, AiProviderKind::Anthropic, emit).await
}

async fn stream_gemini(
    profile: &AiProfile,
    messages: &[AiChatMessage],
    emit: impl FnMut(&str),
) -> Result<String> {
    let base = profile.base_url.trim_end_matches('/');
    let url = format!(
        "{base}/v1beta/models/{}:streamGenerateContent?alt=sse",
        profile.chat_model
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
            json!({"thinkingBudget":effort.budget()})
        } else {
            json!({"thinkingLevel":effort})
        };
        body["generationConfig"]["maxOutputTokens"] =
            json!(profile.max_tokens.saturating_add(effort.budget()));
    }
    if !system_text.is_empty() {
        body["systemInstruction"] = json!({"parts": [{"text": system_text}]});
    }

    let client = http_client()?;
    let resp = client
        .post(&url)
        .header("x-goog-api-key", profile.api_key.trim())
        .json(&body)
        .send()
        .await?;
    read_sse(resp, AiProviderKind::Gemini, emit).await
}

async fn read_sse(
    resp: reqwest::Response,
    kind: AiProviderKind,
    mut emit: impl FnMut(&str),
) -> Result<String> {
    ensure!(
        resp.status().is_success(),
        "AI 接口返回 HTTP {}，请检查地址、密钥和模型，或将推理强度设为自动",
        resp.status()
    );
    let mut stream = resp.bytes_stream();
    let mut decoder = SseDecoder::default();
    while let Some(chunk) = stream.next().await {
        if decoder.push(&chunk?, kind, &mut emit)? {
            break;
        }
    }
    if !decoder.pending.is_empty() {
        decoder.push(b"\n", kind, &mut emit)?;
    }
    ensure!(
        !decoder.full.trim().is_empty(),
        "模型没有返回正文，请检查接口的流式响应格式"
    );
    Ok(decoder.full)
}

#[derive(Default)]
struct SseDecoder {
    pending: Vec<u8>,
    full: String,
}

impl SseDecoder {
    fn push(
        &mut self,
        chunk: &[u8],
        kind: AiProviderKind,
        emit: &mut impl FnMut(&str),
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
            ensure!(
                event.get("error").is_none(),
                "AI 服务中断，请检查模型或额度"
            );
            let mut append = |delta: &str| {
                self.full.push_str(delta);
                emit(delta);
            };
            match kind {
                AiProviderKind::OpenAiCompatible => {
                    if let Some(delta) = event["choices"][0]["delta"]["content"].as_str() {
                        append(delta);
                    }
                }
                AiProviderKind::Anthropic => {
                    if event["type"] == "message_stop" {
                        return Ok(true);
                    }
                    if let Some(delta) = event["delta"]["text"].as_str() {
                        append(delta);
                    }
                }
                AiProviderKind::Gemini => {
                    if let Some(parts) = event["candidates"][0]["content"]["parts"].as_array() {
                        for part in parts {
                            if part["thought"] == true {
                                continue;
                            }
                            if let Some(delta) = part["text"].as_str() {
                                append(delta);
                            }
                        }
                    }
                }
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
                AiProviderKind::OpenAiCompatible,
                json!({"choices":[{"delta":{"content":"便签🍀"}}]}),
            ),
            (
                AiProviderKind::Anthropic,
                json!({"type":"content_block_delta","delta":{"text":"便签🍀"}}),
            ),
            (
                AiProviderKind::Gemini,
                json!({"candidates":[{"content":{"parts":[{"text":"便"},{"text":"签🍀"}]}}]}),
            ),
        ] {
            let wire = format!("event: message\r\ndata: {event}\r\n\ndata: [DONE]\n");
            let mut out = String::new();
            let mut decoder = SseDecoder::default();
            for byte in wire.as_bytes().chunks(1) {
                decoder.push(byte, kind, &mut |s| out.push_str(s))?;
            }
            assert_eq!(out, "便签🍀");
            assert_eq!(out, decoder.full);
        }
        Ok(())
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
