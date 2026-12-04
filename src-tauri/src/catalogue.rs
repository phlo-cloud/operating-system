use reqwest::Client;
use reqwest::header::USER_AGENT;
use serde::{Deserialize, Serialize};

use crate::error::AppError;

pub(crate) const CATALOGUE_URL: &str =
    "https://raw.githubusercontent.com/phlo-cloud/phlo-catalogue/main/catalogue.json";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct CatalogueEntry {
    pub(crate) title: String,
    pub(crate) description: String,
    pub(crate) github: String,
}

#[derive(Debug, Deserialize)]
struct CatalogueDocument {
    apps: Vec<CatalogueEntry>,
}

/// Fetches the Phlo app catalogue from `GitHub`.
///
/// # Errors
/// Returns [`AppError`] if the network request fails, returns a non-success status, or the JSON is invalid.
pub(crate) async fn fetch_catalogue(client: &Client) -> Result<Vec<CatalogueEntry>, AppError> {
    let response = client
        .get(CATALOGUE_URL)
        .header(USER_AGENT, "phlo-os/0.1")
        .send()
        .await?;

    let status = response.status();
    if !status.is_success() {
        return Err(AppError::Catalogue(format!(
            "HTTP {} while fetching catalogue",
            status.as_u16()
        )));
    }

    let body = response.text().await?;
    parse_catalogue_json(&body)
}

/// Parses a `catalogue.json` document into clean [`CatalogueEntry`] items.
///
/// # Errors
/// Returns [`AppError::Serialization`] if the JSON cannot be decoded.
pub(crate) fn parse_catalogue_json(raw: &str) -> Result<Vec<CatalogueEntry>, AppError> {
    let doc: CatalogueDocument = serde_json::from_str(raw)?;
    let entries = doc
        .apps
        .into_iter()
        .filter_map(|entry| {
            let title = entry.title.trim().to_owned();
            let description = entry.description.trim().to_owned();
            let github = entry.github.trim().to_owned();
            if title.is_empty() || github.is_empty() {
                None
            } else {
                Some(CatalogueEntry {
                    title,
                    description,
                    github,
                })
            }
        })
        .collect();
    Ok(entries)
}

#[cfg(test)]
mod tests {
    use super::parse_catalogue_json;

    #[test]
    fn parses_valid_catalogue_document() {
        let json = r#"{
            "version": 1,
            "apps": [
                {
                    "title": "Français",
                    "description": "Learn French with spaced repetition.",
                    "github": "phlo-cloud/learn-french"
                },
                {
                    "title": "Commonplace",
                    "description": "Personal notes.",
                    "github": "phlo-cloud/commonplace"
                }
            ]
        }"#;

        let parsed = parse_catalogue_json(json);
        assert!(parsed.is_ok());
        if let Ok(entries) = parsed {
            assert_eq!(entries.len(), 2);
            assert_eq!(entries.first().map(|e| e.title.as_str()), Some("Français"));
            assert_eq!(
                entries.get(1).map(|e| e.github.as_str()),
                Some("phlo-cloud/commonplace")
            );
        }
    }

    #[test]
    fn filters_out_incomplete_entries() {
        let json = r#"{
            "apps": [
                { "title": "  ", "description": "Missing title", "github": "a/b" },
                { "title": "Valid", "description": "Ok", "github": "phlo-cloud/valid" }
            ]
        }"#;

        let parsed = parse_catalogue_json(json);
        assert!(parsed.is_ok());
        if let Ok(entries) = parsed {
            assert_eq!(entries.len(), 1);
            assert_eq!(entries.first().map(|e| e.title.as_str()), Some("Valid"));
        }
    }
}
