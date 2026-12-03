use tauri::{
    AppHandle, Runtime,
    plugin::{PluginApi, PluginHandle},
};

use crate::error::Error;
use crate::models::{
    ApkInspection, ApkPathRequest, EmptyRequest, EmptyResponse, InstallApkResponse,
    InstalledAppsResponse, LauncherStatus, PackageNameRequest, PackageStatus,
};

#[derive(Debug)]
pub struct PhloLauncher<R: Runtime> {
    handle: PluginHandle<R>,
}

pub(crate) fn init<R: Runtime>(
    _app: &AppHandle<R>,
    api: &PluginApi<R, ()>,
) -> Result<PhloLauncher<R>, Error> {
    let handle = api.register_android_plugin("cloud.phlo.launcher", "LauncherPlugin")?;
    Ok(PhloLauncher { handle })
}

impl<R: Runtime> PhloLauncher<R> {
    pub fn list_installed_apps(&self) -> Result<InstalledAppsResponse, Error> {
        self.handle
            .run_mobile_plugin("listInstalledApps", EmptyRequest {})
            .map_err(Into::into)
    }

    pub fn launch_app(&self, package_name: &str) -> Result<(), Error> {
        let _res: EmptyResponse = self.handle.run_mobile_plugin(
            "launchApp",
            PackageNameRequest {
                package_name: package_name.to_owned(),
            },
        )?;
        Ok(())
    }

    pub fn inspect_apk(&self, apk_path: &str) -> Result<ApkInspection, Error> {
        self.handle
            .run_mobile_plugin(
                "inspectApk",
                ApkPathRequest {
                    apk_path: apk_path.to_owned(),
                },
            )
            .map_err(Into::into)
    }

    pub fn install_apk(&self, apk_path: &str) -> Result<InstallApkResponse, Error> {
        self.handle
            .run_mobile_plugin(
                "installApk",
                ApkPathRequest {
                    apk_path: apk_path.to_owned(),
                },
            )
            .map_err(Into::into)
    }

    pub fn get_package_info(&self, package_name: &str) -> Result<PackageStatus, Error> {
        self.handle
            .run_mobile_plugin(
                "getPackageInfo",
                PackageNameRequest {
                    package_name: package_name.to_owned(),
                },
            )
            .map_err(Into::into)
    }

    pub fn get_launcher_status(&self) -> Result<LauncherStatus, Error> {
        self.handle
            .run_mobile_plugin("getLauncherStatus", EmptyRequest {})
            .map_err(Into::into)
    }

    pub fn open_home_settings(&self) -> Result<(), Error> {
        let _res: EmptyResponse = self
            .handle
            .run_mobile_plugin("openHomeSettings", EmptyRequest {})?;
        Ok(())
    }

    pub fn open_install_permission_settings(&self) -> Result<(), Error> {
        let _res: EmptyResponse = self
            .handle
            .run_mobile_plugin("openInstallPermissionSettings", EmptyRequest {})?;
        Ok(())
    }

    pub fn open_app_info(&self, package_name: &str) -> Result<(), Error> {
        let _res: EmptyResponse = self.handle.run_mobile_plugin(
            "openAppInfo",
            PackageNameRequest {
                package_name: package_name.to_owned(),
            },
        )?;
        Ok(())
    }

    pub fn uninstall_app(&self, package_name: &str) -> Result<(), Error> {
        let _res: EmptyResponse = self.handle.run_mobile_plugin(
            "uninstallApp",
            PackageNameRequest {
                package_name: package_name.to_owned(),
            },
        )?;
        Ok(())
    }
}
