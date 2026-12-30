use std::time::Duration;

use anyhow::{Context, Result, anyhow, ensure};
use reqwest::Client;
use serde_json::{Value, json};
use url::Url;

use crate::provider::{
    AiChatMessage, AiProfile, AiProviderKind, ReasoningEffort, stream_chat, validate_endpoint,
};

fn public_http_client(timeout_secs: u64) -> Result<Client> {
    Ok(Client::builder()
        .redirect(reqwest::redirect::Policy::limited(3))
        .timeout(Duration::from_secs(timeout_secs))
        .connect_timeout(Duration::from_secs(6))
        .user_agent("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36")
        .build()?)
}

fn validate_public_url(raw: &str) -> Result<Url> {
    let url = Url::parse(raw.trim()).context("无效的网址")?;
    ensure!(
        matches!(url.scheme(), "http" | "https") && url.host_str().is_some(),
        "仅支持 HTTP/HTTPS 网页链接"
    );
    Ok(url)
}

fn decode_html_entities(input: &str) -> String {
    input
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&apos;", "'")
        .replace("&nbsp;", " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

pub fn extract_html_title(html: &str) -> Option<String> {
    let lower = html.to_ascii_lowercase();
    let start_tag = lower.find("<title")?;
    let after_open = html[start_tag..].find('>')? + start_tag + 1;
    let end_tag = lower[after_open..].find("</title>")? + after_open;
    let raw = html[after_open..end_tag].trim();
    let clean = decode_html_entities(raw);
    if clean.is_empty() {
        None
    } else {
        Some(clean.chars().take(120).collect())
    }
}

pub async fn fetch_page_title(raw_url: &str) -> Result<String> {
    let url = validate_public_url(raw_url)?;
    let fallback = url.host_str().unwrap_or(raw_url.trim()).to_string();
    let client = public_http_client(6)?;
    let mut resp = client
        .get(url)
        .header("Accept", "text/html,application/xhtml+xml;q=0.9,*/*;q=0.5")
        .send()
        .await
        .context("无法读取网页标题")?;
    ensure!(
        resp.status().is_success(),
        "网页返回 HTTP {}",
        resp.status().as_u16()
    );
    let mut bytes = Vec::new();
    while let Some(chunk) = resp.chunk().await? {
        bytes.extend_from_slice(&chunk);
        if bytes.len() >= 256 * 1024 {
            break;
        }
    }
    let html = String::from_utf8_lossy(&bytes);
    Ok(extract_html_title(&html).unwrap_or(fallback))
}

pub fn sniff_image_mime(bytes: &[u8]) -> Option<&'static str> {
    if bytes.len() >= 8 && &bytes[..8] == b"\x89PNG\r\n\x1a\n" {
        return Some("image/png");
    }
    if bytes.len() >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
        return Some("image/jpeg");
    }
    if bytes.len() >= 6 && (&bytes[..6] == b"GIF87a" || &bytes[..6] == b"GIF89a") {
        return Some("image/gif");
    }
    if bytes.len() >= 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        return Some("image/webp");
    }
    None
}

pub async fn download_remote_image(raw_url: &str) -> Result<(Vec<u8>, String)> {
    let url = validate_public_url(raw_url)?;
    let client = public_http_client(15)?;
    let mut resp = client
        .get(url)
        .header(
            "Accept",
            "image/webp,image/png,image/jpeg,image/gif,*/*;q=0.8",
        )
        .send()
        .await
        .context("外链图片下载失败")?;
    ensure!(
        resp.status().is_success(),
        "图片下载返回 HTTP {}",
        resp.status().as_u16()
    );
    let mut bytes = Vec::new();
    while let Some(chunk) = resp.chunk().await.context("图片下载中断")? {
        ensure!(
            bytes.len() + chunk.len() <= 12 * 1024 * 1024,
            "图片超过 12 MB 上限"
        );
        bytes.extend_from_slice(&chunk);
    }
    let mime = sniff_image_mime(&bytes).ok_or_else(|| anyhow!("下载内容不是受支持的图片格式"))?;
    Ok((bytes, mime.to_string()))
}

pub async fn ocr_image(profile: &AiProfile, image_base64: &str) -> Result<String> {
    let mut ocr_profile = profile.clone();
    ocr_profile.web_search = false;
    ocr_profile.reasoning_effort = ReasoningEffort::Auto;
    let messages = vec![
        AiChatMessage {
            role: "system".to_string(),
            content: "你是精准的图片文字识别助手。请逐行提取图片中的全部可读文字，保留原始段落与列表结构，不要添加任何解释、前缀或多余描述。如图片中没有可读文字，仅回复「未识别到文字」。".to_string(),
            images: vec![],
        },
        AiChatMessage {
            role: "user".to_string(),
            content: "请识别并提取这张图片中的所有文字。".to_string(),
            images: vec![image_base64.to_string()],
        },
    ];
    stream_chat(&ocr_profile, &messages, |_| {}).await
}

pub async fn transcribe_audio(
    profile: &AiProfile,
    audio_bytes: &[u8],
    filename: &str,
    model_override: Option<&str>,
) -> Result<String> {
    ensure!(!audio_bytes.is_empty(), "音频内容为空");
    ensure!(
        audio_bytes.len() <= 24 * 1024 * 1024,
        "音频文件超过 24 MB 上限"
    );
    let endpoint = validate_endpoint(profile)?;
    ensure!(
        profile.kind == AiProviderKind::OpenAiCompatible,
        "语音转文字目前支持 OpenAI 兼容接口（如 OpenAI、硅基流动、本地 Whisper 服务）"
    );
    let base = profile.base_url.trim_end_matches('/');
    let url = format!("{base}/audio/transcriptions");
    let model = model_override
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| {
            if matches!(
                endpoint.host_str(),
                Some("api.siliconflow.cn" | "api.siliconflow.com")
            ) {
                "FunAudioLLM/SenseVoiceSmall"
            } else {
                "whisper-1"
            }
        });
    let safe_name: String = filename
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_'))
        .collect();
    let safe_name = if safe_name.is_empty() {
        "voice.m4a".to_string()
    } else {
        safe_name
    };
    let mime = if safe_name.ends_with(".wav") {
        "audio/wav"
    } else if safe_name.ends_with(".mp3") {
        "audio/mpeg"
    } else if safe_name.ends_with(".ogg") {
        "audio/ogg"
    } else if safe_name.ends_with(".webm") {
        "audio/webm"
    } else {
        "audio/mp4"
    };

    let boundary = "----SmartisanNotesNeoAudioBoundary7MA4YWxkTrZu0gW";
    let mut body = Vec::with_capacity(audio_bytes.len() + 512);
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\n{model}\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{safe_name}\"\r\nContent-Type: {mime}\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(audio_bytes);
    body.extend_from_slice(format!("\r\n--{boundary}--\r\n").as_bytes());

    let client = Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(90))
        .connect_timeout(Duration::from_secs(15))
        .build()?;
    let mut req = client
        .post(&url)
        .header(
            "Content-Type",
            format!("multipart/form-data; boundary={boundary}"),
        )
        .body(body);
    if !profile.api_key.trim().is_empty() {
        req = req.bearer_auth(profile.api_key.trim());
    }
    let resp = req.send().await.context("无法连接语音转写接口")?;
    ensure!(
        resp.status().is_success(),
        "语音转写接口返回 HTTP {}，请确认所选服务商支持 /audio/transcriptions（如 OpenAI、硅基流动或本地 Whisper）",
        resp.status().as_u16()
    );
    let raw = resp.text().await.context("读取转写结果失败")?;
    if let Ok(json) = serde_json::from_str::<Value>(&raw)
        && let Some(text) = json["text"].as_str()
    {
        return Ok(text.trim().to_string());
    }
    Ok(raw.trim().to_string())
}

pub async fn embed_texts(profile: &AiProfile, texts: &[String]) -> Result<Vec<Vec<f32>>> {
    ensure!(!texts.is_empty(), "待向量化文本为空");
    let model = profile.embedding_model.trim();
    ensure!(!model.is_empty(), "未配置 Embedding 模型");
    let _ = validate_endpoint(profile)?;
    let client = Client::builder()
        .redirect(reqwest::redirect::Policy::none())
        .timeout(Duration::from_secs(30))
        .connect_timeout(Duration::from_secs(10))
        .build()?;
    let base = profile.base_url.trim_end_matches('/');
    match profile.kind {
        AiProviderKind::OpenAiCompatible => {
            let mut req = client.post(format!("{base}/embeddings")).json(&json!({
                "model": model,
                "input": texts,
            }));
            if !profile.api_key.trim().is_empty() {
                req = req.bearer_auth(profile.api_key.trim());
            }
            let resp = req.send().await.context("Embedding 接口连接失败")?;
            ensure!(
                resp.status().is_success(),
                "Embedding 返回 HTTP {}",
                resp.status().as_u16()
            );
            let body: Value = resp.json().await.context("Embedding 响应格式异常")?;
            let items = body["data"].as_array().context("Embedding 响应缺少 data")?;
            let mut out = Vec::with_capacity(items.len());
            for item in items {
                let vec: Vec<f32> = item["embedding"]
                    .as_array()
                    .context("缺少 embedding 数组")?
                    .iter()
                    .filter_map(|v| v.as_f64().map(|f| f as f32))
                    .collect();
                out.push(vec);
            }
            Ok(out)
        }
        AiProviderKind::Gemini => {
            let mut out = Vec::with_capacity(texts.len());
            for text in texts {
                let resp = client
                    .post(format!("{base}/v1beta/models/{model}:embedContent"))
                    .header("x-goog-api-key", profile.api_key.trim())
                    .json(&json!({"content": {"parts": [{"text": text}]}}))
                    .send()
                    .await
                    .context("Gemini Embedding 连接失败")?;
                ensure!(
                    resp.status().is_success(),
                    "Embedding 返回 HTTP {}",
                    resp.status().as_u16()
                );
                let body: Value = resp.json().await?;
                let vec: Vec<f32> = body["embedding"]["values"]
                    .as_array()
                    .context("缺少 values")?
                    .iter()
                    .filter_map(|v| v.as_f64().map(|f| f as f32))
                    .collect();
                out.push(vec);
            }
            Ok(out)
        }
        AiProviderKind::Anthropic => {
            anyhow::bail!("Claude 接口不提供原生 Embedding，将使用本机全文检索")
        }
    }
}

pub fn cosine_similarity(a: &[f32], b: &[f32]) -> f32 {
    if a.is_empty() || a.len() != b.len() {
        return 0.0;
    }
    let mut dot = 0.0f32;
    let mut na = 0.0f32;
    let mut nb = 0.0f32;
    for (x, y) in a.iter().zip(b.iter()) {
        dot += x * y;
        na += x * x;
        nb += y * y;
    }
    let denom = na.sqrt() * nb.sqrt();
    if denom <= 1e-8 { 0.0 } else { dot / denom }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_html_title_with_entities() {
        let html = "<html><head><TITLE>Rust &amp; Flutter — 锤子便签 Neo</TITLE></head></html>";
        assert_eq!(
            extract_html_title(html).as_deref(),
            Some("Rust & Flutter — 锤子便签 Neo")
        );
    }

    #[test]
    fn sniffs_common_image_magic_bytes() {
        assert_eq!(
            sniff_image_mime(b"\x89PNG\r\n\x1a\nxxxx"),
            Some("image/png")
        );
        assert_eq!(sniff_image_mime(b"\xFF\xD8\xFF\xE0"), Some("image/jpeg"));
        assert_eq!(sniff_image_mime(b"RIFF1234WEBP"), Some("image/webp"));
        assert_eq!(sniff_image_mime(b"<html>not image</html>"), None);
    }

    #[test]
    fn computes_cosine_similarity_accurately() {
        assert!((cosine_similarity(&[1.0, 0.0], &[1.0, 0.0]) - 1.0).abs() < 1e-5);
        assert!(cosine_similarity(&[1.0, 0.0], &[0.0, 1.0]).abs() < 1e-5);
    }
}
