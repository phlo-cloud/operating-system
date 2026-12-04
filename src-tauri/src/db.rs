use std::path::Path;

use diesel::connection::SimpleConnection;
use diesel::prelude::*;
use diesel::sqlite::SqliteConnection;
use tauri_plugin_phlo_launcher::{InstalledApp, LauncherStatus};

use crate::catalogue::CatalogueEntry;
use crate::error::AppError;
use crate::github::ReleaseInfo;
use crate::schema::{device_apps_cache, os_settings, repo_apps};
use crate::store::{PendingInstall, RegistryState, TrackedRepoApp, load_state};

const SETTING_GITHUB_TOKEN: &str = "github_token";
const SETTING_OPENROUTER_API_KEY: &str = "openrouter_api_key";
const SETTING_CATALOGUE_CACHE: &str = "catalogue_cache_json";
const SETTING_OS_LATEST_RELEASE: &str = "os_latest_release_json";
const SETTING_OS_CURRENT_VERSION: &str = "os_current_version";
const SETTING_LAUNCHER_STATUS: &str = "launcher_status_json";
const SETTING_LEGACY_MIGRATED: &str = "legacy_json_migrated";

const SCHEMA_SQL: &str = "
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS repo_apps (
    canonical_id TEXT PRIMARY KEY NOT NULL,
    repo TEXT NOT NULL,
    display_name TEXT NOT NULL,
    package_name TEXT,
    icon_data_url TEXT,
    is_installed INTEGER NOT NULL DEFAULT 0,
    installed_release_tag TEXT,
    installed_asset_id INTEGER,
    installed_asset_updated_at TEXT,
    installed_version_code INTEGER,
    installed_version_name TEXT,
    latest_release_json TEXT,
    last_checked_at TEXT,
    last_check_error TEXT,
    pending_install_json TEXT,
    added_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS device_apps_cache (
    package_name TEXT PRIMARY KEY NOT NULL,
    label TEXT NOT NULL,
    version_name TEXT,
    version_code INTEGER NOT NULL,
    last_update_time_ms INTEGER NOT NULL,
    icon_data_url TEXT
);

CREATE TABLE IF NOT EXISTS os_settings (
    key TEXT PRIMARY KEY NOT NULL,
    value TEXT NOT NULL
);
";

#[derive(Debug, Clone, Queryable, Selectable, Insertable)]
#[diesel(table_name = repo_apps)]
struct RepoAppRow {
    canonical_id: String,
    repo: String,
    display_name: String,
    package_name: Option<String>,
    icon_data_url: Option<String>,
    is_installed: i32,
    installed_release_tag: Option<String>,
    installed_asset_id: Option<i64>,
    installed_asset_updated_at: Option<String>,
    installed_version_code: Option<i64>,
    installed_version_name: Option<String>,
    latest_release_json: Option<String>,
    last_checked_at: Option<String>,
    last_check_error: Option<String>,
    pending_install_json: Option<String>,
    added_at: String,
}

#[derive(Debug, Clone, Queryable, Selectable, Insertable)]
#[diesel(table_name = device_apps_cache)]
struct DeviceAppRow {
    package_name: String,
    label: String,
    version_name: Option<String>,
    version_code: i64,
    last_update_time_ms: i64,
    icon_data_url: Option<String>,
}

#[derive(Debug, Clone, Queryable, Selectable, Insertable)]
#[diesel(table_name = os_settings)]
struct SettingRow {
    key: String,
    value: String,
}

pub(crate) struct Database {
    conn: SqliteConnection,
}

impl std::fmt::Debug for Database {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Database").finish_non_exhaustive()
    }
}

impl Database {
    /// Opens or creates the `SQLite` database at `db_path`, initializes tables, and performs a
    /// one-time migration from `legacy_json_path` if present.
    ///
    /// # Errors
    /// Returns [`AppError`] if the database cannot be opened, initialized, or migrated.
    pub(crate) fn open(db_path: &Path, legacy_json_path: Option<&Path>) -> Result<Self, AppError> {
        if let Some(parent) = db_path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let path_str = db_path.to_string_lossy().into_owned();
        let mut conn = SqliteConnection::establish(&path_str)?;
        conn.batch_execute(SCHEMA_SQL)?;

        let mut db = Self { conn };
        if let Some(json_path) = legacy_json_path {
            db.migrate_legacy_json_if_needed(json_path)?;
        }
        Ok(db)
    }

    fn migrate_legacy_json_if_needed(&mut self, json_path: &Path) -> Result<(), AppError> {
        if self.get_setting(SETTING_LEGACY_MIGRATED)?.is_some() {
            return Ok(());
        }
        if json_path.exists()
            && let Ok(legacy) = load_state(json_path)
        {
            self.import_legacy_state(&legacy)?;
        }
        self.set_setting(SETTING_LEGACY_MIGRATED, "1")?;
        Ok(())
    }

    fn import_legacy_state(&mut self, legacy: &RegistryState) -> Result<(), AppError> {
        for app in &legacy.repo_apps {
            self.upsert_repo_app(app)?;
        }
        if let Some(token) = &legacy.github_token {
            self.set_setting(SETTING_GITHUB_TOKEN, token)?;
        }
        if let Some(release) = &legacy.os_latest_release {
            self.set_os_latest_release(release)?;
        }
        Ok(())
    }

    pub(crate) fn list_repo_apps(&mut self) -> Result<Vec<TrackedRepoApp>, AppError> {
        let rows = repo_apps::table
            .select(RepoAppRow::as_select())
            .load::<RepoAppRow>(&mut self.conn)?;
        rows.into_iter().map(row_to_tracked).collect()
    }

    pub(crate) fn find_repo_app(
        &mut self,
        canonical_id: &str,
    ) -> Result<Option<TrackedRepoApp>, AppError> {
        let row = repo_apps::table
            .find(canonical_id)
            .select(RepoAppRow::as_select())
            .first::<RepoAppRow>(&mut self.conn)
            .optional()?;
        row.map(row_to_tracked).transpose()
    }

    pub(crate) fn upsert_repo_app(&mut self, app: &TrackedRepoApp) -> Result<(), AppError> {
        let row = tracked_to_row(app)?;
        diesel::replace_into(repo_apps::table)
            .values(&row)
            .execute(&mut self.conn)?;
        Ok(())
    }

    pub(crate) fn delete_repo_app(&mut self, canonical_id: &str) -> Result<(), AppError> {
        diesel::delete(repo_apps::table.find(canonical_id)).execute(&mut self.conn)?;
        Ok(())
    }

    pub(crate) fn list_cached_device_apps(&mut self) -> Result<Vec<InstalledApp>, AppError> {
        let rows = device_apps_cache::table
            .order(device_apps_cache::label.asc())
            .select(DeviceAppRow::as_select())
            .load::<DeviceAppRow>(&mut self.conn)?;
        Ok(rows
            .into_iter()
            .map(|r| InstalledApp {
                package_name: r.package_name,
                label: r.label,
                version_name: r.version_name,
                version_code: r.version_code,
                last_update_time_ms: r.last_update_time_ms,
                icon_data_url: r.icon_data_url,
            })
            .collect())
    }

    pub(crate) fn replace_cached_device_apps(
        &mut self,
        apps: &[InstalledApp],
    ) -> Result<(), AppError> {
        self.conn.transaction::<_, AppError, _>(|conn| {
            diesel::delete(device_apps_cache::table).execute(conn)?;
            for app in apps {
                let row = DeviceAppRow {
                    package_name: app.package_name.clone(),
                    label: app.label.clone(),
                    version_name: app.version_name.clone(),
                    version_code: app.version_code,
                    last_update_time_ms: app.last_update_time_ms,
                    icon_data_url: app.icon_data_url.clone(),
                };
                diesel::replace_into(device_apps_cache::table)
                    .values(&row)
                    .execute(conn)?;
            }
            Ok(())
        })
    }

    pub(crate) fn github_token(&mut self) -> Result<Option<String>, AppError> {
        Ok(self
            .get_setting(SETTING_GITHUB_TOKEN)?
            .map(|t| t.trim().to_owned())
            .filter(|t| !t.is_empty()))
    }

    pub(crate) fn set_github_token(&mut self, token: Option<&str>) -> Result<(), AppError> {
        match token.map(str::trim).filter(|t| !t.is_empty()) {
            Some(clean) => self.set_setting(SETTING_GITHUB_TOKEN, clean),
            None => self.delete_setting(SETTING_GITHUB_TOKEN),
        }
    }

    pub(crate) fn openrouter_api_key(&mut self) -> Result<Option<String>, AppError> {
        Ok(self
            .get_setting(SETTING_OPENROUTER_API_KEY)?
            .map(|k| k.trim().to_owned())
            .filter(|k| !k.is_empty()))
    }

    pub(crate) fn set_openrouter_api_key(&mut self, key: Option<&str>) -> Result<(), AppError> {
        match key.map(str::trim).filter(|k| !k.is_empty()) {
            Some(clean) => self.set_setting(SETTING_OPENROUTER_API_KEY, clean),
            None => self.delete_setting(SETTING_OPENROUTER_API_KEY),
        }
    }

    pub(crate) fn cached_catalogue(&mut self) -> Result<Vec<CatalogueEntry>, AppError> {
        let Some(raw) = self.get_setting(SETTING_CATALOGUE_CACHE)? else {
            return Ok(Vec::new());
        };
        Ok(serde_json::from_str(&raw).unwrap_or_default())
    }

    pub(crate) fn set_cached_catalogue(
        &mut self,
        entries: &[CatalogueEntry],
    ) -> Result<(), AppError> {
        let json = serde_json::to_string(entries)?;
        self.set_setting(SETTING_CATALOGUE_CACHE, &json)
    }

    pub(crate) fn os_latest_release(&mut self) -> Result<Option<ReleaseInfo>, AppError> {
        let Some(raw) = self.get_setting(SETTING_OS_LATEST_RELEASE)? else {
            return Ok(None);
        };
        Ok(serde_json::from_str(&raw).ok())
    }

    pub(crate) fn set_os_latest_release(&mut self, release: &ReleaseInfo) -> Result<(), AppError> {
        let json = serde_json::to_string(release)?;
        self.set_setting(SETTING_OS_LATEST_RELEASE, &json)
    }

    pub(crate) fn os_current_version(&mut self) -> Result<Option<String>, AppError> {
        Ok(self
            .get_setting(SETTING_OS_CURRENT_VERSION)?
            .filter(|v| !v.trim().is_empty()))
    }

    pub(crate) fn set_os_current_version(&mut self, version: Option<&str>) -> Result<(), AppError> {
        match version.map(str::trim).filter(|v| !v.is_empty()) {
            Some(v) => self.set_setting(SETTING_OS_CURRENT_VERSION, v),
            None => self.delete_setting(SETTING_OS_CURRENT_VERSION),
        }
    }

    pub(crate) fn cached_launcher_status(&mut self) -> Result<Option<LauncherStatus>, AppError> {
        let Some(raw) = self.get_setting(SETTING_LAUNCHER_STATUS)? else {
            return Ok(None);
        };
        Ok(serde_json::from_str(&raw).ok())
    }

    pub(crate) fn set_cached_launcher_status(
        &mut self,
        status: &LauncherStatus,
    ) -> Result<(), AppError> {
        let json = serde_json::to_string(status)?;
        self.set_setting(SETTING_LAUNCHER_STATUS, &json)
    }

    fn get_setting(&mut self, key_name: &str) -> Result<Option<String>, AppError> {
        let row = os_settings::table
            .find(key_name)
            .select(SettingRow::as_select())
            .first::<SettingRow>(&mut self.conn)
            .optional()?;
        Ok(row.map(|r| r.value))
    }

    fn set_setting(&mut self, key_name: &str, val: &str) -> Result<(), AppError> {
        let row = SettingRow {
            key: key_name.to_owned(),
            value: val.to_owned(),
        };
        diesel::replace_into(os_settings::table)
            .values(&row)
            .execute(&mut self.conn)?;
        Ok(())
    }

    fn delete_setting(&mut self, key_name: &str) -> Result<(), AppError> {
        diesel::delete(os_settings::table.find(key_name)).execute(&mut self.conn)?;
        Ok(())
    }
}

fn tracked_to_row(app: &TrackedRepoApp) -> Result<RepoAppRow, AppError> {
    let latest_release_json = app
        .latest_release
        .as_ref()
        .map(serde_json::to_string)
        .transpose()?;
    let pending_install_json = app
        .pending_install
        .as_ref()
        .map(serde_json::to_string)
        .transpose()?;
    let installed_asset_id = app
        .installed_asset_id
        .and_then(|id| i64::try_from(id).ok());

    Ok(RepoAppRow {
        canonical_id: app.canonical_id.clone(),
        repo: app.repo.clone(),
        display_name: app.display_name.clone(),
        package_name: app.package_name.clone(),
        icon_data_url: app.icon_data_url.clone(),
        is_installed: i32::from(app.is_installed),
        installed_release_tag: app.installed_release_tag.clone(),
        installed_asset_id,
        installed_asset_updated_at: app.installed_asset_updated_at.clone(),
        installed_version_code: app.installed_version_code,
        installed_version_name: app.installed_version_name.clone(),
        latest_release_json,
        last_checked_at: app.last_checked_at.clone(),
        last_check_error: app.last_check_error.clone(),
        pending_install_json,
        added_at: app.added_at.clone(),
    })
}

fn row_to_tracked(row: RepoAppRow) -> Result<TrackedRepoApp, AppError> {
    let latest_release: Option<ReleaseInfo> = row
        .latest_release_json
        .as_deref()
        .map(serde_json::from_str)
        .transpose()?;
    let pending_install: Option<PendingInstall> = row
        .pending_install_json
        .as_deref()
        .map(serde_json::from_str)
        .transpose()?;
    let installed_asset_id = row
        .installed_asset_id
        .and_then(|id| u64::try_from(id).ok());

    Ok(TrackedRepoApp {
        repo: row.repo,
        canonical_id: row.canonical_id,
        display_name: row.display_name,
        package_name: row.package_name,
        icon_data_url: row.icon_data_url,
        is_installed: row.is_installed != 0,
        installed_release_tag: row.installed_release_tag,
        installed_asset_id,
        installed_asset_updated_at: row.installed_asset_updated_at,
        installed_version_code: row.installed_version_code,
        installed_version_name: row.installed_version_name,
        latest_release,
        last_checked_at: row.last_checked_at,
        last_check_error: row.last_check_error,
        pending_install,
        added_at: row.added_at,
    })
}

#[cfg(test)]
mod tests {
    use tauri_plugin_phlo_launcher::InstalledApp;

    use super::Database;
    use crate::store::{RegistryState, TrackedRepoApp, save_state};

    fn sample_app() -> TrackedRepoApp {
        TrackedRepoApp {
            repo: String::from("phlo-cloud/learn-french"),
            canonical_id: String::from("phlo-cloud/learn-french"),
            display_name: String::from("Français"),
            package_name: Some(String::from("cloud.phlo.learnfrench")),
            icon_data_url: Some(String::from("data:image/png;base64,AAAA")),
            is_installed: true,
            installed_release_tag: Some(String::from("latest")),
            installed_asset_id: Some(42),
            installed_asset_updated_at: Some(String::from("2026-12-04T10:00:00Z")),
            installed_version_code: Some(10),
            installed_version_name: Some(String::from("0.1.0")),
            latest_release: None,
            last_checked_at: Some(String::from("2026-12-04T10:00:00Z")),
            last_check_error: None,
            pending_install: None,
            added_at: String::from("2026-12-04T09:00:00Z"),
        }
    }

    #[test]
    fn roundtrips_repo_apps_and_device_cache_in_sqlite() {
        let dir = tempfile::tempdir();
        assert!(dir.is_ok());
        if let Ok(temp) = dir {
            let db_path = temp.path().join("phlo.sqlite");
            let opened = Database::open(&db_path, None);
            assert!(opened.is_ok());
            if let Ok(mut db) = opened {
                let app = sample_app();
                assert!(db.upsert_repo_app(&app).is_ok());
                let loaded = db.list_repo_apps();
                assert!(loaded.is_ok());
                if let Ok(apps) = loaded {
                    assert_eq!(apps.len(), 1);
                    assert_eq!(apps.first().map(|a| a.display_name.as_str()), Some("Français"));
                    assert_eq!(
                        apps.first().and_then(|a| a.icon_data_url.as_deref()),
                        Some("data:image/png;base64,AAAA")
                    );
                }

                let device = InstalledApp {
                    package_name: String::from("cloud.phlo.learnfrench"),
                    label: String::from("Français"),
                    version_name: Some(String::from("0.1.0")),
                    version_code: 10,
                    last_update_time_ms: 1_000,
                    icon_data_url: Some(String::from("data:image/png;base64,BBBB")),
                };
                assert!(db.replace_cached_device_apps(&[device]).is_ok());
                let cached = db.list_cached_device_apps();
                assert!(cached.is_ok());
                if let Ok(list) = cached {
                    assert_eq!(list.len(), 1);
                }
            }
        }
    }

    #[test]
    fn migrates_legacy_json_once_into_sqlite() {
        let dir = tempfile::tempdir();
        assert!(dir.is_ok());
        if let Ok(temp) = dir {
            let json_path = temp.path().join("phlo-state.json");
            let db_path = temp.path().join("phlo.sqlite");
            let legacy = RegistryState {
                repo_apps: vec![sample_app()],
                github_token: Some(String::from("ghp_test")),
                ..RegistryState::default()
            };
            assert!(save_state(&json_path, &legacy).is_ok());

            let opened = Database::open(&db_path, Some(&json_path));
            assert!(opened.is_ok());
            if let Ok(mut db) = opened {
                let apps = db.list_repo_apps();
                assert!(apps.is_ok());
                if let Ok(list) = apps {
                    assert_eq!(list.len(), 1);
                }
                let tok = db.github_token();
                assert!(tok.is_ok());
                if let Ok(t) = tok {
                    assert_eq!(t.as_deref(), Some("ghp_test"));
                }

                assert!(db.set_openrouter_api_key(Some("sk-or-v1-test")).is_ok());
                let key = db.openrouter_api_key();
                assert!(key.is_ok());
                if let Ok(k) = key {
                    assert_eq!(k.as_deref(), Some("sk-or-v1-test"));
                }

                let sample_cat = vec![crate::catalogue::CatalogueEntry {
                    title: String::from("Français"),
                    description: String::from("Learn French"),
                    github: String::from("phlo-cloud/learn-french"),
                }];
                assert!(db.set_cached_catalogue(&sample_cat).is_ok());
                let loaded_cat = db.cached_catalogue();
                assert!(loaded_cat.is_ok());
                if let Ok(cat) = loaded_cat {
                    assert_eq!(cat, sample_cat);
                }
            }
        }
    }
}
