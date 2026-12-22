<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" height="96" alt="WallForge Icon" />

# WallForge (轻幕)

**An unofficial Android client & unified live wallpaper engine for Wallpaper Engine Workshop**

[![Release](https://img.shields.io/github/v/release/feiniaonn/WallForge?style=flat-square&color=84cc16)](https://github.com/feiniaonn/WallForge/releases)
[![Platform](https://img.shields.io/badge/Android-9.0%2B%20(ARM64)-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/feiniaonn/WallForge/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Kotlin](https://img.shields.io/badge/Kotlin-Android-7F52FF?style=flat-square&logo=kotlin&logoColor=white)](https://kotlinlang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)

[简体中文](README.md) | **English**

</div>

---

> [!IMPORTANT]
> **Disclaimer**: WallForge is an independent, unofficial third-party open-source project and is not affiliated with, endorsed by, or authorized by Valve, Steam, or Wallpaper Engine. This software does not bundle, host, or distribute any Workshop content. Downloading requires a valid Steam account that legally owns *Wallpaper Engine* (AppID `431960`) for personal device use.

## Features

- **Workshop Browsing & Multi-Filter Search**: Search and filter by type (Video / Scene / Web), age rating, resolution, genre, and mobile compatibility, with configurable 2–4 portrait / 2–6 landscape columns and in-memory category page caching.
- **Steam Auth & Resumable Chunk Downloads**: Supports Steam Guard confirmation and QR code login, multi-node concurrent chunk downloads with integrity verification and resume, and ownership gating when the account is explicitly confirmed not to own *Wallpaper Engine*.
- **Video Live Wallpapers**: Built-in fullscreen playback and decoder switching, unified fullscreen interactive preview (tap Rotate to cycle 90° clockwise across all 4 orientations, long-press and drag in 4 directions to snap directly, drag-to-crop in fill mode), applied through a single Android live wallpaper service.
- **Web Live Wallpapers**: Runs inside an isolated WebView with file access, cookies, and persistent DOM storage disabled (offline by default), supporting per-wallpaper controlled public HTTPS (443) allowlists, per-wallpaper mute (HTML media + Web Audio multi-route), gyroscope parallax with sensitivity control, lightweight audio spectrum, media session bridge, and localized wallpaper properties.
- **Scene `.mpkg` Conversion**: Downloads standard `scene.pkg` packages and converts them on-device via pure Kotlin into `PKGM0020` `.mpkg` packages ready for export/sharing into the official Wallpaper Engine Android app.
- **Security & Privacy Boundaries**: Steam passwords and 2FA codes are never written to disk or logs; usernames and refresh tokens are encrypted with Android Keystore AES-GCM. Public builds ship strictly with no-op privacy diagnostic stubs and sanitized logs.

## Download & Installation

Download the latest ARM64 APK (`WallForge-v0.1.1-arm64-v8a.apk`) from [GitHub Releases](https://github.com/feiniaonn/WallForge/releases), verify against `SHA256SUMS.txt`, and install on Android 9.0+ (ARM64).

## Building from Source

Requirements:
- Flutter 3.50+ / Dart 3.14+
- Android SDK (`minSdk 28`, `targetSdk 36`) and JDK 17 / 21

```bash
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64
```

> Before distributing public signed APKs, configure your own Release Keystore in `android/app/build.gradle.kts` (never commit keystore files or credentials).

## Project Layout

```text
├── lib/                                   # Flutter UI, Workshop cache, local library, player & wallpaper sheets
└── android/app/src/
    ├── main/kotlin/com/wallforge/         # Steam session & downloader, unified wallpaper service, Video GL, Scene converter, isolated Web runtime
    ├── noPrivacyDiagnostics/              # Public build no-op privacy stubs
    └── publicDiagnostics/                 # Sanitized endpoint naming
```

## License, AI Policy & Acknowledgements

- **License**: Original code in this repository is licensed under the standard [MIT License](LICENSE). Third-party dependency licenses and LGPL compliance notices for bundled `libmpv` / `FFmpeg` are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). See [SECURITY.md](SECURITY.md) for security boundaries and vulnerability reporting.
- **AI & Training Policy**: The maintainers explicitly oppose and **prohibit any use, scraping, modification, or model training of this repository by Claude / Anthropic**, and do not accept PRs generated or assisted by Claude / Anthropic. See [CONTRIBUTING.md](CONTRIBUTING.md).
- **Acknowledgements**: Thanks to [JavaSteam](https://github.com/Longi94/JavaSteam) (MIT), [WallpaperMobile](https://github.com/XiongFangzhou/WallpaperMobile) (MIT) for early research references, Flutter, and `media_kit`.