<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" height="96" alt="WallForge Icon" />

# WallForge (轻幕)

**Unofficial Android Wallpaper Engine Workshop Client & Unified Live Wallpaper Engine**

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

## Project Principles

1. Serve legitimate Wallpaper Engine owners and respect Steam access restrictions.
2. Keep the project free, open source and noncommercial.
3. Do not run a wallpaper repository.
4. Do not provide features for redistributing wallpapers.
5. Respect restrictions expressly set by creators.
6. Provide a copyright contact and respond promptly to reasonable complaints.

## Supported Wallpaper Types

| Type | Support Status | Notes & Limitations |
| --- | --- | --- |
| **Video** | Native playback & live wallpaper in WallForge | Built-in fullscreen player and unified live wallpaper service with rotation, cropping, and separate home/lock screens (on supported Android 14+ devices). |
| **Web** | Native isolated WebView rendering in WallForge | Offline by default with file access, cookies, and persistent storage disabled; supports opt-in HTTPS 443 access, tap interaction, gyro parallax, simulated audio spectrum, and media-session bridge. |
| **Scene** | **Download & `.mpkg` conversion only (not rendered in WallForge)** | Converts standard `scene.pkg` items to `.mpkg` for import into the **official Android Wallpaper Engine app**. Due to mobile engine and desktop shader/effect differences, complex desktop scenes have limited compatibility and full visual parity is not guaranteed. |
| **Application** | Not supported | Windows executables (`.exe`) are excluded and never run. |

## Features

- **Workshop Browsing & Filtering**: Choose infinite scrolling or pages. Search and filter by type, age rating, resolution, genre, and mobile compatibility. Choose 2–4 columns in portrait or 2–6 in landscape.
- **Steam Login & Downloads**: Sign in with a password or QR code. Switch from mobile confirmation to a code when Steam offers both. Start batch downloads and pause or resume individual items or the whole queue. Downloads include ownership checks and file verification.
- **Subscriptions**: Browse your Steam subscriptions and confirm subscribe or unsubscribe actions in the item details. Unsubscribing does not delete local files.
- **Home and lock screens**: On Android 14 and newer devices that support separate live wallpapers, you can set a different video or web wallpaper for each screen.
- **Local Library**: Swipe between categories. Active video and web wallpapers appear first in their categories with a green check mark.
- **Video Live Wallpapers**: Built-in fullscreen player with decoder switching and brightness/volume/seek swipe gestures, plus an immersive frameless preview (tap rotate for 90° clockwise cycling, drag rotate for joystick 4-way orientation, drag-to-crop framing) applied through a single unified live wallpaper service.
- **Web Live Wallpapers**: Runs inside an isolated WebView with file access, cookies, and persistent DOM storage disabled; defaults to `30 fps` / `75%` scale with system power-save mode linkage, offline by default with per-item opt-in HTTPS 443 network policy (trusted domains or unrestricted HTTPS), per-item mute (HTML media + Web Audio routing), gyroscope parallax with adjustable sensitivity, simulated audio spectrum data (no microphone permission; not real-time system audio capture), media-session bridge (requires user-granted Android Notification Access), and localized user properties.
- **Tap Interaction**: Opt in per web wallpaper. When enabled, tapping in preview interacts directly while dragging and pinching still adjust framing. Home screen taps require launcher and wallpaper support. Lock screen taps are ignored.
- **Scene Wallpapers**: Convert standard `scene.pkg` items to `.mpkg` on your phone and send them directly to the official Wallpaper Engine Android app for import. You can also export a personal copy.
- **Privacy & Security**: Steam passwords and auth codes are never stored; account name and refresh token are encrypted with Android Keystore AES-GCM with system backup disabled. Public builds ship with no-op privacy stubs and export sanitized logs only.

## Download & Install

1. Download the ARM64 APK (`WallForge-v0.1.4-arm64-v8a.apk`) from [GitHub Releases](https://github.com/feiniaonn/WallForge/releases) and verify it against `SHA256SUMS.txt`.
2. Requires **Android 9.0 (API 28)+** on **ARM64 (`arm64-v8a`)**.
3. Sign in with a Steam account that owns *Wallpaper Engine*. Apply video or web wallpapers using the **轻幕壁纸** system entry. For scenes, tap **导入到 Wallpaper Engine**. If your version of the official app does not support direct import, export the `.mpkg` and import it manually.

## Terms of Use & Feedback

WallForge started as a personal project. It does not support application wallpapers or run Windows executables (.exe). Videos are decoded for playback, and scenes are converted on-device for the official app. Malformed files can pose risks in either case.

Web wallpapers can run JavaScript and carry additional risks. WallForge uses a restricted WebView with direct file access, cookies and persistent web storage disabled. Network access is off by default. Enabling it allows the wallpaper to communicate with external servers. Enable it only for works you trust. These measures cannot guarantee the safety of third-party content.

Workshop works belong to their respective rights holders. Downloads, resumes and all subscription operations require Steam to confirm that the current account owns Wallpaper Engine. Public browsing and use of local works remain available without verification. Downloads do not change your Steam subscriptions.

Steam ownership does not grant a creator's permission for mobile use. WallForge offers a mobile compatibility filter but does not verify mobile permission for each work. Prefer subscribed works marked as mobile compatible. Respect the creator's restrictions before downloading, converting or using a work. Use works for personal purposes only; do not repost, redistribute or use them commercially without permission.

WallForge authenticates directly with Steam, without a developer-operated intermediary. Passwords and verification codes are not saved. Persistent login credentials are encrypted on the device. Update checks contact GitHub; item details and covers are retrieved from Steam.

For copyright, privacy or private feedback, email [2532477028@qq.com](mailto:2532477028@qq.com). Include the work link and a description of any rights concern so the developer can investigate and respond. For public feedback use [GitHub Issues](https://github.com/feiniaonn/WallForge/issues). In-app feedback: Settings → 关于 → 意见反馈. On first use, when upgrading from a version without the notice, or after a notice revision, check the box to agree to the notice and acknowledge the risks, then tap 进入轻幕. Revisit it under Settings → 关于 → 使用声明.

## FAQ & Known Limitations

- **Why are downloads or subscriptions unavailable?** Steam must verify online that your current account owns Wallpaper Engine. Tap your avatar to refresh your profile if ownership is unknown. Public browsing and local works remain available.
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
├── LICENSES/                              # Android dependency and native multimedia licenses and notices
├── lib/                                   # Flutter UI, Workshop cache, local library, video player & wallpaper sheets
└── android/app/src/
    ├── main/kotlin/com/wallforge/         # Steam auth & downloads, unified wallpaper service, Video GL, Scene converter & Web runtime
    ├── noPrivacyDiagnostics/              # Public build no-op privacy stubs
    └── publicDiagnostics/                 # Sanitized endpoint labels
```

## License, Maintainer Policy & Credits

- **License**: Original source code in this repository is licensed under the standard [MIT License](LICENSE) (which does not cover third-party bundled libraries). See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for all dependencies and bundled non-GPL `libmpv` / `FFmpeg` build notices ([LGPL-2.1](LICENSES/LGPL-2.1.txt) / [LGPL-3.0](LICENSES/LGPL-3.0.txt), also viewable in-app under Settings → 关于 → 开源许可), and [SECURITY.md](SECURITY.md) for security boundaries and private vulnerability reporting.
- **AI & Contribution Policy**: The maintainer explicitly opposes using this repository for **Claude / Anthropic** scraping, training, or product integration, and does not accept contributions generated or assisted by Claude / Anthropic. This is a maintainer community & contribution policy and does not modify the MIT License text; see [CONTRIBUTING.md](CONTRIBUTING.md).
- **Credits**: Thanks to [JavaSteam](https://github.com/Longi94/JavaSteam) (MIT), [WallpaperMobile](https://github.com/XiongFangzhou/WallpaperMobile) (MIT, early research reference), Flutter, and `media_kit`.