<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" height="96" alt="WallForge Icon" />

# WallForge · 轻幕

**面向 Android 的 Wallpaper Engine 创意工坊客户端与统一动态壁纸引擎**

[![Release](https://img.shields.io/github/v/release/feiniaonn/WallForge?style=flat-square&color=84cc16)](https://github.com/feiniaonn/WallForge/releases)
[![Platform](https://img.shields.io/badge/Android-9.0%2B%20(ARM64)-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/feiniaonn/WallForge/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Kotlin](https://img.shields.io/badge/Kotlin-Android-7F52FF?style=flat-square&logo=kotlin&logoColor=white)](https://kotlinlang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)

**简体中文** | [English](README.en.md)

</div>

---

> [!IMPORTANT]
> **免责与非官方声明**：本项目为独立第三方开源工具，与 Valve、Steam 或「Wallpaper Engine：壁纸引擎」官方无任何隶属或授权关系。软件本身不内置、不托管也不分发任何创意工坊作品内容；下载功能仅面向已合法拥有《Wallpaper Engine：壁纸引擎》（AppID `431960`）的 Steam 用户在个人设备上使用。

## 功能特性

- **创意工坊浏览与多维筛选**：支持关键词搜索、按类型（视频 / 场景 / 网页）、年龄分级、分辨率、题材与移动兼容筛选，以及竖屏 2–4 列 / 横屏 2–6 列瀑布流布局与分类页内存缓存。
- **Steam 登录与授权断点续传**：支持账号密码确认与双屏扫码登录，多节点分块并发下载、断点续传与校验；账号资料明确确认未拥有《Wallpaper Engine：壁纸引擎》时自动拦截下载。
- **Video 动态壁纸**：内置全屏视频播放与解码切换，提供无顶栏全屏交互预览（轻点「旋转」顺时针 90° 循环四向、长按四向拖动直选、铺满拖动裁切），经统一「轻幕壁纸」系统入口应用。
- **Web 动态壁纸**：运行在禁用文件访问、Cookie 与持久化 DOM 存储的隔离 WebView 中，默认纯离线，支持按作品单独开启受控公网 HTTPS 443 联网（信任域名 / 全局放行）、按作品静音（HTML 媒体 + Web Audio 多路由）、陀螺仪视差与灵敏度调节、轻量音频频谱、音乐媒体桥接与本地化作品属性。
- **Scene 场景转换**：支持下载含 `scene.pkg` 的标准打包场景作品，在手机端通过纯 Kotlin 转换为 `PKGM0020` 动态 `.mpkg` 包并导出/分享至官方 Android 版 Wallpaper Engine 导入。
- **隐私与安全边界**：Steam 密码与验证码仅当次使用不落盘，账号名与 refresh token 通过 Android Keystore AES-GCM 加密保存；公开发行版仅包含无隐私诊断空桩，应用内导出日志为纯脱敏状态。

## 下载与安装

前往 [GitHub Releases](https://github.com/feiniaonn/WallForge/releases) 下载最新版 ARM64 安装包（`WallForge-v0.1.1-arm64-v8a.apk`），核对同页 `SHA256SUMS.txt` 后在 Android 9.0 及以上设备安装即可。

## 从源码构建

环境要求：
- Flutter 3.50+ / Dart 3.14+
- Android SDK（`minSdk 28`，`targetSdk 36`）与 JDK 17 / 21

```bash
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64
```

> 如需对外公开发布已签名 APK，请先在 `android/app/build.gradle.kts` 中配置独立的 Release Keystore（切勿将密钥文件提交至仓库）。

## 目录结构

```text
├── lib/                                   # Flutter 界面、工坊缓存、本地库、播放器与壁纸面板
└── android/app/src/
    ├── main/kotlin/com/wallforge/         # Steam 会话与下载、统一动态壁纸服务、Video GL、Scene 转换、隔离 Web 运行时
    ├── noPrivacyDiagnostics/              # 公开发行版无隐私诊断空桩
    └── publicDiagnostics/                 # 脱敏端点命名
```

## 开源协议、AI 政策与致谢

- **开源协议**：本项目原创代码采用标准 [MIT License](LICENSE) 发布。第三方开源依赖及内嵌 `libmpv` / `FFmpeg`（LGPL）的许可与源码说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)，安全边界与私密漏洞上报见 [SECURITY.md](SECURITY.md)。
- **AI 使用与训练声明**：项目维护者明确反对并**禁止 Claude / Anthropic 对本仓库进行一切形式的使用、抓取、改写与模型训练**，且不接受由 Claude / Anthropic 生成或辅助提交的 PR，详见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- **参考与致谢**：感谢 [JavaSteam](https://github.com/Longi94/JavaSteam)（MIT）提供 Steam 协议基础库与认证示例，感谢 [WallpaperMobile](https://github.com/XiongFangzhou/WallpaperMobile)（MIT）在早期调研阶段提供的思路参考，以及 Flutter、`media_kit` 等开源社区项目。