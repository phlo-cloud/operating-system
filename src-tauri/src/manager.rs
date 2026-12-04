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

use crate::agent::{self, AgentReply, ChatMessage};
use crate::catalogue::{self, CatalogueEntry};
use crate::db::Database;
use crate::error::AppError;
use crate::github::{self, ReleaseInfo};
use crate::repo::RepoSlug;
use crate::store::{
    OsUpdateView, PendingInstall, RepoAppView, TrackedRepoApp, is_newer_os_release,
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
    pub(crate) has_openrouter_key: bool,
    pub(crate) catalogue: Vec<CatalogueEntry>,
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
    apks_dir: PathBuf,
    db: Mutex<Database>,
    client: Client,
}

impl AppManager {
    /// Initializes the manager, opening the `SQLite` database in `data_dir` and performing
    /// a one-time migration from `phlo-state.json` if present.
    ///
    /// # Errors
    /// Returns [`AppError`] if the HTTP client or `SQLite` database fails to initialize.
    pub(crate) fn new(data_dir: &Path, cache_dir: &Path) -> Result<Self, AppError> {
        let db_path = data_dir.join("phlo.sqlite");
        let legacy_json_path = data_dir.join("phlo-state.json");
        let apks_dir = cache_dir.join("apks");
        let database = Database::open(&db_path, Some(&legacy_json_path))?;
        let client = Client::builder()
            .connect_timeout(std::time::Duration::from_secs(15))
            .build()?;

        Ok(Self {
            apks_dir,
            db: Mutex::new(database),
            client,
        })
    }

    /// Returns a snapshot immediately from `SQLite` without touching Android `PackageManager`.
    /// Used on cold start so registered apps and their cached icons render on frame 1.
    ///
    /// # Errors
    /// Returns [`AppError`] if querying `SQLite` fails.
    pub(crate) fn build_cached_snapshot(&self) -> Result<OsSnapshot, AppError> {
        self.with_db(|db| {
            let tracked = db.list_repo_apps()?;
            let device_apps = db.list_cached_device_apps()?;
            let launcher_status = db.cached_launcher_status()?.unwrap_or_else(default_launcher_status);
            let settings = read_snapshot_settings(db, None)?;

            Ok(assemble_snapshot(
                &tracked,
                device_apps,
                launcher_status,
                settings,
            ))
        })
    }

    /// Fast reconciliation: checks `LauncherStatus` and `get_package_info` ONLY for tracked
    /// repository apps and Phlo OS itself (never scans all installed device apps).
    ///
    /// # Errors
    /// Returns [`AppError`] if launcher status or `SQLite` persistence fails.
    pub(crate) fn reconcile_tracked_apps<R: Runtime>(
        &self,
        app: &AppHandle<R>,
    ) -> Result<OsSnapshot, AppError> {
        let launcher = app.phlo_launcher();
        let launcher_status = launcher.get_launcher_status()?;

        let mut tracked = self.with_db(Database::list_repo_apps)?;
        let mut dirty_apps: Vec<TrackedRepoApp> = Vec::new();

        if launcher_status.is_android {
            for entry in &mut tracked {
                let pkg_to_check = entry
                    .pending_install
                    .as_ref()
                    .map(|p| p.package_name.as_str())
                    .or(entry.package_name.as_deref());

                if let Some(pkg_name) = pkg_to_check {
                    let status = launcher.get_package_info(pkg_name).ok();
                    if entry.reconcile_with_package(status.as_ref()) {
                        dirty_apps.push(entry.clone());
                    }
                }
            }
        }

        let current_os_version = if launcher_status.is_android {
            launcher
                .get_package_info(SELF_PACKAGE_NAME)
                .ok()
                .filter(|s| s.installed)
                .and_then(|s| s.version_name)
        } else {
            None
        };

        self.with_db(|db| {
            db.set_cached_launcher_status(&launcher_status)?;
            if current_os_version.is_some() {
                db.set_os_current_version(current_os_version.as_deref())?;
            }
            for updated in &dirty_apps {
                db.upsert_repo_app(updated)?;
            }
            let device_apps = db.list_cached_device_apps()?;
            let settings = read_snapshot_settings(db, current_os_version)?;

            Ok(assemble_snapshot(
                &tracked,
                device_apps,
                launcher_status,
                settings,
            ))
        })
    }

    /// Scans all installed Android apps, updates the `SQLite` device-apps cache, reconciles
    /// tracked repo apps against the fresh list, and returns a full snapshot.
    ///
    /// # Errors
    /// Returns [`AppError`] if querying Android packages or persisting to `SQLite` fails.
    pub(crate) fn refresh_device_apps<R: Runtime>(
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

        let mut tracked = self.with_db(Database::list_repo_apps)?;
        let mut dirty_apps: Vec<TrackedRepoApp> = Vec::new();

        for entry in &mut tracked {
            let pkg_to_check = entry
                .pending_install
                .as_ref()
                .map(|p| p.package_name.as_str())
                .or(entry.package_name.as_deref());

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

                if entry.reconcile_with_package(status.as_ref()) {
                    dirty_apps.push(entry.clone());
                }
            }
        }

        self.with_db(|db| {
            db.replace_cached_device_apps(&installed_apps)?;
            db.set_cached_launcher_status(&launcher_status)?;
            if current_os_version.is_some() {
                db.set_os_current_version(current_os_version.as_deref())?;
            }
            for updated in &dirty_apps {
                db.upsert_repo_app(updated)?;
            }
            let settings = read_snapshot_settings(db, current_os_version)?;

            Ok(assemble_snapshot(
                &tracked,
                installed_apps,
                launcher_status,
                settings,
            ))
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
        self.with_db(|db| {
            let updated = match db.find_repo_app(&canonical)? {
                Some(mut existing) => {
                    existing.latest_release = Some(release.clone());
                    existing.last_checked_at = Some(now);
                    existing.last_check_error = None;
                    existing
                }
                None => TrackedRepoApp {
                    repo: slug.to_string(),
                    canonical_id: canonical,
                    display_name: slug.name().to_owned(),
                    package_name: None,
                    icon_data_url: None,
                    is_installed: false,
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
                },
            };
            db.upsert_repo_app(&updated)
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
        self.with_db(|db| {
            let mut entry = db
                .find_repo_app(&canonical)?
                .ok_or_else(|| AppError::RepoNotFound(slug.to_string()))?;
            entry.latest_release = Some(release.clone());
            entry.last_checked_at = Some(now);
            entry.last_check_error = None;
            db.upsert_repo_app(&entry)
        })?;

        self.download_and_trigger_install(app, &slug, &release, token.as_deref())
            .await
    }

    /// Checks GitHub for newer releases across all tracked repository apps and Phlo OS itself.
    ///
    /// # Errors
    /// Returns [`AppError`] if `SQLite` persistence or launcher reconciliation fails.
    pub(crate) async fn check_all_updates<R: Runtime>(
        &self,
        app: &AppHandle<R>,
    ) -> Result<OsSnapshot, AppError> {
        let launcher_status = app.phlo_launcher().get_launcher_status()?;
        let token = self.current_token();
        let repos = self.with_db(|db| {
            Ok(db
                .list_repo_apps()?
                .into_iter()
                .map(|r| r.repo)
                .collect::<Vec<_>>())
        })?;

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

        let catalogue_outcome = catalogue::fetch_catalogue(&self.client).await.ok();

        let now = Utc::now().to_rfc3339();
        self.with_db(|db| {
            if let Some(os_release) = os_release_outcome {
                db.set_os_latest_release(&os_release)?;
            }
            if let Some(entries) = catalogue_outcome {
                db.set_cached_catalogue(&entries)?;
            }
            for (canonical, outcome) in results {
                if let Some(mut entry) = db.find_repo_app(&canonical)? {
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
                    db.upsert_repo_app(&entry)?;
                }
            }
            Ok(())
        })?;

        self.reconcile_tracked_apps(app)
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

        self.with_db(|db| db.set_os_latest_release(&release))?;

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

        let snapshot = self.reconcile_tracked_apps(app)?;
        Ok(InstallActionResult {
            snapshot,
            install_status: install_response.status,
            message: install_response.message,
        })
    }

    /// Removes a repository from Phlo OS tracking.
    ///
    /// # Errors
    /// Returns [`AppError`] on invalid repo slug or `SQLite` error.
    pub(crate) fn remove_repo(&self, repo_input: &str) -> Result<OsSnapshot, AppError> {
        let slug = RepoSlug::parse(repo_input)?;
        let canonical = slug.canonical_id();
        self.with_db(|db| db.delete_repo_app(&canonical))?;
        self.build_cached_snapshot()
    }

    /// Stores or clears the optional GitHub Personal Access Token.
    ///
    /// # Errors
    /// Returns [`AppError`] on `SQLite` error.
    pub(crate) fn set_github_token(&self, token: Option<&str>) -> Result<OsSnapshot, AppError> {
        self.with_db(|db| db.set_github_token(token))?;
        self.build_cached_snapshot()
    }

    /// Stores or clears the `OpenRouter` API key used by the Phlo OS app-builder agent.
    ///
    /// # Errors
    /// Returns [`AppError`] on `SQLite` error.
    pub(crate) fn set_openrouter_api_key(
        &self,
        api_key: Option<&str>,
    ) -> Result<OsSnapshot, AppError> {
        self.with_db(|db| db.set_openrouter_api_key(api_key))?;
        self.build_cached_snapshot()
    }

    /// Fetches the latest Phlo app catalogue from `GitHub`, caches it in `SQLite`, and returns an
    /// updated snapshot.
    ///
    /// # Errors
    /// Returns [`AppError`] on network, JSON parsing, or `SQLite` errors.
    pub(crate) async fn fetch_catalogue(&self) -> Result<OsSnapshot, AppError> {
        let entries = catalogue::fetch_catalogue(&self.client).await?;
        self.with_db(|db| db.set_cached_catalogue(&entries))?;
        self.build_cached_snapshot()
    }

    /// Sends a conversation to the `OpenRouter` agent using the saved API key and current
    /// catalogue/installed-app context.
    ///
    /// # Errors
    /// Returns [`AppError`] if no `OpenRouter` key is configured or the `OpenRouter` request fails.
    pub(crate) async fn agent_chat(&self, messages: &[ChatMessage]) -> Result<AgentReply, AppError> {
        let (api_key, catalogue, tracked_repos) = self.with_db(|db| {
            let key = db.openrouter_api_key()?;
            let cat = db.cached_catalogue()?;
            let repos = db
                .list_repo_apps()?
                .into_iter()
                .map(|r| r.repo)
                .collect::<Vec<_>>();
            Ok((key, cat, repos))
        })?;

        let key = api_key.ok_or(AppError::OpenRouterKeyMissing)?;
        agent::chat_with_agent(&self.client, &key, messages, &catalogue, &tracked_repos).await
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
        self.with_db(|db| {
            if let Some(mut entry) = db.find_repo_app(&canonical)? {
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
                db.upsert_repo_app(&entry)?;
            }
            Ok(())
        })?;

        emit_progress(app, &repo_label, "idle", 0, 0);

        let snapshot = self.reconcile_tracked_apps(app)?;
        Ok(InstallActionResult {
            snapshot,
            install_status: install_response.status,
            message: install_response.message,
        })
    }

    fn current_token(&self) -> Option<String> {
        self.with_db(Database::github_token).ok().flatten()
    }

    fn with_db<T>(&self, f: impl FnOnce(&mut Database) -> Result<T, AppError>) -> Result<T, AppError> {
        let mut guard = self
            .db
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        f(&mut guard)
    }
}

struct SnapshotSettings {
    has_github_token: bool,
    has_openrouter_key: bool,
    current_os_version: Option<String>,
    os_latest_release: Option<ReleaseInfo>,
    catalogue: Vec<CatalogueEntry>,
}

fn read_snapshot_settings(
    db: &mut Database,
    live_os_version: Option<String>,
) -> Result<SnapshotSettings, AppError> {
    let has_github_token = db.github_token()?.is_some();
    let has_openrouter_key = db.openrouter_api_key()?.is_some();
    let current_os_version = live_os_version.or(db.os_current_version()?);
    let os_latest_release = db.os_latest_release()?;
    let catalogue = db.cached_catalogue()?;

    Ok(SnapshotSettings {
        has_github_token,
        has_openrouter_key,
        current_os_version,
        os_latest_release,
        catalogue,
    })
}

fn assemble_snapshot(
    tracked: &[TrackedRepoApp],
    device_apps: Vec<InstalledApp>,
    launcher_status: LauncherStatus,
    settings: SnapshotSettings,
) -> OsSnapshot {
    let installed_by_pkg: HashMap<&str, &InstalledApp> = device_apps
        .iter()
        .map(|a| (a.package_name.as_str(), a))
        .collect();

    let mut repo_views: Vec<RepoAppView> = tracked
        .iter()
        .map(|entry| entry.to_view(&installed_by_pkg))
        .collect();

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
        && settings
            .os_latest_release
            .as_ref()
            .is_some_and(|rel| {
                is_newer_os_release(settings.current_os_version.as_deref(), &rel.tag_name)
            });

    OsSnapshot {
        repo_apps: repo_views,
        device_apps,
        launcher_status,
        has_github_token: settings.has_github_token,
        has_openrouter_key: settings.has_openrouter_key,
        catalogue: settings.catalogue,
        updates_available_count,
        os_update: OsUpdateView {
            has_update: has_os_update,
            current_version: settings.current_os_version,
            latest_release: settings.os_latest_release,
        },
    }
}

fn default_launcher_status() -> LauncherStatus {
    LauncherStatus {
        is_android: false,
        is_default_home: false,
        can_request_package_installs: false,
        primary_abi: String::from("arm64-v8a"),
        supported_abis: Vec::new(),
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
