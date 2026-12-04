use serde::Serialize;
use thiserror::Error;

#[derive(Debug, Error)]
pub(crate) enum AppError {
    #[error("Invalid repository reference '{input}': {reason}")]
    InvalidRepo { input: String, reason: String },

    #[error("GitHub API error ({status}): {message}")]
    GitHubApi { status: u16, message: String },

    #[error("No releases found for {repo}")]
    NoReleaseFound { repo: String },

    #[error("Release '{tag}' of {repo} has no Android .apk asset")]
    NoApkAsset { repo: String, tag: String },

    #[error("Network error: {0}")]
    Network(#[from] reqwest::Error),

    #[error("Filesystem error: {0}")]
    Io(#[from] std::io::Error),

    #[error("State serialization error: {0}")]
    Serialization(#[from] serde_json::Error),

    #[error("Database error: {0}")]
    Database(#[from] diesel::result::Error),

    #[error("Database connection error: {0}")]
    DatabaseConnection(#[from] diesel::ConnectionError),

    #[error("Android launcher error: {0}")]
    Launcher(#[from] tauri_plugin_phlo_launcher::Error),

    #[error("Tracked repository not found: {0}")]
    RepoNotFound(String),

    #[error("Catalogue error: {0}")]
    Catalogue(String),

    #[error("OpenRouter API key is not configured. Add it in Settings.")]
    OpenRouterKeyMissing,

    #[error("OpenRouter API error ({status}): {message}")]
    OpenRouterApi { status: u16, message: String },

    #[error("OpenRouter returned an empty response")]
    OpenRouterEmptyResponse,
}

impl Serialize for AppError {
    fn serialize<S>(&self, serializer: S) -> Result<S::Ok, S::Error>
    where
        S: serde::Serializer,
    {
        serializer.serialize_str(&self.to_string())
    }
}
