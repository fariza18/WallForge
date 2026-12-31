import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';
import 'video_wallpaper_preview.dart';
import 'wallpaper_crop.dart';
import 'wallpaper_sheet_layout.dart';

Future<void> showVideoWallpaperSheet(BuildContext context, Map movie) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 460),
      builder: (_) => _VideoWallpaperSheet(movie: movie),
    );

class VideoWallpaperActions extends StatelessWidget {
  const VideoWallpaperActions({
    super.key,
    required this.movie,
    required this.onDelete,
  });

  final Map movie;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '删除本地视频',
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
        onPressed: onDelete,
      ),
      IconButton(
        tooltip: '设置轻幕壁纸',
        icon: const Icon(Icons.wallpaper_rounded, size: 20),
        onPressed: () => showVideoWallpaperSheet(context, movie),
      ),
    ],
  );
}

class _VideoWallpaperSheet extends StatefulWidget {
  const _VideoWallpaperSheet({required this.movie});
  final Map movie;

  @override
  State<_VideoWallpaperSheet> createState() => _VideoWallpaperSheetState();
}

class _VideoWallpaperSheetState extends State<_VideoWallpaperSheet>
    with WidgetsBindingObserver {
  final GlobalKey<VideoWallpaperLivePreviewState> previewKey =
      GlobalKey<VideoWallpaperLivePreviewState>();
  String get path => widget.movie['path'] as String;
  late Future<VideoWallpaperState> state = getVideoWallpaper(path);
  VideoWallpaperScaling? scaling;
  bool? muted;
  double? cropX;
  double? cropY;
  Size? detectedVideoSize;
  bool updatingDisplay = false;
  bool previewing = false;
  bool get busy => updatingDisplay || previewing;
  String? errorMessage;
  String? successMessage;
  Timer? cropSave;
  bool cropDirty = false;
  int cropRevision = 0;
  Future<void> pendingCrop = Future.value();

  bool sameVideo(VideoWallpaperState current) =>
      current.id == widget.movie['id'] && current.path == widget.movie['path'];
  double x(VideoWallpaperState current) =>
      cropX ?? (sameVideo(current) ? current.cropX : 0.5);
  double y(VideoWallpaperState current) =>
      cropY ?? (sameVideo(current) ? current.cropY : 0.5);
  int direction(VideoWallpaperState current) =>
      rotation ?? (sameVideo(current) ? current.rotation : 0);
  int? rotation;
  VideoWallpaperScaling mode(VideoWallpaperState current) =>
      scaling ?? current.scaling;

  Future<void> changeDisplay(
    VideoWallpaperState current, {
    VideoWallpaperScaling? nextMode,
    bool? nextMuted,
  }) async {
    if (busy) return;
    final active =
        current.active && current.activeType == 'video' && sameVideo(current);
    final previousMode = scaling;
    final previousMuted = muted;
    setState(() {
      successMessage = null;
      errorMessage = null;
      scaling = nextMode ?? scaling;
      muted = nextMuted ?? muted;
      updatingDisplay = active;
    });
    if (!active) return;
    try {
      await updateVideoWallpaper(path: path, scaling: nextMode, muted: nextMuted);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        scaling = previousMode;
        muted = previousMuted;
        errorMessage = error.message ?? '保存壁纸设置失败';
      });
    } finally {
      if (mounted) setState(() => updatingDisplay = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle == AppLifecycleState.resumed) refreshState();
  }

  void refreshState() {
    if (mounted) {
      setState(() {
        state = getVideoWallpaper(path);
      });
    }
  }

  @override
  void dispose() {
    cropSave?.cancel();
    if (cropDirty) {
      unawaited(flushCrop().catchError((_) {}));
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void changeCrop(
    VideoWallpaperState current,
    double value, {
    required bool horizontal,
  }) {
    if (busy) return;
    setState(() {
      successMessage = null;
      if (horizontal) {
        cropX = value;
      } else {
        cropY = value;
      }
      cropDirty = true;
      cropRevision++;
    });
    cropSave?.cancel();
    if (current.id != widget.movie['id'] ||
        current.path != widget.movie['path']) {
      cropDirty = false;
      return;
    }
    cropSave = Timer(const Duration(milliseconds: 180), () async {
      try {
        await flushCrop();
      } catch (_) {
        if (mounted) setState(() => errorMessage = '保存裁剪位置失败');
      }
    });
  }

  Future<void> flushCrop() {
    cropSave?.cancel();
    if (!cropDirty) return pendingCrop;
    final revision = cropRevision;
    final nextX = cropX;
    final nextY = cropY;
    final target = path;
    pendingCrop = pendingCrop
        .catchError((_) {})
        .then(
          (_) => updateVideoWallpaper(path: target, cropX: nextX, cropY: nextY),
        );
    return pendingCrop.then((_) {
      if (revision == cropRevision) cropDirty = false;
    });
  }

  void dragCrop(
    VideoWallpaperState current,
    Offset delta,
    Size size,
    WallpaperCropAxis axis,
    Size source,
  ) {
    if (axis == WallpaperCropAxis.horizontal) {
      final fraction =
          (size.width / size.height) / (source.width / source.height);
      changeCrop(
        current,
        cropPositionFromDrag(
          current: x(current),
          delta: delta.dx,
          viewportExtent: size.width,
          visibleFraction: fraction,
        ),
        horizontal: true,
      );
    } else if (axis == WallpaperCropAxis.vertical) {
      final fraction =
          (source.width / source.height) / (size.width / size.height);
      changeCrop(
        current,
        cropPositionFromDrag(
          current: y(current),
          delta: delta.dy,
          viewportExtent: size.height,
          visibleFraction: fraction,
        ),
        horizontal: false,
      );
    }
  }

  Future<void> openPreviewSettings(VideoWallpaperState current) async {
    if (busy) return;
    cropSave?.cancel();
    setState(() => previewing = true);
    var failureMessage = '保存裁剪位置失败';
    try {
      await flushCrop();
      failureMessage = '打开预览失败';
      await previewKey.currentState?.releasePlayer();
      if (!mounted) return;
      final result = await showVideoWallpaperPreview(
        context,
        movie: widget.movie,
        cropX: x(current),
        cropY: y(current),
        crop: mode(current) == VideoWallpaperScaling.crop,
        rotation: direction(current),
        sourceSize: wallpaperSourceSize(
          widget.movie['resolution'],
          detected: detectedVideoSize,
        ),
      );
      if (!mounted || result == null) return;
      setState(() {
        cropX = result.cropX;
        cropY = result.cropY;
        rotation = result.rotation;
      });
      if (!result.applied) return;
      final sameActiveVideo =
          current.active && current.activeType == 'video' && sameVideo(current);
      setState(() {
        errorMessage = null;
        successMessage = null;
      });
      failureMessage = '设置轻幕壁纸失败';
      final applied = await setVideoWallpaper(
        id: widget.movie['id'] as String,
        path: widget.movie['path'] as String,
        scaling: mode(current),
        muted: muted ?? current.muted,
        cropX: result.cropX,
        cropY: result.cropY,
        rotation: result.rotation,
        openPicker: true,
      );
      if (!applied) {
        if (mounted) {
          setState(() {
            state = getVideoWallpaper(path);
            successMessage = null;
          });
        }
        return;
      }
      if (mounted) {
        final refreshed = await getVideoWallpaper(path);
        if (!mounted) return;
        setState(() {
          state = Future.value(refreshed);
          if (refreshed.active &&
              refreshed.activeType == 'video' &&
              sameVideo(refreshed)) {
            successMessage = sameActiveVideo ? '已更新当前壁纸设置' : '已切换为当前壁纸';
          }
        });
      }
    } catch (error) {
      if (mounted) {
        final message = error is PlatformException ? error.message : null;
        setState(() {
          successMessage = null;
          errorMessage = message ?? failureMessage;
        });
      }
    } finally {
      if (mounted) setState(() => previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<VideoWallpaperState>(
    future: state,
    builder: (context, result) {
      final current = result.data;
      final colors = Theme.of(context).colorScheme;
      final previewSource = wallpaperSourceSize(
        widget.movie['resolution'],
        detected: detectedVideoSize,
      );
      final physicalViewport = MediaQuery.sizeOf(context);
      final currentDir = current == null ? 0 : direction(current);
      final previewViewport = currentDir == 90 || currentDir == 270
          ? Size(physicalViewport.height, physicalViewport.width)
          : physicalViewport;
      final axis = previewSource == null || current == null
          ? WallpaperCropAxis.none
          : wallpaperCropAxis(
              source: previewSource,
              viewport: previewViewport,
              crop: mode(current) == VideoWallpaperScaling.crop,
            );
      final previewMode = current == null
          ? VideoWallpaperScaling.crop
          : mode(current);
      final compactWidth = physicalViewport.width < 350;
      final settings = <Widget>[
        if (result.hasError)
          Text('读取壁纸设置失败，请稍后重试', style: TextStyle(color: colors.error)),
        if (current == null && !result.hasError)
          const LinearProgressIndicator(),
        if (current != null)
          WallpaperSettingsCard(
            rows: [
              WallpaperSettingRow(
                label: '画面显示',
                stacked: compactWidth,
                control: SegmentedButton<VideoWallpaperScaling>(
                  style: compactSegmentStyle(colors),
                  segments: const [
                    ButtonSegment(
                      value: VideoWallpaperScaling.crop,
                      label: Text('铺满裁剪'),
                    ),
                    ButtonSegment(
                      value: VideoWallpaperScaling.fit,
                      label: Text('完整显示'),
                    ),
                  ],
                  selected: {previewMode},
                  showSelectedIcon: false,
                  onSelectionChanged: busy
                      ? null
                      : (value) => changeDisplay(current, nextMode: value.single),
                ),
              ),
              if (axis != WallpaperCropAxis.none)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Text(
                        axis == WallpaperCropAxis.horizontal ? '左右位置' : '上下位置',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 7,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 14,
                            ),
                          ),
                          child: Slider(
                            value: axis == WallpaperCropAxis.horizontal
                                ? x(current)
                                : y(current),
                            onChanged: busy
                                ? null
                                : (value) => changeCrop(
                                    current,
                                    value,
                                    horizontal:
                                        axis == WallpaperCropAxis.horizontal,
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              WallpaperSettingRow(
                label: '静音',
                control: Switch.adaptive(
                  value: muted ?? current.muted,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: busy
                      ? null
                      : (value) => changeDisplay(current, nextMuted: value),
                ),
              ),
            ],
          ),
      ];
      return WallpaperSheetLayout(
        item: widget.movie,
        busy: busy,
        type: '视频',
        icon: Icons.play_circle_outline_rounded,
        active: current?.active == true,
        activeType: current?.activeType ?? '',
        screens: current?.screens ?? 0,
        currentActive:
            current != null &&
            current.active &&
            current.activeType == 'video' &&
            sameVideo(current),
        error: errorMessage,
        success: successMessage,
        preview: current == null
            ? const ColoredBox(color: Color(0xFF17191F))
            : RotatedWallpaperPreview(
                rotation: direction(current),
                child: VideoWallpaperLivePreview(
                  key: previewKey,
                  movie: widget.movie,
                  cropX: x(current),
                  cropY: y(current),
                  crop: previewMode == VideoWallpaperScaling.crop,
                  sourceSize: previewSource,
                  enabled: !previewing && ModalRoute.isCurrentOf(context) != false,
                  onVideoSize: (size) {
                    if (detectedVideoSize != size) {
                      setState(() => detectedVideoSize = size);
                    }
                  },
                  onCropDrag: busy || previewSource == null
                      ? null
                      : (delta, size) {
                          final actualAxis = wallpaperCropAxis(
                            source: previewSource,
                            viewport: size,
                            crop: previewMode == VideoWallpaperScaling.crop,
                          );
                          dragCrop(
                            current,
                            delta,
                            size,
                            actualAxis,
                            previewSource,
                          );
                        },
                ),
              ),
        actions: WallpaperActionRow(
          busy: previewing || current == null,
          onOpen: current == null || updatingDisplay
              ? null
              : () => openPreviewSettings(current),
        ),
        settings: settings,
      );
    },
  );
}
