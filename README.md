<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" height="96" alt="WallForge Icon" />

# WallForge · 轻幕

**面向 Android 的 Wallpaper Engine 创意工坊客户端与统一动态壁纸引擎**

[![Release](https://img.shields.io/github/v/release/feiniaonn/WallForge?style=flat-square&color=84cc16)](https://github.com/feiniaonn/WallForge/releases)
[![Platform](https://img.shields.io/badge/Android-9.0%2B%20(ARM64)-3DDC84?style=flat-square&logo=android&logoColor=white)](https://github.com/feiniaonn/WallForge/releases)
[![Flutter](https://img.shields.io/badge/Flutter-3.50.3-02569B?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev)
[![Kotlin](https://img.shields.io/badge/Kotlin-Android-7F52FF?style=flat-square&logo=kotlin&logoColor=white)](https://kotlinlang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE)

**简体中文** | [English](README.en.md)

</div>

---

> [!IMPORTANT]
> **免责与非官方声明**：本项目为独立第三方开源工具，与 Valve、Steam 或「Wallpaper Engine：壁纸引擎」官方无任何隶属或授权关系。软件本身不内置、不托管也不分发任何创意工坊作品内容；下载功能仅面向已合法拥有《Wallpaper Engine：壁纸引擎》（Steam AppID `431960`）的 Steam 用户在个人设备上使用。

## 功能特性

- **创意工坊浏览与筛选**：可在「设置 → 浏览布局 → 浏览方式」切换无限滚动与分页浏览。支持搜索、类型、年龄分级、分辨率、题材与移动兼容筛选，竖屏 2–4 列、横屏 2–6 列。
- **Steam 登录与下载**：支持密码确认和扫码登录，可单独或批量暂停、继续下载，支持断点续传与完整性校验。已确认未拥有《Wallpaper Engine：壁纸引擎》的账号无法下载。
- **本地库**：左右滑动切换分类。正在使用的视频或网页壁纸会自动置顶并显示绿色圆勾。
- **Video 动态壁纸**：内置全屏视频播放与解码切换（支持亮度、音量与水平进度滑动手势），提供无顶栏全屏交互预览（轻点「旋转」顺时针 90° 循环四向、直接拖动旋转按钮弹出摇杆四向直选、铺满拖动裁切），通过统一的「轻幕壁纸」系统入口应用到桌面。
- **Web 动态壁纸**：运行在禁用文件访问、Cookie 与持久化 DOM 存储的隔离 WebView 中，默认 `30 fps + 75%` 分辨率并支持系统省电模式联动，默认纯离线，支持按作品单独开启受控公网 HTTPS 443 联网（信任域名 / 全局放行）、按作品静音（HTML 媒体 + Web Audio 多路由）、陀螺仪视差与灵敏度调节、模拟音频频谱数据（无需麦克风权限，非系统实时音频采集）、音乐媒体桥接（需用户主动授予系统通知访问权限）与本地化作品属性。
- **Scene 场景壁纸**：在手机端将含 `scene.pkg` 的标准场景转换为 `.mpkg`，可直接交给官方 Android 版 Wallpaper Engine 导入，也可导出或分享。
- **隐私与安全边界**：Steam 密码与验证码仅当次认证使用不落盘，账号名与 refresh token 通过 Android Keystore AES-GCM 加密保存并关闭系统备份；公开发行版仅包含无隐私诊断空桩，应用内导出日志为纯脱敏状态。

> 当前应用界面仅提供**简体中文**。

## 下载与安装

1. 前往 [GitHub Releases](https://github.com/feiniaonn/WallForge/releases) 下载 ARM64 安装包（`WallForge-v0.1.2-arm64-v8a.apk`），核对同页 `SHA256SUMS.txt`。
2. 要求 **Android 9.0 (API 28) 及以上、ARM64 (`arm64-v8a`)** 设备；首次安装允许系统安装未知来源应用。
3. 打开应用后登录已拥有《Wallpaper Engine：壁纸引擎》的 Steam 账号，下载作品后在本地库中选择对应壁纸：
   - **视频 / 网页壁纸**：进入设置面板点「应用内预览设置」→ 调整构图/方向 → 点「应用壁纸」并在系统壁纸选择器中选定「轻幕壁纸」。
   - **场景（Scene）壁纸**：在「管理场景壁纸」中点「导入到 Wallpaper Engine」。若官方应用版本不支持，点「导出到下载目录」，再到官方应用中选择「添加 → 导入文件」。

## 常见问题与已知限制

- **为什么无法下载或提示未拥有？**：下载功能仅面向已拥有《Wallpaper Engine：壁纸引擎》（Steam AppID `431960`）的账号；请确认 Steam 登录态有效且账号已入库。
- **为什么 Web 壁纸的音乐联动不生效？**：音乐信息桥接依赖 Android「通知使用权」，请在系统设置中为「轻幕」开启通知访问权限。
- **Web 壁纸的音频频谱为什么不随系统音乐跳动？**：当前提供的是轻量模拟频谱数据，不申请麦克风权限也不采集系统实时音频。
- **为什么 Scene 壁纸不能在轻幕里直接设为桌面壁纸？**：轻幕目前仅负责将桌面端 `scene.pkg` 转换为移动端 `.mpkg`，实际 Scene 桌面渲染由官方 Android 版 Wallpaper Engine 完成。

## 从源码构建

本次发布已验证环境：
- **Flutter** `3.50.3` / **Dart** `3.14.3`（`pubspec.yaml` 要求 `sdk: ^3.14.3`）
- **JDK** `21`（兼容 Java 17 目标字节码）
- **Android SDK**：`minSdk 28`、`targetSdk 36`（含对应 Build-Tools / NDK）

```bash
flutter pub get
flutter build apk --release --split-per-abi --target-platform android-arm64
```

构建说明：
- 本仓库不包含预生成的 `gradlew` 脚本；使用上述 `flutter build` 命令时，Flutter CLI 会自动生成 `android/local.properties` 并注入 Gradle Wrapper。
- ARM64 产物输出路径为 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。
- `android/gradle.properties` 默认配置为 `-Xmx8G`；如果本机内存较小，可在本地调低为 `-Xmx4G`。
- **自定义正式签名**：在 `android/key.properties` 中填写 `storeFile`、`storePassword`、`keyAlias`、`keyPassword` 即可自动启用正式 Release 签名（该文件已被 `.gitignore` 忽略）；未配置时自动回退为 Debug 签名以便本地编译。

## 目录结构

```text
├── LICENSES/                              # LGPL-2.1 / LGPL-3.0 / GPL-3.0 原生多媒体库完整许可正文
├── lib/                                   # Flutter 界面、工坊缓存、本地库、播放器与壁纸面板
└── android/app/src/
    ├── main/kotlin/com/wallforge/         # Steam 会话与下载、统一动态壁纸服务、Video GL、Scene 转换、隔离 Web 运行时
    ├── noPrivacyDiagnostics/              # 公开发行版无隐私诊断空桩
    └── publicDiagnostics/                 # 脱敏端点命名
```

## 开源协议、维护者政策与致谢

- **开源协议**：本项目原创源代码采用标准 [MIT License](LICENSE) 发布（不覆盖打包引入的第三方库）。完整第三方依赖及内嵌 `libmpv` / `FFmpeg`（[LGPL-2.1](LICENSES/LGPL-2.1.txt) / [LGPL-3.0](LICENSES/LGPL-3.0.txt) / [GPL-3.0](LICENSES/GPL-3.0.txt)）的源码与许可说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)（应用内「设置 → 关于 → 开源许可」亦可直接查看）；安全边界与私密漏洞上报见 [SECURITY.md](SECURITY.md)。
- **AI 使用与贡献政策**：项目维护者明确反对将本仓库用于 **Claude / Anthropic** 的数据抓取、训练或产品集成，且不接受由 Claude / Anthropic 生成或辅助的贡献；该声明属于维护者的社区政策与贡献准入规则，不修改 MIT 协议正文，详见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- **参考与致谢**：感谢 [JavaSteam](https://github.com/Longi94/JavaSteam)（MIT）提供 Steam 协议基础库与认证示例，感谢 [WallpaperMobile](https://github.com/XiongFangzhou/WallpaperMobile)（MIT）在早期调研阶段提供的思路参考，以及 Flutter、`media_kit` 等开源社区项目。