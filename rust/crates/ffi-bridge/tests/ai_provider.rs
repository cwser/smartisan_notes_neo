use core_ai::{
    AiChatMessage, AiProfile, AiProviderKind, AiStreamChunk, ReasoningEffort, list_models,
    stream_chat, stream_chat_events,
};
use serde_json::{Value, json};
use std::io::{BufRead, BufReader, Read, Write};
use std::net::TcpListener;

#[tokio::test]
async fn discover_then_stream_with_reasoning() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let base = format!("http://{}/v1", listener.local_addr().unwrap());
    let server = std::thread::spawn(move || {
        for path in ["GET /v1/models", "POST /v1/chat/completions"] {
            let mut tcp = listener.accept().unwrap().0;
            let mut reader = BufReader::new(&tcp);
            let mut headers = String::new();
            while !headers.ends_with("\r\n\r\n") {
                assert!(reader.read_line(&mut headers).unwrap() > 0);
            }
            assert!(headers.starts_with(path));
            assert!(
                headers
                    .to_lowercase()
                    .contains("authorization: bearer test-local")
            );
            let response = if path.starts_with("GET") {
                json!({"data":[{"id":"other"},{"id":"chat"},{"id":"chat"},{"id":""}]}).to_string()
            } else {
                let len: usize = headers
                    .to_lowercase()
                    .lines()
                    .find_map(|line| line.strip_prefix("content-length: "))
                    .unwrap()
                    .parse()
                    .unwrap();
                let mut body = vec![0; len];
                reader.read_exact(&mut body).unwrap();
                let request: Value = serde_json::from_slice(&body).unwrap();
                assert_eq!(request["reasoning_effort"], "medium");
                assert_eq!(request["model"], "chat");
                assert_eq!(request["messages"][0]["content"], "提问");
                assert!(request.get("temperature").is_none());
                assert!(request.get("api_key").is_none());
                "data: {\"choices\":[{\"delta\":{\"content\":\"回答\"}}]}\n\ndata: [DONE]\n\n"
                    .into()
            };
            write!(
                tcp,
                "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: {}\r\n\r\n{response}",
                response.len()
            )
            .unwrap();
        }
    });
    let mut profile = AiProfile {
        base_url: base,
        api_key: "test-local".into(),
        chat_model: String::new(),
        reasoning_effort: ReasoningEffort::Medium,
        ..Default::default()
    };
    let models = list_models(&profile).await.unwrap();
    assert_eq!(models, ["chat", "other"]);
    profile.chat_model = models[0].clone();
    let answer = stream_chat(
        &profile,
        &[AiChatMessage {
            role: "user".into(),
            content: "提问".into(),
            images: vec![],
        }],
        |_| {},
    )
    .await
    .unwrap();
    assert_eq!(answer, "回答");
    server.join().unwrap();
}

#[tokio::test]
async fn reject_insecure_or_unconfigured_remote_discovery() {
    for (url, key) in [
        ("http://localhost.example.org/v1", "test"),
        ("https://example.org/v1", ""),
        ("http://localhost/v1?key=hidden", "test"),
    ] {
        let profile = AiProfile {
            base_url: url.into(),
            api_key: key.into(),
            kind: AiProviderKind::OpenAiCompatible,
            ..Default::default()
        };
        let error = list_models(&profile).await.unwrap_err().to_string();
        assert!(!error.contains("hidden"));
        assert!(error.contains("HTTPS") || error.contains("API Key"));
    }
}

#[tokio::test]
async fn streams_thinking_chunks_separately_from_answer() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let base = format!("http://{}/v1", listener.local_addr().unwrap());
    let server = std::thread::spawn(move || {
        let mut tcp = listener.accept().unwrap().0;
        let mut reader = BufReader::new(&tcp);
        let mut headers = String::new();
        while !headers.ends_with("\r\n\r\n") {
            assert!(reader.read_line(&mut headers).unwrap() > 0);
        }
        let len: usize = headers
            .to_lowercase()
            .lines()
            .find_map(|line| line.strip_prefix("content-length: "))
            .unwrap()
            .parse()
            .unwrap();
        let mut body = vec![0; len];
        reader.read_exact(&mut body).unwrap();
        let request: Value = serde_json::from_slice(&body).unwrap();
        assert_eq!(request["reasoning_effort"], "high");
        let sse = concat!(
            "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"逐步推导\"}}]}\n\n",
            "data: {\"choices\":[{\"delta\":{\"content\":\"最终结论\"}}]}\n\n",
            "data: [DONE]\n\n"
        );
        write!(
            tcp,
            "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: {}\r\n\r\n{sse}",
            sse.len()
        )
        .unwrap();
    });

    let profile = AiProfile {
        base_url: base,
        api_key: "local-key".into(),
        chat_model: "reasoner".into(),
        reasoning_effort: ReasoningEffort::High,
        ..Default::default()
    };
    let mut chunks = Vec::new();
    let result = stream_chat_events(
        &profile,
        &[AiChatMessage {
            role: "user".into(),
            content: "为什么".into(),
            images: vec![],
        }],
        |c| chunks.push(c),
    )
    .await
    .unwrap();
    assert_eq!(result.thinking, "逐步推导");
    assert_eq!(result.text, "最终结论");
    assert!(chunks.contains(&AiStreamChunk::Thinking("逐步推导".into())));
    assert!(chunks.contains(&AiStreamChunk::Text("最终结论".into())));
    server.join().unwrap();
}
