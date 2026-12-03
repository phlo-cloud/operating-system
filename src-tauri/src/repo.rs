use std::fmt;

use serde::{Deserialize, Serialize};

use crate::error::AppError;

/// A strictly validated GitHub `owner/repo` slug.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub(crate) struct RepoSlug {
    owner: String,
    name: String,
}

impl RepoSlug {
    /// Parses either `owner/repo` or a GitHub URL such as `https://github.com/owner/repo`.
    ///
    /// # Errors
    /// Returns [`AppError::InvalidRepo`] when the input does not represent a valid GitHub slug.
    pub(crate) fn parse(raw: &str) -> Result<Self, AppError> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return Err(AppError::InvalidRepo {
                input: raw.to_owned(),
                reason: String::from("repository cannot be empty"),
            });
        }

        let stripped = trimmed
            .strip_prefix("https://github.com/")
            .or_else(|| trimmed.strip_prefix("http://github.com/"))
            .or_else(|| trimmed.strip_prefix("github.com/"))
            .unwrap_or(trimmed)
            .trim_matches('/');

        let mut parts = stripped.split('/');
        let owner = parts.next().unwrap_or_default();
        let raw_name = parts.next().unwrap_or_default();
        if owner.is_empty() || raw_name.is_empty() || parts.next().is_some() {
            return Err(AppError::InvalidRepo {
                input: raw.to_owned(),
                reason: String::from("expected format 'org/repo' (e.g. phlo-cloud/learn-french)"),
            });
        }

        let name = raw_name.strip_suffix(".git").unwrap_or(raw_name);
        validate_owner(raw, owner)?;
        validate_repo_name(raw, name)?;

        Ok(Self {
            owner: owner.to_owned(),
            name: name.to_owned(),
        })
    }

    #[must_use]
    pub(crate) fn owner(&self) -> &str {
        &self.owner
    }

    #[must_use]
    pub(crate) fn name(&self) -> &str {
        &self.name
    }

    /// Lowercase canonical key suitable for deduplication and safe filenames.
    #[must_use]
    pub(crate) fn canonical_id(&self) -> String {
        format!(
            "{}/{}",
            self.owner.to_ascii_lowercase(),
            self.name.to_ascii_lowercase()
        )
    }

    /// Filesystem-safe identifier containing only lowercase ASCII alphanumerics, `-`, `_`, `.`.
    #[must_use]
    pub(crate) fn safe_file_stem(&self) -> String {
        format!(
            "{}__{}",
            self.owner.to_ascii_lowercase(),
            self.name.to_ascii_lowercase()
        )
    }
}

impl fmt::Display for RepoSlug {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}/{}", self.owner, self.name)
    }
}

fn validate_owner(raw: &str, owner: &str) -> Result<(), AppError> {
    if owner.len() > 39 {
        return Err(AppError::InvalidRepo {
            input: raw.to_owned(),
            reason: String::from("owner must be at most 39 characters"),
        });
    }
    if owner.starts_with('-') || owner.ends_with('-') || owner.contains("--") {
        return Err(AppError::InvalidRepo {
            input: raw.to_owned(),
            reason: String::from("owner cannot start/end with '-' or contain '--'"),
        });
    }
    if !owner
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'-')
    {
        return Err(AppError::InvalidRepo {
            input: raw.to_owned(),
            reason: String::from("owner may only contain letters, digits, and '-'"),
        });
    }
    Ok(())
}

fn validate_repo_name(raw: &str, name: &str) -> Result<(), AppError> {
    if name.is_empty() || name.len() > 100 {
        return Err(AppError::InvalidRepo {
            input: raw.to_owned(),
            reason: String::from("repo name must be between 1 and 100 characters"),
        });
    }
    if name == "." || name == ".." {
        return Err(AppError::InvalidRepo {
            input: raw.to_owned(),
            reason: String::from("repo name cannot be '.' or '..'"),
        });
    }
    if !name
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_' || b == b'.')
    {
        return Err(AppError::InvalidRepo {
            input: raw.to_owned(),
            reason: String::from("repo name may only contain letters, digits, '-', '_', and '.'"),
        });
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::RepoSlug;

    #[test]
    fn parses_standard_org_repo() {
        let parsed = RepoSlug::parse("madsbuch/learn-polish");
        assert!(parsed.is_ok());
        if let Ok(slug) = parsed {
            assert_eq!(slug.owner(), "madsbuch");
            assert_eq!(slug.name(), "learn-polish");
            assert_eq!(slug.to_string(), "madsbuch/learn-polish");
            assert_eq!(slug.canonical_id(), "madsbuch/learn-polish");
        }
    }

    #[test]
    fn parses_github_url_and_strips_git_suffix() {
        let parsed = RepoSlug::parse("  https://github.com/Phlo-Cloud/Learn.Polish.git/ ");
        assert!(parsed.is_ok());
        if let Ok(slug) = parsed {
            assert_eq!(slug.owner(), "Phlo-Cloud");
            assert_eq!(slug.name(), "Learn.Polish");
            assert_eq!(slug.canonical_id(), "phlo-cloud/learn.polish");
        }
    }

    #[test]
    fn rejects_invalid_inputs() {
        for bad in [
            "",
            "   ",
            "just-one-part",
            "a/b/c",
            "../evil",
            "owner/..",
            "-bad/repo",
            "bad-/repo",
            "bad--owner/repo",
            "owner/repo?foo=bar",
            "owner/repo name",
        ] {
            assert!(RepoSlug::parse(bad).is_err(), "expected error for {bad:?}");
        }
    }
}
