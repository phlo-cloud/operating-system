# Phlo OS

An Android home screen launcher built with **Tauri v2**, **strict zero-`unsafe` Rust**, and **strict Elm**.

## Features

- **Android Home Screen Launcher**: Registers `CATEGORY_HOME` + `CATEGORY_DEFAULT` so Android lets you set Phlo OS as your default Home screen.
- **GitHub Release App Manager (Primary Priority)**:
  - Install Android apps directly by GitHub repo reference (`org/repo`, e.g. `phlo-cloud/learn-french`, or a full GitHub URL).
  - Automatically resolves the newest GitHub release, selects the best matching `.apk` asset for the device ABI (`arm64-v8a`, `armeabi-v7a`, `universal`, etc.), downloads it with live progress, inspects its Android package metadata, and launches Android's package installer via `FileProvider`.
  - **Clear Update Indicators**: Apps with newer GitHub releases (tag change or replaced APK asset) are surfaced at the top with a summary banner, highlighted card border, pulsing `Update: old → new` badge, release notes viewer, and a prominent `Update Now` button.
  - Supports an optional GitHub Personal Access Token in Settings for private repositories and higher API rate limits.
- **All Device Apps (Secondary Priority)**:
  - Accessible from the bottom dock (`All Device Apps`) as a searchable launcher drawer listing all installed Android applications with their real icons.

## Stack & Strictness

- **Tauri v2** (`@tauri-apps/cli`, `tauri` 2.x) with a dedicated local Android plugin (`src-tauri/crates/tauri-plugin-phlo-launcher`) written in Kotlin + Rust (`PluginHandle::run_mobile_plugin`).
- **Strict Rust** (`src-tauri/Cargo.toml`):
  - `#![forbid(unsafe_code)]` and `unsafe_code = "forbid"` across the entire workspace.
  - `clippy::all`, `clippy::pedantic`, `clippy::nursery`, `unwrap_used`, `expect_used`, `panic`, `todo`, `unimplemented`, `dbg_macro`, and `indexing_slicing` all set to `deny`.
- **Strict Elm** (`elm.json` + `review/src/ReviewConfig.elm`):
  - Compiled with `elm make --optimize`.
  - Audited with `elm-review` (18 strict rules including `NoDebug`, `NoUnused.*`, `NoMissingTypeAnnotation*`, `NoMissingTypeExpose`, `NoExposingEverything`, `NoImportingEverything`, `Simplify`).
  - Unit tested with `elm-test`.

## Automated Builds & Releases (GitHub Actions)

Every push to `main` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml):

1. Verifies required Android signing secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`).
2. Computes a UTC datetime version down to the minute:
   - **Tag**: `vYYYY.MM.DD-HHMM` (e.g. `v2026.12.03-1430`)
   - **Android `versionName`**: `YYYY.MM.DD-HHMM`
   - **Android `versionCode`**: `floor(unix_seconds / 60)` (strictly increasing every minute)
3. Runs strict Elm checks (`bun run check:elm`) and strict Rust checks (host + `aarch64-linux-android` clippy + unit tests).
4. Builds and signs the release APK (`phlo-os-<version>-arm64-v8a.apk`), verifies its signature with `apksigner`, generates a `.sha256` checksum, and publishes a new GitHub Release.

Pull requests run [`.github/workflows/ci.yml`](.github/workflows/ci.yml) for fast strict Elm and Rust validation.

> **Signing Keys**: The release keystore is stored outside the repository in `../signing-keys/` and uploaded to GitHub Actions repository secrets. Never commit `.jks` or `.keystore` files to git.

## Local Checks (Optional)

```bash
bun install
bun run check:elm
bun run check:rust
```

## Installing on Android

1. Download the latest `phlo-os-*-arm64-v8a.apk` from GitHub Releases and install it on your Android device.
2. Open **Phlo OS** and tap **Set Default** in the Home setup banner (or go to Android **Settings → Apps → Default apps → Home app → Phlo OS**).
3. When installing your first GitHub repo app, Android will prompt you once to allow Phlo OS to install unknown apps.
