# 第三方开源组件与参考声明

**WallForge · 轻幕** 的原创代码采用 [MIT License](LICENSE) 发布。本项目构建与运行所依赖的第三方开源软件各自保留其原始版权与许可协议，均不因本仓库的任何社区政策而受限。

## 1. Dart / Flutter 依赖

| 组件 | 版本 | 许可证 | 项目地址 |
| --- | --- | --- | --- |
| Flutter / Dart SDK | 3.50.3 / 3.14.3 | BSD-3-Clause | https://github.com/flutter/flutter |
| material_ui | ^1.1.0（锁定 1.13.0） | BSD-3-Clause | https://github.com/flutter/packages/tree/main/packages/material_ui |
| dio | ^5.11.1 | MIT | https://github.com/cfug/dio |
| cached_network_image | ^4.1.1 | MIT | https://github.com/Baseflow/flutter_cached_network_image |
| flutter_cache_manager | ^3.6.0 | MIT | https://github.com/Baseflow/flutter_cache_manager |
| http | ^1.7.0 | BSD-3-Clause | https://github.com/dart-lang/http |
| media_kit / media_kit_video | ^1.2.6 / ^2.0.1 | MIT | https://github.com/media-kit/media-kit |
| media_kit_libs_android_video | ^1.3.8 | MIT（包装层）；内嵌原生库为 LGPL，见下方说明 | https://github.com/media-kit/media-kit |
| qr_flutter | ^4.1.0 | BSD-3-Clause | https://github.com/theyakka/qr.flutter |
| html | ^0.15.6（锁定 0.15.8） | MIT | https://github.com/dart-lang/tools |
| flutter_lints（开发依赖） | ^6.0.0 | BSD-3-Clause | https://github.com/flutter/packages |

## 2. Android / Kotlin 依赖

| 组件 | 版本 | 许可证 | 项目地址 |
| --- | --- | --- | --- |
| JavaSteam (`in.dragonbra:javasteam`) | 1.8.0 | MIT | https://github.com/Longi94/JavaSteam |
| Ktor Client (`ktor-client-core/cio/websockets`) | 3.3.3 | Apache-2.0 | https://github.com/ktorio/ktor |
| OkHttp (`okhttp` / `okhttp-coroutines`) | 5.3.2 | Apache-2.0 | https://github.com/square/okhttp |
| Protocol Buffers (`protobuf-java`) | 4.31.1 | BSD-3-Clause | https://github.com/protocolbuffers/protobuf |
| SpongyCastle (`com.madgag.spongycastle:prov`) | 1.58.0.0 | Bouncy Castle Licence (MIT-style) | https://github.com/rtyley/spongycastle |
| XZ for Java (`org.tukaani:xz`) | 1.10 | 0BSD | https://tukaani.org/xz/java.html |
| kotlinx-coroutines-android | 1.10.2 | Apache-2.0 | https://github.com/Kotlin/kotlinx.coroutines |
| zstd-jni | 1.5.7-6 | BSD-2-Clause | https://github.com/luben/zstd-jni |
| JUnit（仅测试） | 4.13.2 | EPL-1.0 | https://github.com/junit-team/junit4 |
| org.json（仅测试） | 20250517 | The JSON License / Public Domain | https://github.com/stleary/JSON-java |

## 3. 原生动态库（LGPL）特别说明

本项目通过 `media_kit_libs_android_video`（默认非 GPL 变体）以动态链接库（`.so`）形式分发播放组件 `libmpv.so`，其上游包含：

- **mpv**：使用非 GPL 构建（`-Dgpl=false`），适用 **LGPL-2.1-or-later**（https://github.com/mpv-player/mpv）。
- **FFmpeg**：使用非 GPL 构建（`--disable-gpl --enable-version3`），适用 **LGPL-3.0-or-later**（https://ffmpeg.org/）。
- 完整构建脚本与原生库源码来源见上游仓库：https://github.com/media-kit/media-kit 与 https://github.com/media-kit/libmpv-android-video-build。
- 依据 LGPL 要求，用户可自行从上述上游构建兼容版本的 `libmpv.so` 替换 APK 中的对应共享库后重新打包使用；本项目不修改上游 `libmpv` / `FFmpeg` 源码，且不启用 GPL 编码器变体。

## 4. 参考项目与致谢

- **JavaSteam**（MIT）：https://github.com/Longi94/JavaSteam —— 提供了 Steam CM 协议与二维码认证示例参考。
- **WallpaperMobile**（MIT）：https://github.com/XiongFangzhou/WallpaperMobile —— 项目早期调研阶段参考了其 Steam 工坊会话、下载校验与 Android 集成思路（参考版本 `89f4b40`）。
- 本项目的 Scene `.mpkg` 转换（`PkgArchive`、`TexConverter`、`SceneMpkgConverter`、`ShaderGlesFixer`、`Lz4Block`、`GifEncoder`）均为按公开格式规范独立编写的纯 Kotlin 实现。
