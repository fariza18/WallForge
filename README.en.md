<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" height="96" alt="WallForge Icon" />

# WallForge (轻幕)

**Android Wallpaper Engine Workshop Client & Unified Live Wallpaper Engine**

[![Release](https://img.shields.io/github/v/release/feiniaonn/WallForge?style=flat-square&color=84cc16)](https://github.com/feiniaonn/WallForge/releases)
[![Platform](https://img.shields.io/badge/Android-9.0%2B%20(ARM64)-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/feiniaonn/WallForge/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.3-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Kotlin](https://img.shields.io/badge/Kotlin-Android-7F52FF?style=flat-square&logo=kotlin&logoColor=white)](https://kotlinlang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)

[简体中文](README.md) | **English**

</div>

---

> [!IMPORTANT]
> **Unofficial Disclaimer**: WallForge is an independent third-party open-source project and is not affiliated with, endorsed by, or authorized by Valve Corporation, Steam, or Wallpaper Engine. No Workshop content is bundled, hosted, or redistributed. Downloads require a legitimate Steam account owning *Wallpaper Engine* (Steam AppID `431960`) for personal use.
>
> **UI Language Note**: The app UI is currently available in **Simplified Chinese only**.

## Features

- **Workshop Browsing & Filtering**: Choose infinite scrolling or pages. Search and filter by type, age rating, resolution, genre, and mobile compatibility. Choose 2–4 columns in portrait or 2–6 in landscape.
- **Steam Login & Downloads**: Sign in with a password or QR code. Pause and resume individual downloads or the whole queue. Downloads include ownership checks and file verification.
- **Local Library**: Swipe between categories. The active video or web wallpaper appears first in its category with a green check mark.
- **Video Live Wallpapers**: Built-in fullscreen player with decoder switching and brightness/volume/seek swipe gestures, plus an immersive frameless preview (tap rotate for 90° clockwise cycling, drag rotate for joystick 4-way orientation, drag-to-crop framing) applied through a single unified live wallpaper service.
- **Web Live Wallpapers**: Runs inside an isolated WebView with file access, cookies, and persistent DOM storage disabled; defaults to `30 fps` / `75%` scale with system power-save mode linkage, offline by default with per-item opt-in HTTPS 443 network policy (trusted domains or unrestricted HTTPS), per-item mute (HTML media + Web Audio routing), gyroscope parallax with adjustable sensitivity, simulated audio spectrum data (no microphone permission; not real-time system audio capture), media-session bridge (requires user-granted Android Notification Access), and localized user properties.
- **Scene Wallpapers**: Convert standard `scene.pkg` items to `.mpkg` on your phone and send them directly to the official Wallpaper Engine Android app for import. You can also export or share the file.
- **Privacy & Security**: Steam passwords and auth codes are never stored; account name and refresh token are encrypted with Android Keystore AES-GCM with system backup disabled. Public builds ship with no-op privacy stubs and export sanitized logs only.

## Download & Install

1. Download the ARM64 APK (`WallForge-v0.1.2-arm64-v8a.apk`) from [GitHub Releases](https://github.com/feiniaonn/WallForge/releases) and verify it against `SHA256SUMS.txt`.
2. Requires **Android 9.0 (API 28)+** on **ARM64 (`arm64-v8a`)**.
3. Sign in with a Steam account that owns *Wallpaper Engine*. Apply video or web wallpapers using the **轻幕壁纸** system entry. For scenes, tap **导入到 Wallpaper Engine**. If your version of the official app does not support direct import, export the `.mpkg` and import it manually.

## FAQ & Known Limitations

- **Why is media integration not updating in Web wallpapers?** Grant Android Notification Access permission to WallForge in system settings.
- **Is the Web audio spectrum real-time?** No. It provides lightweight simulated spectrum arrays without requesting microphone access or capturing system audio.
- **Can WallForge render Scene wallpapers directly?** Not currently; Scene items are converted to `.mpkg` on-device and handed off to the official Wallpaper Engine Android app.

## Build from Source

Verified toolchain for this release:
- **Flutter** `3.50.3` / **Dart** `3.14.3` (`pubspec.yaml` requires `sdk: ^3.14.3`)
- **JDK** `21` (targeting Java 17 bytecode)
- **Android SDK** (`minSdk 28`, `targetSdk 36`, with Build-Tools / NDK)

```bash
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64
```

Build notes:
- Pre-generated `gradlew` wrappers are intentionally omitted; running `flutter build` automatically configures `android/local.properties` and the Gradle wrapper.
- Output APK path: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.
- `android/gradle.properties` defaults to `-Xmx8G`; lower it locally (e.g. `-Xmx4G`) on memory-constrained machines.
- **Release signing**: Create `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`, git-ignored) to sign release APKs with your keystore; otherwise release builds fall back to debug signing for local testing.

## Project Layout

```text
├── LICENSES/                              # Full GNU LGPL-2.1, LGPL-3.0, and GPL-3.0 license texts
├── lib/                                   # Flutter UI, Workshop cache, local library, video player & wallpaper sheets
└── android/app/src/
    ├── main/kotlin/com/wallforge/         # Steam auth & downloads, unified wallpaper service, Video GL, Scene converter & Web runtime
    ├── noPrivacyDiagnostics/              # Public build no-op privacy stubs
    └── publicDiagnostics/                 # Sanitized endpoint labels
```

## License, Maintainer Policy & Credits

- **License**: Original source code in this repository is licensed under the standard [MIT License](LICENSE) (which does not cover third-party bundled libraries). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for all dependencies and LGPL native library sources (`libmpv` / `FFmpeg`, [LGPL-2.1](LICENSES/LGPL-2.1.txt), [LGPL-3.0](LICENSES/LGPL-3.0.txt), and [GPL-3.0](LICENSES/GPL-3.0.txt), also viewable in-app under Settings → 关于 → 开源许可), and [SECURITY.md](SECURITY.md) for security boundaries and private vulnerability reporting.
- **AI & Contribution Policy**: The maintainer explicitly opposes using this repository for **Claude / Anthropic** scraping, training, or product integration, and does not accept contributions generated or assisted by Claude / Anthropic. This is a maintainer community & contribution policy and does not modify the MIT License text; see [CONTRIBUTING.md](CONTRIBUTING.md).
- **Credits**: Thanks to [JavaSteam](https://github.com/Longi94/JavaSteam) (MIT), [WallpaperMobile](https://github.com/XiongFangzhou/WallpaperMobile) (MIT, early research reference), Flutter, and `media_kit`.