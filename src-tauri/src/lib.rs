#![forbid(unsafe_code)]

mod agent;
mod catalogue;
mod db;
mod error;
mod github;
mod manager;
mod repo;
mod schema;
mod store;

use tauri::{AppHandle, Manager, State};
use tauri_plugin_phlo_launcher::PhloLauncherExt;

use crate::agent::{AgentReply, ChatMessage};
use crate::error::AppError;
use crate::manager::{AppManager, InstallActionResult, OsSnapshot};

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn get_cached_snapshot(manager: State<'_, AppManager>) -> Result<OsSnapshot, AppError> {
    manager.build_cached_snapshot()
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn get_snapshot(
    app: AppHandle,
    manager: State<'_, AppManager>,
) -> Result<OsSnapshot, AppError> {
    manager.reconcile_tracked_apps(&app)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn refresh_device_apps(
    app: AppHandle,
    manager: State<'_, AppManager>,
) -> Result<OsSnapshot, AppError> {
    manager.refresh_device_apps(&app)
}

#[tauri::command]
async fn add_repo_app(
    app: AppHandle,
    manager: State<'_, AppManager>,
    repo: String,
) -> Result<InstallActionResult, AppError> {
    manager.add_and_install_repo(&app, &repo).await
}

#[tauri::command]
async fn install_or_update_repo_app(
    app: AppHandle,
    manager: State<'_, AppManager>,
    repo: String,
) -> Result<InstallActionResult, AppError> {
    manager.install_or_update_repo(&app, &repo).await
}

#[tauri::command]
async fn install_os_update(
    app: AppHandle,
    manager: State<'_, AppManager>,
) -> Result<InstallActionResult, AppError> {
    manager.install_os_update(&app).await
}

#[tauri::command]
async fn check_all_updates(
    app: AppHandle,
    manager: State<'_, AppManager>,
) -> Result<OsSnapshot, AppError> {
    manager.check_all_updates(&app).await
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn remove_repo_app(
    manager: State<'_, AppManager>,
    repo: String,
) -> Result<OsSnapshot, AppError> {
    manager.remove_repo(&repo)
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn set_github_token(
    manager: State<'_, AppManager>,
    token: Option<String>,
) -> Result<OsSnapshot, AppError> {
    manager.set_github_token(token.as_deref())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn set_openrouter_api_key(
    manager: State<'_, AppManager>,
    api_key: Option<String>,
) -> Result<OsSnapshot, AppError> {
    manager.set_openrouter_api_key(api_key.as_deref())
}

#[tauri::command]
async fn fetch_catalogue(manager: State<'_, AppManager>) -> Result<OsSnapshot, AppError> {
    manager.fetch_catalogue().await
}

#[tauri::command]
async fn agent_chat(
    manager: State<'_, AppManager>,
    messages: Vec<ChatMessage>,
) -> Result<AgentReply, AppError> {
    manager.agent_chat(&messages).await
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn launch_app(app: AppHandle, package_name: String) -> Result<(), AppError> {
    app.phlo_launcher().launch_app(&package_name)?;
    Ok(())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn open_home_settings(app: AppHandle) -> Result<(), AppError> {
    app.phlo_launcher().open_home_settings()?;
    Ok(())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn open_install_permission_settings(app: AppHandle) -> Result<(), AppError> {
    app.phlo_launcher().open_install_permission_settings()?;
    Ok(())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn open_app_info(app: AppHandle, package_name: String) -> Result<(), AppError> {
    app.phlo_launcher().open_app_info(&package_name)?;
    Ok(())
}

#[tauri::command]
#[allow(clippy::needless_pass_by_value)]
fn uninstall_app(app: AppHandle, package_name: String) -> Result<(), AppError> {
    app.phlo_launcher().uninstall_app(&package_name)?;
    Ok(())
}

/// Entry point for both desktop and Android builds.
///
/// # Panics
/// Panics only if Tauri fails to initialize the native application runtime.
#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let result = tauri::Builder::default()
        .plugin(tauri_plugin_phlo_launcher::init())
        .setup(|app| {
            let data_dir = app.path().app_data_dir()?;
            let cache_dir = app.path().app_cache_dir()?;
            let manager = AppManager::new(&data_dir, &cache_dir)?;
            app.manage(manager);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_cached_snapshot,
            get_snapshot,
            refresh_device_apps,
            add_repo_app,
            install_or_update_repo_app,
            install_os_update,
            check_all_updates,
            remove_repo_app,
            set_github_token,
            set_openrouter_api_key,
            fetch_catalogue,
            agent_chat,
            launch_app,
            open_home_settings,
            open_install_permission_settings,
            open_app_info,
            uninstall_app,
        ])
        .run(tauri::generate_context!());

    if let Err(err) = result {
        std::process::exit(i32::from(err.to_string().is_empty()) + 1);
    }
}
