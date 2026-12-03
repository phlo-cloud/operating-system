use tauri::{AppHandle, Runtime, plugin::PluginApi};

use crate::error::Error;
use crate::models::{
    ApkInspection, InstallApkResponse, InstalledApp, InstalledAppsResponse, LauncherStatus,
    PackageStatus,
};

#[derive(Debug)]
pub struct PhloLauncher<R: Runtime> {
    _app: AppHandle<R>,
}

pub(crate) fn init<R: Runtime>(
    app: &AppHandle<R>,
    _api: &PluginApi<R, ()>,
) -> PhloLauncher<R> {
    PhloLauncher { _app: app.clone() }
}

#[allow(clippy::unused_self, clippy::unnecessary_wraps)]
impl<R: Runtime> PhloLauncher<R> {
    pub fn list_installed_apps(&self) -> Result<InstalledAppsResponse, Error> {
        Ok(InstalledAppsResponse {
            apps: vec![
                InstalledApp {
                    package_name: String::from("com.android.settings"),
                    label: String::from("Settings"),
                    version_name: Some(String::from("14")),
                    version_code: 34,
                    last_update_time_ms: 0,
                    icon_data_url: None,
                },
                InstalledApp {
                    package_name: String::from("com.android.dialer"),
                    label: String::from("Phone"),
                    version_name: Some(String::from("14")),
                    version_code: 34,
                    last_update_time_ms: 0,
                    icon_data_url: None,
                },
                InstalledApp {
                    package_name: String::from("com.android.camera2"),
                    label: String::from("Camera"),
                    version_name: Some(String::from("14")),
                    version_code: 34,
                    last_update_time_ms: 0,
                    icon_data_url: None,
                },
            ],
        })
    }

    pub fn launch_app(&self, package_name: &str) -> Result<(), Error> {
        Err(Error::UnsupportedPlatform(format!(
            "Launching Android app '{package_name}' requires running on Android"
        )))
    }

    pub fn inspect_apk(&self, apk_path: &str) -> Result<ApkInspection, Error> {
        let stem = std::path::Path::new(apk_path)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("app");
        let sanitized: String = stem
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() { c.to_ascii_lowercase() } else { '_' })
            .collect();
        Ok(ApkInspection {
            package_name: format!("dev.preview.{sanitized}"),
            label: stem.to_owned(),
            version_name: Some(String::from("0.0.0-desktop")),
            version_code: 1,
        })
    }

    pub fn install_apk(&self, apk_path: &str) -> Result<InstallApkResponse, Error> {
        Ok(InstallApkResponse {
            status: String::from("desktop_downloaded"),
            message: format!(
                "APK downloaded to {apk_path}. Run Phlo OS on an Android device to invoke Android's package installer."
            ),
        })
    }

    pub fn get_package_info(&self, package_name: &str) -> Result<PackageStatus, Error> {
        Ok(PackageStatus {
            installed: false,
            package_name: package_name.to_owned(),
            label: None,
            version_name: None,
            version_code: None,
            last_update_time_ms: None,
            icon_data_url: None,
        })
    }

    pub fn get_launcher_status(&self) -> Result<LauncherStatus, Error> {
        Ok(LauncherStatus {
            is_android: false,
            is_default_home: false,
            can_request_package_installs: false,
            primary_abi: String::from("arm64-v8a"),
            supported_abis: vec![String::from("arm64-v8a"), String::from("armeabi-v7a")],
        })
    }

    pub fn open_home_settings(&self) -> Result<(), Error> {
        Err(Error::UnsupportedPlatform(String::from(
            "Default home screen settings are only available on Android",
        )))
    }

    pub fn open_install_permission_settings(&self) -> Result<(), Error> {
        Err(Error::UnsupportedPlatform(String::from(
            "Install-unknown-apps settings are only available on Android",
        )))
    }

    pub fn open_app_info(&self, package_name: &str) -> Result<(), Error> {
        Err(Error::UnsupportedPlatform(format!(
            "App info for '{package_name}' is only available on Android"
        )))
    }

    pub fn uninstall_app(&self, package_name: &str) -> Result<(), Error> {
        Err(Error::UnsupportedPlatform(format!(
            "Uninstalling '{package_name}' is only available on Android"
        )))
    }
}
