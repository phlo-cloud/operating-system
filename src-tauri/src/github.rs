use std::path::Path;

use futures_util::StreamExt;
use reqwest::{Client, StatusCode, header};
use serde::{Deserialize, Serialize};
use tokio::io::AsyncWriteExt;

use crate::error::AppError;
use crate::repo::RepoSlug;

const USER_AGENT: &str = "PhloOS-Launcher/0.1 (+https://github.com/phlo-cloud/operating-system)";
const GITHUB_ACCEPT: &str = "application/vnd.github+json";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ApkAsset {
    pub(crate) id: u64,
    pub(crate) name: String,
    pub(crate) size: u64,
    pub(crate) download_url: String,
    pub(crate) updated_at: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ReleaseInfo {
    pub(crate) tag_name: String,
    pub(crate) name: String,
    pub(crate) body: String,
    pub(crate) published_at: String,
    pub(crate) html_url: String,
    pub(crate) prerelease: bool,
    pub(crate) apk_asset: ApkAsset,
}

#[derive(Debug, Deserialize)]
struct GitHubRelease {
    tag_name: String,
    name: Option<String>,
    body: Option<String>,
    published_at: Option<String>,
    html_url: String,
    draft: bool,
    prerelease: bool,
    assets: Vec<GitHubAsset>,
}

#[derive(Debug, Deserialize)]
struct GitHubAsset {
    id: u64,
    name: String,
    size: u64,
    browser_download_url: String,
    url: String,
    updated_at: String,
}

#[derive(Debug, Deserialize)]
struct GitHubErrorBody {
    message: Option<String>,
}

/// Fetches the newest release containing an Android `.apk` asset from GitHub.
///
/// Prefers `/releases/latest`; if the repository has no non-prerelease "latest" release,
/// falls back to the newest published release in `/releases?per_page=10`.
///
/// # Errors
/// Returns [`AppError`] on network failure, GitHub API errors, missing releases, or missing `.apk` assets.
pub(crate) async fn fetch_latest_release(
    client: &Client,
    slug: &RepoSlug,
    github_token: Option<&str>,
    supported_abis: &[String],
) -> Result<ReleaseInfo, AppError> {
    let latest_url = format!(
        "https://api.github.com/repos/{}/{}/releases/latest",
        slug.owner(),
        slug.name()
    );

    let response = build_api_request(client, &latest_url, github_token)
        .send()
        .await?;

    if response.status() == StatusCode::OK {
        let release: GitHubRelease = response.json().await?;
        return release_to_info(slug, release, supported_abis, github_token.is_some());
    }

    if response.status() == StatusCode::NOT_FOUND {
        return fetch_fallback_release(client, slug, github_token, supported_abis).await;
    }

    Err(map_github_error(response, slug).await)
}

async fn fetch_fallback_release(
    client: &Client,
    slug: &RepoSlug,
    github_token: Option<&str>,
    supported_abis: &[String],
) -> Result<ReleaseInfo, AppError> {
    let list_url = format!(
        "https://api.github.com/repos/{}/{}/releases?per_page=10",
        slug.owner(),
        slug.name()
    );
    let response = build_api_request(client, &list_url, github_token)
        .send()
        .await?;

    if response.status() != StatusCode::OK {
        return Err(map_github_error(response, slug).await);
    }

    let releases: Vec<GitHubRelease> = response.json().await?;
    let published: Vec<GitHubRelease> = releases.into_iter().filter(|r| !r.draft).collect();

    if published.is_empty() {
        return Err(AppError::NoReleaseFound {
            repo: slug.to_string(),
        });
    }

    let first_tag = published
        .first()
        .map_or_else(String::new, |r| r.tag_name.clone());

    for release in published {
        if let Ok(info) = release_to_info(slug, release, supported_abis, github_token.is_some()) {
            return Ok(info);
        }
    }

    Err(AppError::NoApkAsset {
        repo: slug.to_string(),
        tag: first_tag,
    })
}

fn release_to_info(
    slug: &RepoSlug,
    release: GitHubRelease,
    supported_abis: &[String],
    has_token: bool,
) -> Result<ReleaseInfo, AppError> {
    let selected = select_best_apk(&release.assets, supported_abis).ok_or_else(|| {
        AppError::NoApkAsset {
            repo: slug.to_string(),
            tag: release.tag_name.clone(),
        }
    })?;

    // Private repos require the API asset endpoint (`url`) with Accept: application/octet-stream
    // instead of `browser_download_url`. Public repos work with both; using `url` when authenticated
    // seamlessly supports private repositories too.
    let download_url = if has_token {
        selected.url.clone()
    } else {
        selected.browser_download_url.clone()
    };

    let release_name = release
        .name
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| release.tag_name.clone());

    Ok(ReleaseInfo {
        tag_name: release.tag_name,
        name: release_name,
        body: release.body.unwrap_or_default(),
        published_at: release.published_at.unwrap_or_default(),
        html_url: release.html_url,
        prerelease: release.prerelease,
        apk_asset: ApkAsset {
            id: selected.id,
            name: selected.name.clone(),
            size: selected.size,
            download_url,
            updated_at: selected.updated_at.clone(),
        },
    })
}

fn select_best_apk<'a>(
    assets: &'a [GitHubAsset],
    supported_abis: &[String],
) -> Option<&'a GitHubAsset> {
    assets
        .iter()
        .filter(|asset| asset.name.to_ascii_lowercase().ends_with(".apk"))
        .max_by(|a, b| {
            let score_a = score_apk_name(&a.name, supported_abis);
            let score_b = score_apk_name(&b.name, supported_abis);
            score_a.cmp(&score_b).then_with(|| b.name.cmp(&a.name))
        })
}

fn score_apk_name(name: &str, supported_abis: &[String]) -> i32 {
    let lower = name.to_ascii_lowercase();
    let mut score = 0_i32;

    if lower.contains("debug") {
        score -= 50;
    }
    if lower.contains("release") || lower.contains("signed") {
        score += 10;
    }

    let abi_patterns: [(&str, &[&str]); 4] = [
        ("arm64-v8a", &["arm64-v8a", "arm64", "aarch64"]),
        ("armeabi-v7a", &["armeabi-v7a", "armeabi", "armv7"]),
        ("x86_64", &["x86_64", "x64"]),
        ("x86", &["x86"]),
    ];

    let mut matched_any_abi_tag = false;
    for (abi, tokens) in abi_patterns {
        if tokens.iter().any(|tok| matches_abi_token(&lower, tok)) {
            matched_any_abi_tag = true;
            if let Some(pos) = supported_abis.iter().position(|s| s.eq_ignore_ascii_case(abi)) {
                let rank = i32::try_from(pos).unwrap_or(10);
                score += 100 - (rank * 15);
            } else {
                score -= 80;
            }
        }
    }

    if lower.contains("universal") || !matched_any_abi_tag {
        score += 45;
    }

    score
}

fn matches_abi_token(lower_name: &str, token: &str) -> bool {
    if token == "x86" {
        // Avoid matching x86_64 as x86
        let without_64 = lower_name.replace("x86_64", "");
        return without_64.contains("x86");
    }
    lower_name.contains(token)
}

/// Streams an APK asset to `dest_path` using an atomic `.part` file, invoking `on_progress`
/// with `(downloaded_bytes, total_bytes)`.
///
/// # Errors
/// Returns [`AppError`] on HTTP or filesystem failure.
pub(crate) async fn download_apk<F>(
    client: &Client,
    asset: &ApkAsset,
    dest_path: &Path,
    github_token: Option<&str>,
    mut on_progress: F,
) -> Result<(), AppError>
where
    F: FnMut(u64, u64),
{
    let mut request = client
        .get(&asset.download_url)
        .header(header::USER_AGENT, USER_AGENT);

    if let Some(token) = github_token.filter(|t| !t.trim().is_empty()) {
        request = request
            .header(header::AUTHORIZATION, format!("Bearer {}", token.trim()))
            .header(header::ACCEPT, "application/octet-stream");
    }

    let response = request.send().await?;
    if !response.status().is_success() {
        return Err(AppError::GitHubApi {
            status: response.status().as_u16(),
            message: format!("Failed to download APK '{}'", asset.name),
        });
    }

    let total_bytes = response.content_length().unwrap_or(asset.size);
    let part_path = dest_path.with_extension("apk.part");

    if let Some(parent) = part_path.parent() {
        tokio::fs::create_dir_all(parent).await?;
    }

    let mut file = tokio::fs::File::create(&part_path).await?;
    let mut stream = response.bytes_stream();
    let mut downloaded: u64 = 0;
    let mut last_reported: u64 = 0;
    let report_step: u64 = 65_536;

    while let Some(chunk_result) = stream.next().await {
        let chunk = match chunk_result {
            Ok(bytes) => bytes,
            Err(err) => {
                drop(file);
                let _ = tokio::fs::remove_file(&part_path).await;
                return Err(AppError::Network(err));
            }
        };

        if let Err(err) = file.write_all(&chunk).await {
            drop(file);
            let _ = tokio::fs::remove_file(&part_path).await;
            return Err(AppError::Io(err));
        }

        downloaded = downloaded.saturating_add(u64::try_from(chunk.len()).unwrap_or(0));
        if downloaded.saturating_sub(last_reported) >= report_step || downloaded == total_bytes {
            last_reported = downloaded;
            on_progress(downloaded, total_bytes);
        }
    }

    file.flush().await?;
    drop(file);
    tokio::fs::rename(&part_path, dest_path).await?;
    on_progress(downloaded, total_bytes.max(downloaded));
    Ok(())
}

fn build_api_request(
    client: &Client,
    url: &str,
    github_token: Option<&str>,
) -> reqwest::RequestBuilder {
    let mut req = client
        .get(url)
        .header(header::USER_AGENT, USER_AGENT)
        .header(header::ACCEPT, GITHUB_ACCEPT)
        .header("X-GitHub-Api-Version", "2022-11-28");

    if let Some(token) = github_token.filter(|t| !t.trim().is_empty()) {
        req = req.header(header::AUTHORIZATION, format!("Bearer {}", token.trim()));
    }

    req
}

async fn map_github_error(response: reqwest::Response, slug: &RepoSlug) -> AppError {
    let status = response.status().as_u16();
    let body_msg = response
        .json::<GitHubErrorBody>()
        .await
        .ok()
        .and_then(|b| b.message);

    let message = match status {
        404 => format!(
            "Repository '{slug}' or its releases could not be found. If it is private, add a GitHub token in Settings."
        ),
        403 => body_msg.map_or_else(
            || String::from("GitHub API rate limit or access denied. Add a GitHub token in Settings to increase limits."),
            |m| format!("{m}. Add a GitHub token in Settings if rate-limited."),
        ),
        401 => String::from("GitHub token was rejected (401 Unauthorized). Check your token in Settings."),
        _ => body_msg.unwrap_or_else(|| format!("Unexpected status {status}")),
    };

    AppError::GitHubApi { status, message }
}

#[cfg(test)]
mod tests {
    use super::{GitHubAsset, select_best_apk};

    fn fake_asset(id: u64, name: &str) -> GitHubAsset {
        GitHubAsset {
            id,
            name: name.to_owned(),
            size: 1024,
            browser_download_url: format!("https://example.com/{name}"),
            url: format!("https://api.github.com/assets/{id}"),
            updated_at: String::from("2026-01-01T00:00:00Z"),
        }
    }

    #[test]
    fn picks_matching_arm64_release_apk_over_debug_and_other_abis() {
        let assets = vec![
            fake_asset(1, "checksums.txt"),
            fake_asset(2, "app-x86_64-release.apk"),
            fake_asset(3, "app-arm64-v8a-debug.apk"),
            fake_asset(4, "app-arm64-v8a-release.apk"),
            fake_asset(5, "app-universal-release.apk"),
        ];
        let abis = vec![String::from("arm64-v8a"), String::from("armeabi-v7a")];
        let chosen = select_best_apk(&assets, &abis);
        assert!(chosen.is_some());
        if let Some(asset) = chosen {
            assert_eq!(asset.name, "app-arm64-v8a-release.apk");
        }
    }

    #[test]
    fn falls_back_to_universal_when_abi_missing() {
        let assets = vec![
            fake_asset(1, "app-x86_64.apk"),
            fake_asset(2, "learn-polish-v1.0.apk"),
        ];
        let abis = vec![String::from("arm64-v8a")];
        let chosen = select_best_apk(&assets, &abis);
        assert!(chosen.is_some());
        if let Some(asset) = chosen {
            assert_eq!(asset.name, "learn-polish-v1.0.apk");
        }
    }

    #[test]
    fn returns_none_when_no_apk_present() {
        let assets = vec![fake_asset(1, "source.tar.gz"), fake_asset(2, "README.md")];
        let abis = vec![String::from("arm64-v8a")];
        assert!(select_best_apk(&assets, &abis).is_none());
    }
}
