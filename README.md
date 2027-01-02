<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="96" height="96" alt="WallForge Icon" />

# WallForge · 轻幕

**非官方 Android 端 Wallpaper Engine 创意工坊客户端与统一动态壁纸引擎**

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

## 项目原则

1. 面向正版用户，不绕过 Steam 的访问限制。
2. 本项目保持免费开源，不做商业化运营。
3. 不建立自己的壁纸资源库。
4. 不提供壁纸二次传播功能。
5. 尊重作者明确表达的授权限制。
6. 提供版权反馈渠道，及时处理合理投诉。

## 支持的三类壁纸与现状说明

| 壁纸类型 | 轻幕支持方式 | 说明与限制 |
| --- | --- | --- |
| **视频（Video）** | 轻幕原生播放与壁纸渲染 | 内置全屏播放器与统一「轻幕壁纸」动态服务，支持旋转、裁切及主/锁屏独立设置（Android 14+ 支持分屏机型）。 |
| **网页（Web）** | 轻幕原生隔离渲染 | 在禁用文件访问、Cookie 与持久化存储的隔离 WebView 中运行，默认纯离线，支持按作品受控 HTTPS 联网、点击互动、陀螺仪视差、模拟频谱与音乐联动。 |
| **场景（Scene）** | **仅支持下载与转换，轻幕不直接渲染** | 仅将含 `scene.pkg` 的标准桌面场景转换为 `.mpkg`，交由**官方 Android 版 Wallpaper Engine** 导入运行。受移动端引擎与桌面着色器/特效差异限制，复杂桌面场景目前支持有限，无法保证全部效果正常呈现。 |
| **应用程序（Application）** | 不支持 | 不浏览、不下载、不运行 Windows 可执行文件（`.exe`）。 |

## 功能特性

- **创意工坊浏览与筛选**：可在「设置 → 浏览布局 → 浏览方式」切换无限滚动与分页浏览。支持搜索、类型、年龄分级、分辨率、题材与移动兼容筛选，竖屏 2–4 列、横屏 2–6 列。
- **Steam 登录与下载**：支持密码和扫码登录，Steam 提供备选方式时可从手机确认切换到验证码。支持批量下载、暂停、断点续传与完整性校验。
- **我的订阅**：在首页查看当前账号的订阅列表，进入作品详情可确认订阅或取消订阅。取消订阅不删除本地文件。
- **主屏与锁屏**：在支持独立动态锁屏的 Android 14 及以上设备上，可为主屏和锁屏分别设置视频或网页壁纸。
- **本地库**：左右滑动切换分类。正在使用的视频或网页壁纸会自动置顶并显示绿色圆勾。
- **Video 动态壁纸**：内置全屏视频播放与解码切换（支持亮度、音量与水平进度滑动手势），提供无顶栏全屏交互预览（轻点「旋转」顺时针 90° 循环四向、直接拖动旋转按钮弹出摇杆四向直选、铺满拖动裁切），通过统一的「轻幕壁纸」系统入口应用到桌面。
- **Web 动态壁纸**：运行在禁用文件访问、Cookie 与持久化 DOM 存储的隔离 WebView 中，默认 `30 fps + 75%` 分辨率并支持系统省电模式联动，默认纯离线，支持按作品单独开启受控公网 HTTPS 443 联网（信任域名 / 全局放行）、按作品静音（HTML 媒体 + Web Audio 多路由）、陀螺仪视差与灵敏度调节、模拟音频频谱数据（无需麦克风权限，非系统实时音频采集）、音乐媒体桥接（需用户主动授予系统通知访问权限）与本地化作品属性。
- **点击互动**：网页壁纸按作品开启，默认关闭。开启后预览页单击可直接互动、拖动与双指缩放仍调整构图；桌面轻点需要启动器和作品支持，锁屏不响应。
- **Scene 场景壁纸**：在手机端将含 `scene.pkg` 的标准场景转换为 `.mpkg`，可直接交给官方 Android 版 Wallpaper Engine 导入，也可导出供个人使用。
- **隐私与安全边界**：Steam 密码与验证码仅当次认证使用不落盘，账号名与 refresh token 通过 Android Keystore AES-GCM 加密保存并关闭系统备份；公开发行版仅包含无隐私诊断空桩，应用内导出日志为纯脱敏状态。

> 当前应用界面仅提供**简体中文**。

## 下载与安装

1. 前往 [GitHub Releases](https://github.com/feiniaonn/WallForge/releases) 下载 ARM64 安装包（`WallForge-v0.1.4-arm64-v8a.apk`），核对同页 `SHA256SUMS.txt`。
2. 要求 **Android 9.0 (API 28) 及以上、ARM64 (`arm64-v8a`)** 设备；首次安装允许系统安装未知来源应用。
3. 打开应用后登录已拥有《Wallpaper Engine：壁纸引擎》的 Steam 账号，下载作品后在本地库中选择对应壁纸：
   - **视频 / 网页壁纸**：进入设置面板点「应用内预览设置」→ 调整构图/方向 → 点「应用壁纸」并在系统壁纸选择器中选定「轻幕壁纸」。
   - **场景（Scene）壁纸**：在「管理场景壁纸」中点「导入到 Wallpaper Engine」。若官方应用版本不支持，点「导出到下载目录」（Android 9 点「另存为 .mpkg」并选择新文件），再到官方应用中选择「添加 → 导入文件」。

## 使用声明与反馈

**关于轻幕**　轻幕是一款个人开发的免费开源工具，最初为满足个人使用需求而制作。本项目与 Valve、Steam 及 Wallpaper Engine 官方不存在任何隶属或授权关系。

**壁纸使用风险**　轻幕不支持应用程序类壁纸，不会运行 Windows 可执行文件（.exe）。视频壁纸需要解码播放，场景壁纸在手机上转换后交给官方应用运行。即使是这两类作品，异常文件也可能带来风险。

网页壁纸可运行 JavaScript，风险相对较高。轻幕在受限的 WebView 中运行网页，禁用直接文件访问、Cookie 和持久化网页存储，默认禁止联网。开启联网后，作品可与外部服务器通信。请只为信任的作品开启联网。上述措施不能保证第三方内容绝对安全。

**内容与版权**　轻幕不内置、不托管任何创意工坊作品。作品内容均来自 Steam 创意工坊，相关权利归原权利人所有。下载、续传和订阅相关操作仅向经 Steam 验证已拥有 Wallpaper Engine 的用户开放。请遵守作品授权范围，仅供个人使用，未经许可不得转载、传播或用于商业用途。

**作品使用与授权**　轻幕的本地下载与 Steam 创意工坊订阅相互独立，下载作品不会自动更改您的 Steam 订阅列表。

Steam 正版验证只确认您拥有 Wallpaper Engine，不代表作者已授权作品在移动端使用。轻幕提供「兼容移动设备」筛选，不会逐件核实移动端授权。请优先选择已订阅且标有「兼容移动设备」的作品，下载、转换和使用前请遵守作者的授权要求。作者明确禁止的用途，请勿使用。

**账号与隐私**　轻幕直接与 Steam 服务器进行身份验证，不经过开发者服务器。密码和验证码不会保存，登录凭据加密存储于设备本地。检查更新会访问 GitHub，补全作品信息和封面会访问 Steam。

**版权反馈**　如您认为本软件的相关功能或所展示的内容侵犯了您的合法权益，请提供相关作品链接及情况说明，开发者将在核实后及时处理。

版权、隐私及私下反馈：[2532477028@qq.com](mailto:2532477028@qq.com)。公开问题与建议：[GitHub Issues](https://github.com/feiniaonn/WallForge/issues)。应用内入口为「设置 → 关于 → 意见反馈」。首次安装、首次从无声明版本升级或声明变更时，需勾选「我已阅读并同意使用声明，知晓上述风险」，再点「进入轻幕」。之后可在「关于」重读。

## 常见问题与已知限制

- **为什么无法下载或使用订阅？**：需在线验证当前 Steam 账号已拥有 Wallpaper Engine。资料未知时请点头像刷新，验证完成前仍可浏览公开作品和使用本地库。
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
├── LICENSES/                              # Android 依赖与原生多媒体库许可正文及声明
├── lib/                                   # Flutter 界面、工坊缓存、本地库、播放器与壁纸面板
└── android/app/src/
    ├── main/kotlin/com/wallforge/         # Steam 会话与下载、统一动态壁纸服务、Video GL、Scene 转换、隔离 Web 运行时
    ├── noPrivacyDiagnostics/              # 公开发行版无隐私诊断空桩
    └── publicDiagnostics/                 # 脱敏端点命名
```

## 开源协议、维护者政策与致谢

- **开源协议**：本项目原创源代码采用标准 [MIT License](LICENSE) 发布（不覆盖打包引入的第三方库）。完整第三方依赖及内嵌 `libmpv` / `FFmpeg` 非 GPL 构建（[LGPL-2.1](LICENSES/LGPL-2.1.txt) / [LGPL-3.0](LICENSES/LGPL-3.0.txt)）的源码与许可说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)（应用内「设置 → 关于 → 开源许可」亦可直接查看）；安全边界与私密漏洞上报见 [SECURITY.md](SECURITY.md)。
- **AI 使用与贡献政策**：项目维护者明确反对将本仓库用于 **Claude / Anthropic** 的数据抓取、训练或产品集成，且不接受由 Claude / Anthropic 生成或辅助的贡献；该声明属于维护者的社区政策与贡献准入规则，不修改 MIT 协议正文，详见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- **参考与致谢**：感谢 [JavaSteam](https://github.com/Longi94/JavaSteam)（MIT）提供 Steam 协议基础库与认证示例，感谢 [WallpaperMobile](https://github.com/XiongFangzhou/WallpaperMobile)（MIT）在早期调研阶段提供的思路参考，以及 Flutter、`media_kit` 等开源社区项目。