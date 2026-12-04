use std::collections::HashMap;
use std::path::Path;

use serde::{Deserialize, Serialize};
use tauri_plugin_phlo_launcher::{InstalledApp, PackageStatus};

use crate::error::AppError;
use crate::github::ReleaseInfo;

const STATE_VERSION: u32 = 1;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct PendingInstall {
    pub(crate) release_tag: String,
    pub(crate) asset_id: u64,
    pub(crate) asset_updated_at: String,
    pub(crate) package_name: String,
    pub(crate) apk_version_code: i64,
    pub(crate) apk_version_name: Option<String>,
    pub(crate) requested_at_ms: i64,
    pub(crate) previous_last_update_time_ms: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct TrackedRepoApp {
    pub(crate) repo: String,
    pub(crate) canonical_id: String,
    pub(crate) display_name: String,
    pub(crate) package_name: Option<String>,
    #[serde(default)]
    pub(crate) icon_data_url: Option<String>,
    #[serde(default)]
    pub(crate) is_installed: bool,
    pub(crate) installed_release_tag: Option<String>,
    pub(crate) installed_asset_id: Option<u64>,
    pub(crate) installed_asset_updated_at: Option<String>,
    pub(crate) installed_version_code: Option<i64>,
    pub(crate) installed_version_name: Option<String>,
    pub(crate) latest_release: Option<ReleaseInfo>,
    pub(crate) last_checked_at: Option<String>,
    pub(crate) last_check_error: Option<String>,
    pub(crate) pending_install: Option<PendingInstall>,
    pub(crate) added_at: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum RepoAppStatus {
    InstalledUpToDate,
    UpdateAvailable,
    AwaitingConfirmation,
    NotInstalled,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct RepoAppView {
    pub(crate) repo: String,
    pub(crate) display_name: String,
    pub(crate) package_name: Option<String>,
    pub(crate) icon_data_url: Option<String>,
    pub(crate) status: RepoAppStatus,
    pub(crate) has_update: bool,
    pub(crate) is_installed: bool,
    pub(crate) installed_release_tag: Option<String>,
    pub(crate) installed_version_name: Option<String>,
    pub(crate) latest_release: Option<ReleaseInfo>,
    pub(crate) last_checked_at: Option<String>,
    pub(crate) last_check_error: Option<String>,
    pub(crate) pending_release_tag: Option<String>,
}

impl TrackedRepoApp {
    /// Determines whether the tracked repository has a newer release or updated APK asset
    /// compared to the version currently installed on the device.
    #[must_use]
    pub(crate) fn has_update(&self) -> bool {
        let Some(latest) = &self.latest_release else {
            return false;
        };
        let Some(installed_tag) = &self.installed_release_tag else {
            return false;
        };

        if latest.tag_name != *installed_tag {
            return true;
        }
        if let Some(installed_asset_id) = self.installed_asset_id
            && latest.apk_asset.id != installed_asset_id
        {
            return true;
        }
        if let Some(installed_updated_at) = &self.installed_asset_updated_at
            && !latest.apk_asset.updated_at.is_empty()
            && latest.apk_asset.updated_at != *installed_updated_at
        {
            return true;
        }

        false
    }

    /// Reconciles this tracked app's installation & pending-install state with the actual
    /// Android `PackageManager` state. Returns `true` if the tracked record changed.
    pub(crate) fn reconcile_with_package(&mut self, pkg: Option<&PackageStatus>) -> bool {
        let mut changed = false;

        if let Some(pending) = self.pending_install.clone()
            && let Some(status) = pkg
            && status.installed
        {
            let installed_code = status.version_code.unwrap_or_default();
            let current_update_ms = status.last_update_time_ms.unwrap_or_default();
            let was_newly_installed = pending.previous_last_update_time_ms.is_none();
            let was_updated = pending
                .previous_last_update_time_ms
                .is_some_and(|prev| current_update_ms > prev);
            let version_matches = installed_code >= pending.apk_version_code;

            if (was_newly_installed || was_updated) && version_matches {
                self.package_name = Some(pending.package_name);
                if let Some(label) = &status.label
                    && !label.trim().is_empty()
                {
                    self.display_name.clone_from(label);
                }
                self.installed_release_tag = Some(pending.release_tag);
                self.installed_asset_id = Some(pending.asset_id);
                self.installed_asset_updated_at = Some(pending.asset_updated_at);
                self.installed_version_code = status.version_code;
                self.installed_version_name
                    .clone_from(&status.version_name);
                if status.icon_data_url.is_some() {
                    self.icon_data_url.clone_from(&status.icon_data_url);
                }
                self.is_installed = true;
                self.pending_install = None;
                changed = true;
            }
        }

        if let Some(status) = pkg {
            if !status.installed && (self.installed_release_tag.is_some() || self.is_installed) {
                // App was uninstalled externally on the device.
                self.is_installed = false;
                self.installed_release_tag = None;
                self.installed_asset_id = None;
                self.installed_asset_updated_at = None;
                self.installed_version_code = None;
                self.installed_version_name = None;
                changed = true;
            } else if status.installed {
                if !self.is_installed {
                    self.is_installed = true;
                    changed = true;
                }
                if let Some(label) = &status.label
                    && !label.trim().is_empty()
                    && self.display_name != *label
                {
                    self.display_name.clone_from(label);
                    changed = true;
                }
                if status.icon_data_url.is_some() && self.icon_data_url != status.icon_data_url {
                    self.icon_data_url.clone_from(&status.icon_data_url);
                    changed = true;
                }
                if self.installed_version_code != status.version_code {
                    self.installed_version_code = status.version_code;
                    changed = true;
                }
                if self.installed_version_name != status.version_name {
                    self.installed_version_name
                        .clone_from(&status.version_name);
                    changed = true;
                }
            }
        }

        changed
    }

    #[must_use]
    pub(crate) fn to_view(&self, installed_map: &HashMap<&str, &InstalledApp>) -> RepoAppView {
        let installed_device_app = self
            .package_name
            .as_deref()
            .and_then(|pkg| installed_map.get(pkg).copied());

        let is_installed = (installed_device_app.is_some() || self.is_installed)
            && self.installed_release_tag.is_some();
        let has_update = is_installed && self.has_update();
        let icon_data_url = installed_device_app
            .and_then(|a| a.icon_data_url.clone())
            .or_else(|| self.icon_data_url.clone());

        let status = if self.pending_install.is_some() {
            RepoAppStatus::AwaitingConfirmation
        } else if has_update {
            RepoAppStatus::UpdateAvailable
        } else if is_installed {
            RepoAppStatus::InstalledUpToDate
        } else {
            RepoAppStatus::NotInstalled
        };

        RepoAppView {
            repo: self.repo.clone(),
            display_name: self.display_name.clone(),
            package_name: self.package_name.clone(),
            icon_data_url,
            status,
            has_update,
            is_installed,
            installed_release_tag: self.installed_release_tag.clone(),
            installed_version_name: self.installed_version_name.clone(),
            latest_release: self.latest_release.clone(),
            last_checked_at: self.last_checked_at.clone(),
            last_check_error: self.last_check_error.clone(),
            pending_release_tag: self.pending_install.as_ref().map(|p| p.release_tag.clone()),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct OsUpdateView {
    pub(crate) has_update: bool,
    pub(crate) current_version: Option<String>,
    pub(crate) latest_release: Option<ReleaseInfo>,
}

/// Returns `true` when `latest_tag` represents a newer Phlo OS build than `current_version`.
///
/// Release tags follow `vYYYY.MM.DD-HHMM` while Android `versionName` is `YYYY.MM.DD-HHMM`,
/// so stripping a leading `v` allows monotonic comparison for datetime versions without
/// false-positive downgrade prompts.
#[must_use]
pub(crate) fn is_newer_os_release(current_version: Option<&str>, latest_tag: &str) -> bool {
    let Some(raw_current) = current_version else {
        return false;
    };
    let current = strip_v_prefix(raw_current.trim());
    let latest = strip_v_prefix(latest_tag.trim());

    if current.is_empty() || latest.is_empty() || current == latest {
        return false;
    }

    if looks_like_datetime_version(current) && looks_like_datetime_version(latest) {
        return latest > current;
    }

    true
}

fn strip_v_prefix(version: &str) -> &str {
    version
        .strip_prefix('v')
        .or_else(|| version.strip_prefix('V'))
        .unwrap_or(version)
}

fn looks_like_datetime_version(version: &str) -> bool {
    let mut chars = version.chars();
    let year_ok = chars.by_ref().take(4).all(|c| c.is_ascii_digit());
    let dot_ok = chars.next() == Some('.');
    year_ok && dot_ok && version.len() >= 15
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct RegistryState {
    pub(crate) version: u32,
    pub(crate) repo_apps: Vec<TrackedRepoApp>,
    pub(crate) github_token: Option<String>,
    #[serde(default)]
    pub(crate) os_latest_release: Option<ReleaseInfo>,
}

/// Loads persisted state from disk, returning [`RegistryState::default`] if the file does not exist.
///
/// # Errors
/// Returns [`AppError`] if the file exists but cannot be read or parsed.
pub(crate) fn load_state(path: &Path) -> Result<RegistryState, AppError> {
    if !path.exists() {
        return Ok(RegistryState {
            version: STATE_VERSION,
            ..RegistryState::default()
        });
    }
    let bytes = std::fs::read(path)?;
    let state: RegistryState = serde_json::from_slice(&bytes)?;
    Ok(state)
}

/// Atomically persists state to disk using a temporary file and rename.
///
/// # Errors
/// Returns [`AppError`] on serialization or filesystem failure.
#[cfg(test)]
pub(crate) fn save_state(path: &Path, state: &RegistryState) -> Result<(), AppError> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let json = serde_json::to_vec_pretty(state)?;
    let tmp_path = path.with_extension("json.tmp");
    std::fs::write(&tmp_path, json)?;
    std::fs::rename(&tmp_path, path)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use tauri_plugin_phlo_launcher::PackageStatus;

    use super::{
        PendingInstall, RegistryState, TrackedRepoApp, is_newer_os_release, load_state, save_state,
    };
    use crate::github::{ApkAsset, ReleaseInfo};

    fn sample_release(tag: &str, asset_id: u64, updated_at: &str) -> ReleaseInfo {
        ReleaseInfo {
            tag_name: tag.to_owned(),
            name: format!("Release {tag}"),
            body: String::from("Changelog"),
            published_at: String::from("2026-06-01T12:00:00Z"),
            html_url: format!("https://github.com/madsbuch/learn-polish/releases/tag/{tag}"),
            prerelease: false,
            apk_asset: ApkAsset {
                id: asset_id,
                name: String::from("learn-polish.apk"),
                size: 4_000_000,
                download_url: String::from("https://example.com/learn-polish.apk"),
                updated_at: updated_at.to_owned(),
            },
        }
    }

    fn sample_tracked() -> TrackedRepoApp {
        TrackedRepoApp {
            repo: String::from("madsbuch/learn-polish"),
            canonical_id: String::from("madsbuch/learn-polish"),
            display_name: String::from("learn-polish"),
            package_name: Some(String::from("com.madsbuch.learnpolish")),
            icon_data_url: None,
            is_installed: true,
            installed_release_tag: Some(String::from("v1.0.0")),
            installed_asset_id: Some(100),
            installed_asset_updated_at: Some(String::from("2026-06-01T12:00:00Z")),
            installed_version_code: Some(1),
            installed_version_name: Some(String::from("1.0.0")),
            latest_release: Some(sample_release("v1.0.0", 100, "2026-06-01T12:00:00Z")),
            last_checked_at: None,
            last_check_error: None,
            pending_install: None,
            added_at: String::from("2026-06-01T12:00:00Z"),
        }
    }

    #[test]
    fn detects_update_when_tag_or_asset_changes() {
        let mut app = sample_tracked();
        assert!(!app.has_update());

        app.latest_release = Some(sample_release("v1.1.0", 101, "2026-06-02T12:00:00Z"));
        assert!(app.has_update());

        // Even with the same rolling tag (e.g. "latest"), a replaced APK asset triggers an update.
        app.latest_release = Some(sample_release("v1.0.0", 202, "2026-06-03T12:00:00Z"));
        assert!(app.has_update());
    }

    #[test]
    fn reconciles_pending_install_upon_package_appearance() {
        let mut app = sample_tracked();
        app.installed_release_tag = None;
        app.installed_asset_id = None;
        app.installed_asset_updated_at = None;
        app.pending_install = Some(PendingInstall {
            release_tag: String::from("v1.2.0"),
            asset_id: 300,
            asset_updated_at: String::from("2026-06-05T00:00:00Z"),
            package_name: String::from("com.madsbuch.learnpolish"),
            apk_version_code: 2,
            apk_version_name: Some(String::from("1.2.0")),
            requested_at_ms: 1_000,
            previous_last_update_time_ms: None,
        });

        let pkg = PackageStatus {
            installed: true,
            package_name: String::from("com.madsbuch.learnpolish"),
            label: Some(String::from("Learn Polish")),
            version_name: Some(String::from("1.2.0")),
            version_code: Some(2),
            last_update_time_ms: Some(2_000),
            icon_data_url: None,
        };

        let changed = app.reconcile_with_package(Some(&pkg));
        assert!(changed);
        assert!(app.pending_install.is_none());
        assert_eq!(app.installed_release_tag.as_deref(), Some("v1.2.0"));
        assert_eq!(app.display_name, "Learn Polish");
    }

    #[test]
    fn roundtrips_state_atomically() {
        let dir = tempfile::tempdir();
        assert!(dir.is_ok());
        if let Ok(temp) = dir {
            let path = temp.path().join("state.json");
            let state = RegistryState {
                repo_apps: vec![sample_tracked()],
                ..RegistryState::default()
            };
            assert!(save_state(&path, &state).is_ok());
            let loaded = load_state(&path);
            assert!(loaded.is_ok());
            if let Ok(restored) = loaded {
                assert_eq!(restored.repo_apps.len(), 1);
            }
        }
    }

    #[test]
    fn compares_os_datetime_versions_without_downgrading() {
        assert!(!is_newer_os_release(None, "v2026.12.04-1200"));
        assert!(!is_newer_os_release(
            Some("2026.12.04-1200"),
            "v2026.12.04-1200"
        ));
        assert!(is_newer_os_release(
            Some("2026.12.04-0915"),
            "v2026.12.04-1200"
        ));
        assert!(!is_newer_os_release(
            Some("2026.12.04-1300"),
            "v2026.12.04-1200"
        ));
        assert!(is_newer_os_release(Some("0.1.0"), "v2026.12.04-1200"));
    }
}
