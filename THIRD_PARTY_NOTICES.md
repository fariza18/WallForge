# 第三方开源组件与参考声明

**WallForge · 轻幕** 的原创源代码采用 [MIT License](LICENSE) 发布。仓库根目录的 `LICENSE` 仅覆盖轻幕原创代码，**不覆盖**构建与打包所引入的第三方开源依赖及原生共享库；各第三方组件均保留其原始版权与许可协议。

完整依赖树与 Flutter 传递依赖的许可汇总同时随安装包内置于 Flutter 开源许可数据中。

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
