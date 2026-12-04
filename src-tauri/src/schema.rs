#![allow(
    unreachable_pub,
    unused_qualifications,
    missing_debug_implementations,
    clippy::all,
    clippy::pedantic,
    clippy::nursery
)]

diesel::table! {
    repo_apps (canonical_id) {
        canonical_id -> Text,
        repo -> Text,
        display_name -> Text,
        package_name -> Nullable<Text>,
        icon_data_url -> Nullable<Text>,
        is_installed -> Integer,
        installed_release_tag -> Nullable<Text>,
        installed_asset_id -> Nullable<BigInt>,
        installed_asset_updated_at -> Nullable<Text>,
        installed_version_code -> Nullable<BigInt>,
        installed_version_name -> Nullable<Text>,
        latest_release_json -> Nullable<Text>,
        last_checked_at -> Nullable<Text>,
        last_check_error -> Nullable<Text>,
        pending_install_json -> Nullable<Text>,
        added_at -> Text,
    }
}

diesel::table! {
    device_apps_cache (package_name) {
        package_name -> Text,
        label -> Text,
        version_name -> Nullable<Text>,
        version_code -> BigInt,
        last_update_time_ms -> BigInt,
        icon_data_url -> Nullable<Text>,
    }
}

diesel::table! {
    os_settings (key) {
        key -> Text,
        value -> Text,
    }
}

diesel::allow_tables_to_appear_in_same_query!(
    repo_apps,
    device_apps_cache,
    os_settings,
);
