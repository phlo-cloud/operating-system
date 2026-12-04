use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use chrono::Utc;
use reqwest::Client;
use serde::Serialize;
use tauri::{AppHandle, Emitter, Runtime};
use tauri_plugin_phlo_launcher::{
    InstallApkResponse, InstalledApp, LauncherStatus, PackageStatus, PhloLauncherExt,
};

use crate::error::AppError;
use crate::github::{self, ReleaseInfo};
use crate::repo::RepoSlug;
use crate::store::{
    OsUpdateView, PendingInstall, RegistryState, RepoAppView, TrackedRepoApp, is_newer_os_release,
    load_state, save_state,
};

pub(crate) const EVENT_DOWNLOAD_PROGRESS: &str = "phlo://download-progress";
pub(crate) const SELF_REPO_SLUG: &str = "phlo-cloud/operating-system";
pub(crate) const SELF_PACKAGE_NAME: &str = "cloud.phlo.os";

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct DownloadProgressEvent {
    pub(crate) repo: String,
    pub(crate) stage: String,
    pub(crate) downloaded_bytes: u64,
    pub(crate) total_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct OsSnapshot {
    pub(crate) repo_apps: Vec<RepoAppView>,
    pub(crate) device_apps: Vec<InstalledApp>,
    pub(crate) launcher_status: LauncherStatus,
    pub(crate) has_github_token: bool,
    pub(crate) updates_available_count: usize,
    pub(crate) os_update: OsUpdateView,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct InstallActionResult {
    pub(crate) snapshot: OsSnapshot,
    pub(crate) install_status: String,
    pub(crate) message: String,
}

#[derive(Debug)]
pub(crate) struct AppManager {
    state_path: PathBuf,
    apks_dir: PathBuf,
    state: Mutex<RegistryState>,
    client: Client,
}

impl AppManager {
    /// Initializes the manager, loading persisted tracked repo apps from `data_dir`.
    ///
    /// # Errors
    /// Returns [`AppError`] if the HTTP client or state file fails to initialize.
    pub(crate) fn new(data_dir: &Path, cache_dir: &Path) -> Result<Self, AppError> {
        let state_path = data_dir.join("phlo-state.json");
        let apks_dir = cache_dir.join("apks");
        let state = load_state(&state_path)?;
        let client = Client::builder()
            .connect_timeout(std::time::Duration::from_secs(15))
            .build()?;

        Ok(Self {
            state_path,
            apks_dir,
            state: Mutex::new(state),
            client,
        })
    }

    /// Reconciles tracked repository apps with installed Android packages and builds a full snapshot.
    ///
    /// # Errors
    /// Returns [`AppError`] if querying Android packages or saving reconciled state fails.
    pub(crate) fn build_snapshot<R: Runtime>(
        &self,
        app: &AppHandle<R>,
    ) -> Result<OsSnapshot, AppError> {
        let launcher = app.phlo_launcher();
        let installed_apps = launcher.list_installed_apps()?.apps;
        let launcher_status = launcher.get_launcher_status()?;

        let installed_by_pkg: HashMap<&str, &InstalledApp> = installed_apps
            .iter()
            .map(|a| (a.package_name.as_str(), a))
            .collect();

        let current_os_version = if let Some(dev_app) = installed_by_pkg.get(SELF_PACKAGE_NAME) {
            dev_app.version_name.clone()
        } else if launcher_status.is_android {
            launcher
                .get_package_info(SELF_PACKAGE_NAME)
                .ok()
                .filter(|s| s.installed)
                .and_then(|s| s.version_name)
        } else {
            None
        };

        let (mut repo_views, has_github_token, os_latest_release) = self.with_state_mut(|state| {
            let mut dirty = false;

            for tracked in &mut state.repo_apps {
                let pkg_to_check = tracked
                    .pending_install
                    .as_ref()
                    .map(|p| p.package_name.as_str())
                    .or(tracked.package_name.as_deref());

                if let Some(pkg_name) = pkg_to_check {
                    let status = if let Some(dev_app) = installed_by_pkg.get(pkg_name) {
                        Some(PackageStatus {
                            installed: true,
                            package_name: dev_app.package_name.clone(),
                            label: Some(dev_app.label.clone()),
                            version_name: dev_app.version_name.clone(),
                            version_code: Some(dev_app.version_code),
                            last_update_time_ms: Some(dev_app.last_update_time_ms),
                            icon_data_url: dev_app.icon_data_url.clone(),
                        })
                    } else if launcher_status.is_android {
                        launcher.get_package_info(pkg_name).ok()
                    } else {
                        None
                    };

                    if tracked.reconcile_with_package(status.as_ref()) {
                        dirty = true;
                    }
                }
            }

            if dirty {
                save_state(&self.state_path, state)?;
            }

            let views: Vec<RepoAppView> = state
                .repo_apps
                .iter()
                .map(|tracked| tracked.to_view(&installed_by_pkg))
                .collect();

            let has_token = state
                .github_token
                .as_deref()
                .is_some_and(|t| !t.trim().is_empty());

            Ok((views, has_token, state.os_latest_release.clone()))
        })?;

        // Surface apps with available updates first, then alphabetical by display name.
        repo_views.sort_by(|a, b| {
            b.has_update.cmp(&a.has_update).then_with(|| {
                a.display_name
                    .to_ascii_lowercase()
                    .cmp(&b.display_name.to_ascii_lowercase())
            })
        });

        let updates_available_count = repo_views.iter().filter(|a| a.has_update).count();
        let has_os_update = launcher_status.is_android
            && os_latest_release
                .as_ref()
                .is_some_and(|rel| is_newer_os_release(current_os_version.as_deref(), &rel.tag_name));

        Ok(OsSnapshot {
            repo_apps: repo_views,
            device_apps: installed_apps,
            launcher_status,
            has_github_token,
            updates_available_count,
            os_update: OsUpdateView {
                has_update: has_os_update,
                current_version: current_os_version,
                latest_release: os_latest_release,
            },
        })
    }

    /// Adds a repository (`org/repo`), fetches its newest GitHub release APK, downloads it,
    /// inspects its Android package metadata, and launches Android's package installer.
    ///
    /// # Errors
    /// Returns [`AppError`] on invalid repo syntax, GitHub/network errors, or installer errors.
    pub(crate) async fn add_and_install_repo<R: Runtime>(
        &self,
        app: &AppHandle<R>,
        repo_input: &str,
    ) -> Result<InstallActionResult, AppError> {
        let slug = RepoSlug::parse(repo_input)?;
        let launcher_status = app.phlo_launcher().get_launcher_status()?;
        let token = self.current_token();

        emit_progress(app, &slug.to_string(), "fetching_release", 0, 0);

        let release = github::fetch_latest_release(
            &self.client,
            &slug,
            token.as_deref(),
            &launcher_status.supported_abis,
        )
        .await?;

        let now = Utc::now().to_rfc3339();
        let canonical = slug.canonical_id();
        self.with_state_mut(|state| {
            if let Some(existing) = state
                .repo_apps
                .iter_mut()
                .find(|entry| entry.canonical_id == canonical)
            {
                existing.latest_release = Some(release.clone());
                existing.last_checked_at = Some(now);
                existing.last_check_error = None;
            } else {
                state.repo_apps.push(TrackedRepoApp {
                    repo: slug.to_string(),
                    canonical_id: canonical,
                    display_name: slug.name().to_owned(),
                    package_name: None,
                    installed_release_tag: None,
                    installed_asset_id: None,
                    installed_asset_updated_at: None,
                    installed_version_code: None,
                    installed_version_name: None,
                    latest_release: Some(release.clone()),
                    last_checked_at: Some(now.clone()),
                    last_check_error: None,
                    pending_install: None,
                    added_at: now,
                });
            }
            save_state(&self.state_path, state)
        })?;

        self.download_and_trigger_install(app, &slug, &release, token.as_deref())
            .await
    }

    /// Downloads the latest release APK for an already-tracked repository and starts Android installation/update.
    ///
    /// # Errors
    /// Returns [`AppError`] if the repo is not tracked or download/install fails.
    pub(crate) async fn install_or_update_repo<R: Runtime>(
        &self,
        app: &AppHandle<R>,
        repo_input: &str,
    ) -> Result<InstallActionResult, AppError> {
        let slug = RepoSlug::parse(repo_input)?;
        let canonical = slug.canonical_id();
        let launcher_status = app.phlo_launcher().get_launcher_status()?;
        let token = self.current_token();

        emit_progress(app, &slug.to_string(), "fetching_release", 0, 0);

        let release = github::fetch_latest_release(
            &self.client,
            &slug,
            token.as_deref(),
            &launcher_status.supported_abis,
        )
        .await?;

        let now = Utc::now().to_rfc3339();
        self.with_state_mut(|state| {
            let entry = state
                .repo_apps
                .iter_mut()
                .find(|entry| entry.canonical_id == canonical)
                .ok_or_else(|| AppError::RepoNotFound(slug.to_string()))?;
            entry.latest_release = Some(release.clone());
            entry.last_checked_at = Some(now);
            entry.last_check_error = None;
            save_state(&self.state_path, state)
        })?;

        self.download_and_trigger_install(app, &slug, &release, token.as_deref())
            .await
    }

    /// Checks GitHub for newer releases across all tracked repository apps.
    ///
    /// # Errors
    /// Returns [`AppError`] if state persistence or launcher reconciliation fails.
    pub(crate) async fn check_all_updates<R: Runtime>(
        &self,
        app: &AppHandle<R>,
    ) -> Result<OsSnapshot, AppError> {
        let launcher_status = app.phlo_launcher().get_launcher_status()?;
        let token = self.current_token();
        let repos = self.with_state(|state| {
            state
                .repo_apps
                .iter()
                .map(|r| r.repo.clone())
                .collect::<Vec<_>>()
        });

        let mut results: Vec<(String, Result<ReleaseInfo, String>)> =
            Vec::with_capacity(repos.len());
        for repo in repos {
            if let Ok(slug) = RepoSlug::parse(&repo) {
                let res = github::fetch_latest_release(
                    &self.client,
                    &slug,
                    token.as_deref(),
                    &launcher_status.supported_abis,
                )
                .await
                .map_err(|err| err.to_string());
                results.push((slug.canonical_id(), res));
            }
        }

        let os_release_outcome = if let Ok(os_slug) = RepoSlug::parse(SELF_REPO_SLUG) {
            github::fetch_latest_release(
                &self.client,
                &os_slug,
                token.as_deref(),
                &launcher_status.supported_abis,
            )
            .await
            .ok()
        } else {
            None
        };

        let now = Utc::now().to_rfc3339();
        self.with_state_mut(|state| {
            if let Some(os_release) = os_release_outcome {
                state.os_latest_release = Some(os_release);
            }
            for (canonical, outcome) in results {
                if let Some(entry) = state
                    .repo_apps
                    .iter_mut()
                    .find(|e| e.canonical_id == canonical)
                {
                    entry.last_checked_at = Some(now.clone());
                    match outcome {
                        Ok(release) => {
                            entry.latest_release = Some(release);
                            entry.last_check_error = None;
                        }
                        Err(err_msg) => {
                            entry.last_check_error = Some(err_msg);
                        }
                    }
                }
            }
            save_state(&self.state_path, state)
        })?;

        self.build_snapshot(app)
    }

    /// Downloads the newest Phlo OS release APK (`phlo-cloud/operating-system`) and launches
    /// Android's system package installer to upgrade Phlo OS itself.
    ///
    /// # Errors
    /// Returns [`AppError`] on GitHub/network errors, APK inspection errors, or installer errors.
    pub(crate) async fn install_os_update<R: Runtime>(
        &self,
        app: &AppHandle<R>,
    ) -> Result<InstallActionResult, AppError> {
        let slug = RepoSlug::parse(SELF_REPO_SLUG)?;
        let launcher_status = app.phlo_launcher().get_launcher_status()?;
        let token = self.current_token();

        emit_progress(app, SELF_REPO_SLUG, "fetching_release", 0, 0);

        let release = github::fetch_latest_release(
            &self.client,
            &slug,
            token.as_deref(),
            &launcher_status.supported_abis,
        )
        .await?;

        self.with_state_mut(|state| {
            state.os_latest_release = Some(release.clone());
            save_state(&self.state_path, state)
        })?;

        let apk_filename = format!("phlo-os-self-{}.apk", release.apk_asset.id);
        let apk_path = self.apks_dir.join(apk_filename);

        emit_progress(
            app,
            SELF_REPO_SLUG,
            "downloading",
            0,
            release.apk_asset.size,
        );

        github::download_apk(
            &self.client,
            &release.apk_asset,
            &apk_path,
            token.as_deref(),
            |downloaded, total| {
                emit_progress(app, SELF_REPO_SLUG, "downloading", downloaded, total);
            },
        )
        .await?;

        emit_progress(
            app,
            SELF_REPO_SLUG,
            "inspecting",
            release.apk_asset.size,
            release.apk_asset.size,
        );

        let apk_path_str = apk_path.to_string_lossy().into_owned();
        let launcher = app.phlo_launcher();
        let _inspection = launcher.inspect_apk(&apk_path_str)?;
        let install_response: InstallApkResponse = launcher.install_apk(&apk_path_str)?;

        emit_progress(app, SELF_REPO_SLUG, "idle", 0, 0);

        let snapshot = self.build_snapshot(app)?;
        Ok(InstallActionResult {
            snapshot,
            install_status: install_response.status,
            message: install_response.message,
        })
    }

    /// Removes a repository from Phlo OS tracking.
    ///
    /// # Errors
    /// Returns [`AppError`] on invalid repo slug or persistence error.
    pub(crate) fn remove_repo<R: Runtime>(
        &self,
        app: &AppHandle<R>,
        repo_input: &str,
    ) -> Result<OsSnapshot, AppError> {
        let slug = RepoSlug::parse(repo_input)?;
        let canonical = slug.canonical_id();
        self.with_state_mut(|state| {
            state
                .repo_apps
                .retain(|entry| entry.canonical_id != canonical);
            save_state(&self.state_path, state)
        })?;
        self.build_snapshot(app)
    }

    /// Stores or clears the optional GitHub Personal Access Token.
    ///
    /// # Errors
    /// Returns [`AppError`] on persistence error.
    pub(crate) fn set_github_token<R: Runtime>(
        &self,
        app: &AppHandle<R>,
        token: Option<String>,
    ) -> Result<OsSnapshot, AppError> {
        self.with_state_mut(|state| {
            state.github_token = token
                .map(|t| t.trim().to_owned())
                .filter(|t| !t.is_empty());
            save_state(&self.state_path, state)
        })?;
        self.build_snapshot(app)
    }

    async fn download_and_trigger_install<R: Runtime>(
        &self,
        app: &AppHandle<R>,
        slug: &RepoSlug,
        release: &ReleaseInfo,
        token: Option<&str>,
    ) -> Result<InstallActionResult, AppError> {
        let repo_label = slug.to_string();
        let apk_filename = format!("{}-{}.apk", slug.safe_file_stem(), release.apk_asset.id);
        let apk_path = self.apks_dir.join(apk_filename);

        emit_progress(app, &repo_label, "downloading", 0, release.apk_asset.size);

        github::download_apk(
            &self.client,
            &release.apk_asset,
            &apk_path,
            token,
            |downloaded, total| {
                emit_progress(app, &repo_label, "downloading", downloaded, total);
            },
        )
        .await?;

        emit_progress(
            app,
            &repo_label,
            "inspecting",
            release.apk_asset.size,
            release.apk_asset.size,
        );

        let apk_path_str = apk_path.to_string_lossy().into_owned();
        let launcher = app.phlo_launcher();
        let inspection = launcher.inspect_apk(&apk_path_str)?;

        let existing_pkg_status = launcher.get_package_info(&inspection.package_name).ok();
        let previous_update_ms = existing_pkg_status
            .as_ref()
            .filter(|s| s.installed)
            .and_then(|s| s.last_update_time_ms);

        let install_response: InstallApkResponse = launcher.install_apk(&apk_path_str)?;

        let canonical = slug.canonical_id();
        self.with_state_mut(|state| {
            if let Some(entry) = state
                .repo_apps
                .iter_mut()
                .find(|e| e.canonical_id == canonical)
            {
                entry.package_name = Some(inspection.package_name.clone());
                if !inspection.label.trim().is_empty() {
                    entry.display_name.clone_from(&inspection.label);
                }

                if install_response.status == "installer_launched" {
                    entry.pending_install = Some(PendingInstall {
                        release_tag: release.tag_name.clone(),
                        asset_id: release.apk_asset.id,
                        asset_updated_at: release.apk_asset.updated_at.clone(),
                        package_name: inspection.package_name,
                        apk_version_code: inspection.version_code,
                        apk_version_name: inspection.version_name,
                        requested_at_ms: Utc::now().timestamp_millis(),
                        previous_last_update_time_ms: previous_update_ms,
                    });
                }
            }
            save_state(&self.state_path, state)
        })?;

        emit_progress(app, &repo_label, "idle", 0, 0);

        let snapshot = self.build_snapshot(app)?;
        Ok(InstallActionResult {
            snapshot,
            install_status: install_response.status,
            message: install_response.message,
        })
    }

    fn current_token(&self) -> Option<String> {
        self.with_state(|state| state.github_token.clone())
    }

    fn with_state<T>(&self, f: impl FnOnce(&RegistryState) -> T) -> T {
        let guard = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        f(&guard)
    }

    fn with_state_mut<T>(
        &self,
        f: impl FnOnce(&mut RegistryState) -> Result<T, AppError>,
    ) -> Result<T, AppError> {
        let mut guard = self
            .state
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        f(&mut guard)
    }
}

fn emit_progress<R: Runtime>(
    app: &AppHandle<R>,
    repo: &str,
    stage: &str,
    downloaded_bytes: u64,
    total_bytes: u64,
) {
    let payload = DownloadProgressEvent {
        repo: repo.to_owned(),
        stage: stage.to_owned(),
        downloaded_bytes,
        total_bytes,
    };
    let _ = app.emit(EVENT_DOWNLOAD_PROGRESS, payload);
}
