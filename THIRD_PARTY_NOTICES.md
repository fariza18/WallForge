# 第三方开源组件与参考声明

**WallForge · 轻幕** 的原创源代码采用 [MIT License](LICENSE) 发布。仓库根目录的 `LICENSE` 仅覆盖轻幕原创代码，**不覆盖**构建与打包所引入的第三方开源依赖及原生共享库；各第三方组件均保留其原始版权与许可协议。

在「设置 → 关于 → 开源许可」中可离线查看下列 Android 直接依赖、原生媒体库的许可正文，以及 Flutter 收集的 Dart 包许可。Flutter 的自动收集不覆盖 Gradle 依赖。

## 1. Dart / Flutter 运行时依赖

| 组件 | 声明版本 | 许可证 | 项目地址 |
| --- | --- | --- | --- |
| Flutter / Dart SDK | 3.50.3 / 3.14.3 | BSD-3-Clause | https://github.com/flutter/flutter |
| material_ui | ^1.1.0（锁定 1.13.0） | BSD-3-Clause | https://github.com/flutter/packages/tree/main/packages/material_ui |
| dio | ^5.11.1 | MIT | https://github.com/cfug/dio |
| cached_network_image | ^4.1.1 | MIT | https://github.com/Baseflow/flutter_cached_network_image |
| flutter_cache_manager | ^3.6.0 | MIT | https://github.com/Baseflow/flutter_cache_manager |
| http | ^1.7.0 | BSD-3-Clause | https://github.com/dart-lang/http |
| media_kit / media_kit_video | ^1.2.6 / ^2.0.1 | MIT | https://github.com/media-kit/media-kit |
| media_kit_libs_android_video | ^1.3.8（原生构建 v1.1.7） | MIT（包装层）；内嵌原生库为 LGPL，见第 3 节 | https://github.com/media-kit/media-kit |
| qr_flutter | ^4.1.0 | BSD-3-Clause | https://github.com/theyakka/qr.flutter |
| html | ^0.15.6（锁定 0.15.8） | MIT | https://github.com/dart-lang/tools |

> 开发期依赖（不打入 Release APK 运行时代码）：`flutter_lints`（^6.0.0，BSD-3-Clause）。

## 2. Android / Kotlin 运行时依赖

| 组件 | 版本 | 随附版权与许可正文 | 对应上游文件 |
| --- | --- | --- | --- |
| JavaSteam (`in.dragonbra:javasteam`) | 1.8.0 | [MIT](LICENSES/JavaSteam.txt) | [LICENSE](https://github.com/Longi94/JavaSteam/blob/1.8.0/LICENSE) |
| Ktor Client (`ktor-client-core/cio/websockets`) | 3.3.3 | [Apache-2.0](LICENSES/Ktor.txt) | [LICENSE](https://github.com/ktorio/ktor/blob/3.3.3/LICENSE) · [客户端版权行](https://github.com/ktorio/ktor/blob/3.3.3/ktor-client/ktor-client-core/common/src/io/ktor/client/HttpClient.kt) |
| OkHttp (`okhttp` / `okhttp-coroutines`) | 5.3.2 | [Apache-2.0](LICENSES/OkHttp.txt) | [LICENSE.txt](https://github.com/square/okhttp/blob/parent-5.3.2/LICENSE.txt) · [README 版权行](https://github.com/square/okhttp/blob/parent-5.3.2/README.md#license) |
| Protocol Buffers (`protobuf-java`) | 4.31.1 | [BSD-3-Clause](LICENSES/protobuf-java.txt) | [LICENSE](https://github.com/protocolbuffers/protobuf/blob/v31.1/LICENSE) |
| SpongyCastle (`com.madgag.spongycastle:prov` / `core`) | 1.58.0.0 | [Bouncy Castle Licence (MIT-style)](LICENSES/SpongyCastle.txt) | [LICENSE.html](https://github.com/rtyley/spongycastle/blob/sc-v1.58.0.0/LICENSE.html)（去除 HTML 标签） |
| XZ for Java (`org.tukaani:xz`) | 1.10 | [0BSD](LICENSES/XZ.txt) | [COPYING](https://github.com/tukaani-project/xz-java/blob/v1.10/COPYING) |
| kotlinx-coroutines-android | 1.10.2 | [Apache-2.0（含 NOTICE）](LICENSES/kotlinx.coroutines.txt) | [NOTICE.txt](https://github.com/Kotlin/kotlinx.coroutines/blob/1.10.2/license/NOTICE.txt) · [LICENSE.txt](https://github.com/Kotlin/kotlinx.coroutines/blob/1.10.2/LICENSE.txt) |
| zstd-jni（含 Zstandard） | 1.5.7-6 | [JNI 的 BSD-2-Clause 与原生库的 BSD-3-Clause](LICENSES/zstd-jni.txt) | [JNI LICENSE](https://github.com/luben/zstd-jni/blob/v1.5.7-6/LICENSE) · [原生库 LICENSE](https://github.com/luben/zstd-jni/blob/v1.5.7-6/src/main/native/LICENSE) |

更新 `android/app/build.gradle.kts` 中的直接依赖时，按版本标签同步本表、`LICENSES/` 正文与 `lib/src/licenses_page.dart` 的组件列表。`pubspec.yaml` 将 `LICENSES/` 的直接子文件打入应用。

## 3. 原生动态库（LGPL）许可与源码交付说明

本项目通过 `media_kit_libs_android_video`（锁定 `1.3.8`，拉取上游预编译 `media-kit/libmpv-android-video-build` `v1.1.7` 默认非 GPL 变体）以动态共享库（`.so`）形式分发播放组件 `libmpv.so`，其上游包含：

- **mpv**：采用非 GPL 配置构建（`-Dgpl=false`），适用 **GNU LGPL v2.1 or later**。
  - 上游源码仓库：https://github.com/mpv-player/mpv
  - 完整许可正文：[LICENSES/LGPL-2.1.txt](LICENSES/LGPL-2.1.txt)（同时随 APK 资产打包并注册于应用开源许可清单）
- **FFmpeg**：采用非 GPL 配置构建（`--disable-gpl --enable-version3`），适用 **GNU LGPL v3.0 or later**。
  - 上游源码仓库：https://github.com/FFmpeg/FFmpeg
  - 完整许可正文：[LICENSES/LGPL-3.0.txt](LICENSES/LGPL-3.0.txt) 及配套 [LICENSES/GPL-3.0.txt](LICENSES/GPL-3.0.txt)（均已随 APK 资产打包，并可在应用内「设置 → 关于 → 开源许可」中查看）
- **对应 Android 原生构建脚本与发布版本（`v1.1.7`）**：
  - 构建仓库与发布页：https://github.com/media-kit/libmpv-android-video-build/releases/tag/v1.1.7
  - Flutter 封装仓库：https://github.com/media-kit/media-kit

本项目未对上游 `mpv` / `FFmpeg` 源码作任何私有修改，且未启用 GPL 变体。依据 LGPL 对组合应用与动态链接库的要求，用户可从上述对应版本上游源码自行编译兼容的 `libmpv.so` 替换本应用源码构建或 APK 中的对应 `.so` 共享库后重新签名打包使用。

## 4. 参考项目与致谢

- **JavaSteam**（MIT）：https://github.com/Longi94/JavaSteam —— 提供了 Steam CM 协议与二维码认证示例参考。
- **WallpaperMobile**（MIT）：https://github.com/XiongFangzhou/WallpaperMobile —— 项目早期调研阶段参考了其 Steam 工坊会话、下载校验与 Android 集成思路（参考版本 `89f4b40`）。
- 本项目的 Scene `.mpkg` 转换（`PkgArchive`、`TexConverter`、`SceneMpkgConverter`、`ShaderGlesFixer`、`Lz4Block`、`GifEncoder`）均为按公开格式规范独立编写的纯 Kotlin 实现。
