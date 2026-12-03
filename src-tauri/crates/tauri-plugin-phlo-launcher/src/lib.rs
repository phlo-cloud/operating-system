#![forbid(unsafe_code)]

use tauri::{
    Manager, Runtime,
    plugin::{Builder, TauriPlugin},
};

#[cfg(desktop)]
mod desktop;
pub mod error;
#[cfg(mobile)]
mod mobile;
pub mod models;

#[cfg(desktop)]
use desktop::PhloLauncher;
#[cfg(mobile)]
use mobile::PhloLauncher;

pub use error::Error;
pub use models::{
    ApkInspection, InstallApkResponse, InstalledApp, InstalledAppsResponse, LauncherStatus,
    PackageStatus,
};

pub trait PhloLauncherExt<R: Runtime> {
    fn phlo_launcher(&self) -> &PhloLauncher<R>;
}

impl<R: Runtime, T: Manager<R>> PhloLauncherExt<R> for T {
    fn phlo_launcher(&self) -> &PhloLauncher<R> {
        self.state::<PhloLauncher<R>>().inner()
    }
}

#[must_use]
pub fn init<R: Runtime>() -> TauriPlugin<R> {
    Builder::new("phlo-launcher")
        .setup(|app, api| {
            #[cfg(mobile)]
            let launcher = mobile::init(app, &api)?;
            #[cfg(desktop)]
            let launcher = desktop::init(app, &api);
            app.manage(launcher);
            Ok(())
        })
        .build()
}
