import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'services/bridge.dart';
import 'video_preview_overlay.dart';
import 'wallpaper_crop.dart';

class VideoPreviewResult {
  const VideoPreviewResult({
    required this.cropX,
    required this.cropY,
    required this.rotation,
    this.applied = false,
  });

  final double cropX;
  final double cropY;
  final int rotation;
  final bool applied;
}

Future<VideoPreviewResult?> showVideoWallpaperPreview(
  BuildContext context, {
  required Map movie,
  required double cropX,
  required double cropY,
  required bool crop,
  int rotation = 0,
  Size? sourceSize,
}) async {
  return Navigator.of(context).push<VideoPreviewResult>(
    MaterialPageRoute(
      builder: (_) => _VideoWallpaperPreviewPage(
        movie: movie,
        cropX: cropX,
        cropY: cropY,
        crop: crop,
        rotation: rotation,
        sourceSize: sourceSize,
      ),
    ),
  );
}

class RotatedWallpaperPreview extends StatelessWidget {
  const RotatedWallpaperPreview({
    super.key,
    required this.rotation,
    required this.child,
  });

  final int rotation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final quarterTurns = switch (rotation) {
      90 => 1,
      180 => 2,
      270 => 3,
      _ => 0,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.maxWidth.isFinite || !constraints.maxHeight.isFinite) {
          return child;
        }
        return Center(
          child: RotatedBox(
            quarterTurns: quarterTurns,
            child: SizedBox(
              width: quarterTurns.isEven
                  ? constraints.maxWidth
                  : constraints.maxHeight,
              height: quarterTurns.isEven
                  ? constraints.maxHeight
                  : constraints.maxWidth,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class VideoWallpaperLivePreview extends StatefulWidget {
  const VideoWallpaperLivePreview({
    super.key,
    required this.movie,
    required this.cropX,
    required this.cropY,
    required this.crop,
    this.sourceSize,
    this.rotation = 0,
    this.onVideoSize,
    this.onCropDrag,
    this.fullscreen = false,
    this.enabled = true,
    this.onClose,
    this.onRotationChanged,
    this.onApply,
  });

  final Map movie;
  final double cropX;
  final double cropY;
  final bool crop;
  final Size? sourceSize;
  final int rotation;
  final ValueChanged<Size>? onVideoSize;
  final void Function(Offset delta, Size size)? onCropDrag;
  final bool fullscreen;
  final bool enabled;
  final VoidCallback? onClose;
  final ValueChanged<int>? onRotationChanged;
  final VoidCallback? onApply;

  @override
  State<VideoWallpaperLivePreview> createState() =>
      VideoWallpaperLivePreviewState();
}

class VideoWallpaperLivePreviewState extends State<VideoWallpaperLivePreview>
    with WidgetsBindingObserver {
  Player? player;
  VideoController? controller;
  bool ready = false;
  bool failed = false;
  bool showControls = true;
  int? videoWidth;
  int? videoHeight;
  Size? detectedSize;
  StreamSubscription<int?>? widthSubscription;
  StreamSubscription<int?>? heightSubscription;
  StreamSubscription<String>? errorSubscription;
  Future<void> openingPlayer = Future<void>.value();
  Future<void> releasingPlayer = Future<void>.value();
  int _resumeEpoch = 0;
  bool _manuallySuspended = false;

  bool get _appForeground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.enabled && _appForeground) _createPlayer();
  }

  @override
  void didUpdateWidget(covariant VideoWallpaperLivePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      unawaited(releasePlayer());
    } else if (!oldWidget.enabled && widget.enabled) {
      unawaited(resumePlayer());
    }
  }

  void _createPlayer() {
    if (!mounted || !widget.enabled || player != null) return;
    if ((widget.movie['path'] as String? ?? '').isEmpty) {
      setState(() => failed = true);
      return;
    }
    ensureMediaKitInitialized();
    final created = Player();
    setState(() {
      player = created;
      controller = VideoController(created);
      ready = false;
      failed = false;
    });
    videoWidth = created.state.width;
    videoHeight = created.state.height;
    _reportVideoSize();
    widthSubscription = created.stream.width.listen((value) {
      if (player != created) return;
      videoWidth = value;
      _reportVideoSize();
    });
    heightSubscription = created.stream.height.listen((value) {
      if (player != created) return;
      videoHeight = value;
      _reportVideoSize();
    });
    errorSubscription = created.stream.error.listen((_) {
      if (player != created || !mounted || ready) return;
      setState(() {
        failed = true;
        ready = false;
      });
    });
    openingPlayer = _open(created);
    unawaited(openingPlayer);
  }

  void _reportVideoSize() {
    final width = videoWidth, height = videoHeight;
    if (width == null || height == null || width <= 0 || height <= 0) return;
    final next = Size(width.toDouble(), height.toDouble());
    if (next == detectedSize) return;
    detectedSize = next;
    if (mounted) setState(() {});
    widget.onVideoSize?.call(next);
  }

  Future<void> releasePlayer() => _releasePlayer(updateUi: true);

  Future<void> resumePlayer() async {
    if (!mounted || !widget.enabled) return;
    _manuallySuspended = false;
    final epoch = ++_resumeEpoch;
    await releasingPlayer;
    if (!mounted ||
        !widget.enabled ||
        epoch != _resumeEpoch ||
        !_appForeground) {
      return;
    }
    _createPlayer();
  }

  Future<void> _releasePlayer({
    required bool updateUi,
    bool fromLifecycle = false,
  }) {
    _resumeEpoch++;
    if (!fromLifecycle) _manuallySuspended = true;
    final released = player;
    if (released == null) return releasingPlayer;
    player = null;
    controller = null;
    if (updateUi && mounted) {
      setState(() {
        ready = false;
        failed = false;
      });
    }
    final opening = openingPlayer;
    final width = widthSubscription;
    final height = heightSubscription;
    final error = errorSubscription;
    widthSubscription = null;
    heightSubscription = null;
    errorSubscription = null;
    releasingPlayer = () async {
      try {
        await Future.wait([
          if (width != null) width.cancel(),
          if (height != null) height.cancel(),
          if (error != null) error.cancel(),
        ]);
      } catch (_) {}
      try {
        await opening;
      } catch (_) {}
      try {
        await released.dispose();
      } catch (_) {}
    }();
    return releasingPlayer;
  }

  Future<void> _open(Player created) async {
    try {
      await created.setPlaylistMode(PlaylistMode.single);
      await created.setVolume(0);
      if (!mounted || !widget.enabled || player != created) return;
      final path = widget.movie['path'] as String? ?? '';
      await created.open(
        Media(path.startsWith('content://') ? path : Uri.file(path).toString()),
        play: true,
      );
      if (mounted && player == created) {
        setState(() {
          ready = true;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted && player == created) setState(() => failed = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!widget.enabled || _manuallySuspended) return;
      if (player == null) {
        unawaited(resumePlayer());
      } else if (ready) {
        unawaited(player?.play());
      }
    } else if (state == AppLifecycleState.inactive) {
      unawaited(player?.pause());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(_releasePlayer(updateUi: true, fromLifecycle: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_releasePlayer(updateUi: false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cover = widget.movie['cover'] as String? ?? '';
    final path = widget.movie['path'] as String? ?? '';
    final fallback = cover.isNotEmpty && File(cover).existsSync()
        ? Image.file(File(cover), fit: BoxFit.cover)
        : const ColoredBox(
            color: Color(0xFF17191F),
            child: Center(
              child: Icon(Icons.play_circle_outline_rounded, size: 38),
            ),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final source = wallpaperSourceSize(
          widget.movie['resolution'],
          detected: widget.sourceSize ?? detectedSize,
        );
        final axis = source == null
            ? WallpaperCropAxis.none
            : wallpaperCropAxis(
                source: source,
                viewport: size,
                crop: widget.crop,
              );
        final canDrag = widget.onCropDrag != null;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.fullscreen
              ? () => setState(() => showControls = !showControls)
              : null,
          onHorizontalDragUpdate:
              !canDrag || axis != WallpaperCropAxis.horizontal
              ? null
              : (details) => widget.onCropDrag!(details.delta, size),
          onVerticalDragUpdate: !canDrag || axis != WallpaperCropAxis.vertical
              ? null
              : (details) => widget.onCropDrag!(details.delta, size),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (ready && !failed && path.isNotEmpty)
                Video(
                  controller: controller!,
                  fit: widget.crop ? BoxFit.cover : BoxFit.contain,
                  alignment: wallpaperCropAlignment(widget.cropX, widget.cropY),
                  controls: NoVideoControls,
                  wakelock: false,
                  pauseUponEnteringBackgroundMode: true,
                )
              else
                fallback,
              if (!ready && !failed)
                const Center(
                  child: SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              if (widget.fullscreen)
                VideoPreviewOverlay(
                  padding: _rotatedPadding(context),
                  axis: axis,
                  rotation: widget.rotation,
                  showControls: showControls,
                  onClose: widget.onClose ?? () => Navigator.maybePop(context),
                  onRotationChanged: widget.onRotationChanged,
                  onApply: widget.onApply,
                ),
            ],
          ),
        );
      },
    );
  }

  EdgeInsets _rotatedPadding(BuildContext context) {
    final p = MediaQuery.paddingOf(context);
    return switch (widget.rotation) {
      90 => EdgeInsets.fromLTRB(p.top, p.right, p.bottom, p.left),
      180 => EdgeInsets.fromLTRB(p.right, p.bottom, p.left, p.top),
      270 => EdgeInsets.fromLTRB(p.bottom, p.left, p.top, p.right),
      _ => p,
    };
  }
}

class _VideoWallpaperPreviewPage extends StatefulWidget {
  const _VideoWallpaperPreviewPage({
    required this.movie,
    required this.cropX,
    required this.cropY,
    required this.crop,
    this.rotation = 0,
    this.sourceSize,
  });
  final Map movie;
  final double cropX;
  final double cropY;
  final bool crop;
  final int rotation;
  final Size? sourceSize;

  @override
  State<_VideoWallpaperPreviewPage> createState() =>
      _VideoWallpaperPreviewPageState();
}

class _VideoWallpaperPreviewPageState
    extends State<_VideoWallpaperPreviewPage> {
  final GlobalKey<VideoWallpaperLivePreviewState> previewKey =
      GlobalKey<VideoWallpaperLivePreviewState>();
  late double cropX = widget.cropX;
  late double cropY = widget.cropY;
  late int rotation = widget.rotation;
  Size? detectedVideoSize;
  bool closing = false;

  VideoPreviewResult _result({bool applied = false}) => VideoPreviewResult(
    cropX: cropX,
    cropY: cropY,
    rotation: rotation,
    applied: applied,
  );

  Future<void> _finish({bool applied = false}) async {
    if (closing) return;
    closing = true;
    try {
      await previewKey.currentState?.releasePlayer();
    } finally {
      if (mounted) Navigator.of(context).pop(_result(applied: applied));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<VideoPreviewResult>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_finish());
    },
    child: Scaffold(
      backgroundColor: Colors.black,
      body: Builder(
        builder: (context) {
          final source = wallpaperSourceSize(
            widget.movie['resolution'],
            detected: widget.sourceSize ?? detectedVideoSize,
          );
          return RotatedWallpaperPreview(
            rotation: rotation,
            child: VideoWallpaperLivePreview(
              key: previewKey,
              movie: widget.movie,
              cropX: cropX,
              cropY: cropY,
              crop: widget.crop,
              rotation: rotation,
              sourceSize: source,
              onVideoSize: (value) {
                if (detectedVideoSize != value) {
                  setState(() => detectedVideoSize = value);
                }
              },
              fullscreen: true,
              onRotationChanged: (next) => setState(() => rotation = next),
              onClose: () => unawaited(_finish()),
              onApply: () => unawaited(_finish(applied: true)),
              onCropDrag: (delta, size) {
                if (source == null) return;
                final axis = wallpaperCropAxis(
                  source: source,
                  viewport: size,
                  crop: widget.crop,
                );
                setState(() {
                  if (axis == WallpaperCropAxis.horizontal) {
                    final visibleFraction =
                        size.width *
                        source.height /
                        (size.height * source.width);
                    cropX = cropPositionFromDrag(
                      current: cropX,
                      delta: delta.dx,
                      viewportExtent: size.width,
                      visibleFraction: visibleFraction,
                    );
                  } else if (axis == WallpaperCropAxis.vertical) {
                    final visibleFraction =
                        size.height *
                        source.width /
                        (size.width * source.height);
                    cropY = cropPositionFromDrag(
                      current: cropY,
                      delta: delta.dy,
                      viewportExtent: size.height,
                      visibleFraction: visibleFraction,
                    );
                  }
                });
              },
            ),
          );
        },
      ),
    ),
  );
}
