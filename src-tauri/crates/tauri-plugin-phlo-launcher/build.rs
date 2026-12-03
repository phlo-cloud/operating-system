const COMMANDS: &[&str] = &[
    "list_installed_apps",
    "launch_app",
    "inspect_apk",
    "install_apk",
    "get_package_info",
    "get_launcher_status",
    "open_home_settings",
    "open_install_permission_settings",
    "open_app_info",
    "uninstall_app",
];

fn main() {
    tauri_plugin::Builder::new(COMMANDS)
        .android_path("android")
        .build();
}
