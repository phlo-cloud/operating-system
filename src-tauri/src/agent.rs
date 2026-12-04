use reqwest::Client;
use reqwest::header::{AUTHORIZATION, CONTENT_TYPE, USER_AGENT};
use serde::{Deserialize, Serialize};

use crate::catalogue::CatalogueEntry;
use crate::error::AppError;

pub(crate) const OPENROUTER_CHAT_URL: &str = "https://openrouter.ai/api/v1/chat/completions";
pub(crate) const DEFAULT_MODEL: &str = "google/gemini-2.5-flash";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ChatMessage {
    pub(crate) role: String,
    pub(crate) content: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct AgentReply {
    pub(crate) reply: String,
    pub(crate) model: String,
}

#[derive(Debug, Serialize)]
struct OpenRouterRequest {
    model: String,
    messages: Vec<OpenRouterMessage>,
}

#[derive(Debug, Serialize)]
struct OpenRouterMessage {
    role: String,
    content: String,
}

#[derive(Debug, Deserialize)]
struct OpenRouterResponse {
    model: Option<String>,
    choices: Vec<OpenRouterChoice>,
}

#[derive(Debug, Deserialize)]
struct OpenRouterChoice {
    message: OpenRouterChoiceMessage,
}

#[derive(Debug, Deserialize)]
struct OpenRouterChoiceMessage {
    content: Option<String>,
}

#[derive(Debug, Deserialize)]
struct OpenRouterErrorEnvelope {
    error: Option<OpenRouterErrorDetail>,
}

#[derive(Debug, Deserialize)]
struct OpenRouterErrorDetail {
    message: Option<String>,
}

/// Sends a chat conversation to `OpenRouter` with a Phlo OS app-builder system prompt.
///
/// # Errors
/// Returns [`AppError`] if the API key is missing, the network call fails, `OpenRouter` returns
/// an error status, or the response contains no assistant message.
pub(crate) async fn chat_with_agent(
    client: &Client,
    api_key: &str,
    messages: &[ChatMessage],
    catalogue: &[CatalogueEntry],
    tracked_repos: &[String],
) -> Result<AgentReply, AppError> {
    let trimmed_key = api_key.trim();
    if trimmed_key.is_empty() {
        return Err(AppError::OpenRouterKeyMissing);
    }

    let mut request_messages: Vec<OpenRouterMessage> = Vec::with_capacity(messages.len() + 1);
    request_messages.push(OpenRouterMessage {
        role: String::from("system"),
        content: build_system_prompt(catalogue, tracked_repos),
    });

    for msg in messages {
        let role = match msg.role.as_str() {
            "assistant" => "assistant",
            _ => "user",
        };
        let content = msg.content.trim();
        if !content.is_empty() {
            request_messages.push(OpenRouterMessage {
                role: String::from(role),
                content: content.to_owned(),
            });
        }
    }

    let payload = OpenRouterRequest {
        model: String::from(DEFAULT_MODEL),
        messages: request_messages,
    };

    let response = client
        .post(OPENROUTER_CHAT_URL)
        .header(USER_AGENT, "phlo-os/0.1")
        .header(AUTHORIZATION, format!("Bearer {trimmed_key}"))
        .header(CONTENT_TYPE, "application/json")
        .header("HTTP-Referer", "https://phlo.cloud")
        .header("X-Title", "Phlo OS")
        .json(&payload)
        .send()
        .await?;

    let status = response.status();
    let body = response.text().await?;

    if !status.is_success() {
        let message = extract_openrouter_error(&body)
            .unwrap_or_else(|| status.canonical_reason().unwrap_or("Request failed").to_owned());
        return Err(AppError::OpenRouterApi {
            status: status.as_u16(),
            message,
        });
    }

    parse_openrouter_response(&body)
}

fn build_system_prompt(catalogue: &[CatalogueEntry], tracked_repos: &[String]) -> String {
    let mut prompt = String::from(
        "You are the Phlo OS App Builder agent. Phlo OS is a personal Android launcher where \
         every app is an open-source GitHub repository (typically Tauri + Elm + Rust) distributed \
         as Android APK releases.\n\n\
         Your job is to help the user either:\n\
         1. Start from one of the existing Phlo catalogue apps and customize it, or\n\
         2. Design and specify a brand-new personal app of their own (screens, core flows, local \
            data model, and GitHub repo plan).\n\n\
         Keep responses concise, structured, and easy to read on a phone screen. Ask focused \
         clarifying questions when helpful, and propose concrete, minimal v1 specs.",
    );

    if !catalogue.is_empty() {
        prompt.push_str("\n\nAvailable Phlo Catalogue apps:");
        for entry in catalogue {
            prompt.push_str("\n- ");
            prompt.push_str(&entry.title);
            prompt.push_str(" (");
            prompt.push_str(&entry.github);
            prompt.push_str("): ");
            prompt.push_str(&entry.description);
        }
    }

    if !tracked_repos.is_empty() {
        prompt.push_str("\n\nUser's currently installed/tracked repos: ");
        prompt.push_str(&tracked_repos.join(", "));
    }

    prompt
}

fn parse_openrouter_response(raw: &str) -> Result<AgentReply, AppError> {
    let parsed: OpenRouterResponse = serde_json::from_str(raw)?;
    let content = parsed
        .choices
        .into_iter()
        .next()
        .and_then(|c| c.message.content)
        .map(|s| s.trim().to_owned())
        .filter(|s| !s.is_empty())
        .ok_or(AppError::OpenRouterEmptyResponse)?;

    let model = parsed
        .model
        .filter(|m| !m.trim().is_empty())
        .unwrap_or_else(|| String::from(DEFAULT_MODEL));

    Ok(AgentReply {
        reply: content,
        model,
    })
}

fn extract_openrouter_error(raw: &str) -> Option<String> {
    if let Ok(env) = serde_json::from_str::<OpenRouterErrorEnvelope>(raw)
        && let Some(msg) = env.error.and_then(|e| e.message)
    {
        let trimmed = msg.trim();
        if !trimmed.is_empty() {
            return Some(trimmed.to_owned());
        }
    }
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.chars().take(200).collect())
    }
}

#[cfg(test)]
mod tests {
    use super::{extract_openrouter_error, parse_openrouter_response};

    #[test]
    fn parses_openrouter_completion_response() {
        let json = r#"{
            "model": "google/gemini-2.5-flash",
            "choices": [
                {
                    "message": {
                        "role": "assistant",
                        "content": "Let's design your habit tracker! What 3 habits do you want to track?"
                    }
                }
            ]
        }"#;

        let parsed = parse_openrouter_response(json);
        assert!(parsed.is_ok());
        if let Ok(reply) = parsed {
            assert_eq!(reply.model, "google/gemini-2.5-flash");
            assert!(reply.reply.contains("habit tracker"));
        }
    }

    #[test]
    fn extracts_openrouter_error_message() {
        let json = r#"{"error":{"message":"Invalid API key","code":401}}"#;
        assert_eq!(
            extract_openrouter_error(json).as_deref(),
            Some("Invalid API key")
        );
    }
}
