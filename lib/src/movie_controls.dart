import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'layout_settings.dart';
import 'movie_gestures.dart';
import 'movie_options.dart';

enum PlaybackMode {
  standard('自动', '自动解码'),
  softwareDecode('软解', '软件解码'),
  androidSurface('硬解', 'Android Surface 硬解');

  const PlaybackMode(this.label, this.description);
  final String label;
  final String description;
}

String? movieResolutionPixels(String? value) {
  final match = RegExp(
    r'(\d{3,5})\s*[x×]\s*(\d{3,5})',
    caseSensitive: false,
  ).firstMatch(value ?? '');
  if (match == null) return null;
  return '${match.group(1)} × ${match.group(2)}';
}

class MovieHeader extends StatelessWidget {
  const MovieHeader({
    super.key,
    required this.title,
    this.resolution,
    required this.mode,
    required this.onMode,
    this.onWallpaper,
  });

  final String title;
  final String? resolution;
  final PlaybackMode mode;
  final ValueChanged<PlaybackMode>? onMode;
  final VoidCallback? onWallpaper;

  @override
  Widget build(BuildContext context) {
    final pixels = movieResolutionPixels(resolution);
    return Row(
      children: [
        const BackButton(color: Colors.white),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 17,
                ),
              ),
              if (pixels != null)
                Text(
                  pixels,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (onWallpaper != null)
          IconButton(
            tooltip: '设为动态壁纸',
            onPressed: onWallpaper,
            icon: const Icon(Icons.wallpaper_rounded),
          ),
        MovieOptions<PlaybackMode>(
          tooltip: '切换解码方式',
          value: mode,
          onSelected: onMode,
          options: {
            for (final option in PlaybackMode.values)
              option: option.description,
          },
          child: SizedBox(
            height: 48,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      const Icon(Icons.memory_rounded, size: 17),
                      Text(
                        mode.label,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Icon(Icons.expand_more_rounded, size: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
    );
  }
}

class MovieControls extends StatefulWidget {
  const MovieControls({
    super.key,
    required this.player,
    required this.header,
    required this.onExternal,
    required this.onExit,
    required this.exitReady,
  });

  final Player player;
  final MovieHeader header;
  final VoidCallback onExternal;
  final VoidCallback onExit;
  final bool exitReady;

  @override
  State<MovieControls> createState() => _MovieControlsState();
}

class _MovieControlsState extends State<MovieControls>
    with WidgetsBindingObserver {
  Player get player => widget.player;
  late final StreamSubscription<bool> playing;
  Timer? hideTimer;
  bool visible = true;
  bool menuOpen = false;
  bool locked = false;
  bool scrubbing = false;
  final preview = MovieSeekPreview();
  PlayerState? beforeHold;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    playing = player.stream.playing.listen((active) {
      setState(() {
        if (!active) visible = true;
      });
      scheduleHide();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    menuOpen = ModalRoute.isCurrentOf(context) == false;
    scheduleHide();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) stopHold();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    hideTimer?.cancel();
    playing.cancel();
    preview.dispose();
    super.dispose();
  }

  void scheduleHide() {
    hideTimer?.cancel();
    if (!visible ||
        menuOpen ||
        scrubbing ||
        preview.dragging ||
        beforeHold != null ||
        !player.state.playing && !locked) {
      return;
    }
    hideTimer = Timer(
      const Duration(seconds: 3),
      () => setState(() => visible = false),
    );
  }

  void toggleLock() {
    preview.show(null);
    setState(() {
      locked = !locked;
      scrubbing = false;
      visible = true;
    });
    scheduleHide();
  }

  void previewSwipe(Duration? position) {
    preview.show(position);
    if (position == null) {
      scheduleHide();
    } else if (!visible) {
      setState(() => visible = true);
    }
  }

  void seek(Duration target) {
    preview.waitForPosition(player.stream.position, target);
    unawaited(player.seek(target));
    scheduleHide();
  }

  void startHold() {
    if (locked || beforeHold != null || scrubbing) return;
    hideTimer?.cancel();
    setState(() => beforeHold = player.state);
    unawaited(player.setRate(2));
    if (!beforeHold!.playing) unawaited(player.play());
  }

  void stopHold() {
    final previous = beforeHold;
    if (previous == null) return;
    setState(() => beforeHold = null);
    if (!previous.playing) unawaited(player.pause());
    unawaited(player.setRate(previous.rate));
    scheduleHide();
  }

  void skip(int seconds) {
    final state = player.state;
    if (state.duration <= Duration.zero) return;
    final target =
        (preview.value ?? state.position) + Duration(seconds: seconds);
    final ms = target.inMilliseconds.clamp(0, state.duration.inMilliseconds);
    seek(Duration(milliseconds: ms));
  }

  @override
  Widget build(BuildContext context) {
    final show = visible && beforeHold == null;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: widget.exitReady,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (locked) {
          toggleLock();
        } else {
          widget.onExit();
        }
      },
      child: Listener(
        onPointerDown: (_) => hideTimer?.cancel(),
        onPointerUp: (_) => scheduleHide(),
        onPointerCancel: (_) {
          stopHold();
          scheduleHide();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            MovieGestures(
              locked: locked || scrubbing,
              onDoubleTap: player.playOrPause,
              onTap: () {
                setState(() => visible = !visible);
                scheduleHide();
              },
              startHold: startHold,
              stopHold: stopHold,
              position: () => preview.value ?? player.state.position,
              duration: () => player.state.duration,
              onSeekPreview: previewSwipe,
              onSeek: seek,
            ),
            IgnorePointer(
              ignoring: !show,
              child: AnimatedOpacity(
                opacity: show ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (!locked) ...[
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xb8000000),
                                Colors.transparent,
                                Colors.transparent,
                                Color(0xd9000000),
                              ],
                              stops: [0, .24, .57, 1],
                            ),
                          ),
                        ),
                      ),
                      SafeArea(
                        minimum: const EdgeInsets.fromLTRB(4, 6, 4, 12),
                        child: Column(
                          children: [
                            widget.header,
                            const Spacer(),
                            transport(show),
                          ],
                        ),
                      ),
                    ],
                    SafeArea(
                      minimum: const EdgeInsets.symmetric(horizontal: 14),
                      child: Align(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton.filled(
                              tooltip: locked ? '解锁' : '锁定',
                              style: locked ? null : _sideStyle,
                              onPressed: toggleLock,
                              icon: Icon(
                                locked
                                    ? Icons.lock_rounded
                                    : Icons.lock_open_rounded,
                              ),
                            ),
                            if (!locked)
                              IconButton.filled(
                                tooltip: '旋转屏幕',
                                style: _sideStyle,
                                onPressed: () => applyOrientation(
                                  MediaQuery.orientationOf(context) ==
                                          Orientation.portrait
                                      ? OrientationPreference.landscape
                                      : OrientationPreference.portrait,
                                ),
                                icon: const Icon(Icons.screen_rotation_rounded),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (beforeHold != null)
              IgnorePointer(
                child: SafeArea(
                  minimum: const EdgeInsets.only(top: 24),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Chip(
                      backgroundColor: colors.primary,
                      side: BorderSide.none,
                      avatar: Icon(
                        Icons.fast_forward_rounded,
                        color: colors.onPrimary,
                      ),
                      label: Text(
                        '2× 快进中',
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static final _sideStyle = IconButton.styleFrom(
    backgroundColor: Colors.black45,
    foregroundColor: Colors.white,
    iconSize: 22,
  );

  Widget transport(bool show) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<Duration?>(
          valueListenable: preview,
          builder: (context, position, _) => _Timeline(
            player: player,
            visible: show,
            preview: position,
            onPreview: preview.show,
            onSeek: seek,
            onDrag: (dragging) {
              if (dragging) preview.show(null);
              setState(() => scrubbing = dragging);
              scheduleHide();
            },
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox.square(
                dimension: 48,
                child: IconButton(
                  tooltip: '用其他播放器打开',
                  color: Colors.white,
                  onPressed: widget.onExternal,
                  icon: const Icon(Icons.open_in_new_rounded, size: 22),
                ),
              ),
              jumpButton(-10),
              IconButton.filled(
                tooltip: player.state.playing ? '暂停' : '播放',
                onPressed: player.playOrPause,
                iconSize: 32,
                padding: const EdgeInsets.all(10),
                icon: Icon(
                  player.state.playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
              jumpButton(15),
              StreamBuilder<double>(
                stream: player.stream.rate,
                initialData: player.state.rate,
                builder: (context, snapshot) => MovieOptions<double>(
                  tooltip: '播放速度',
                  value: snapshot.requireData,
                  onSelected: player.setRate,
                  options: {
                    for (final rate in const [1.0, 1.5, 2.0, 3.0])
                      rate: rateLabel(rate),
                  },
                  child: SizedBox.square(
                    dimension: 48,
                    child: Center(
                      child: FittedBox(
                        child: Text(
                          rateLabel(snapshot.requireData),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: snapshot.data == 1
                                ? Colors.white
                                : Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  String rateLabel(double rate) =>
      '${rate.toStringAsFixed(rate == 1.5 ? 1 : 0)}×';

  Widget jumpButton(int seconds) => IconButton(
    tooltip: seconds < 0 ? '回退 ${-seconds} 秒' : '前进 $seconds 秒',
    color: Colors.white,
    onPressed: () => skip(seconds),
    icon: Stack(
      alignment: Alignment.center,
      children: [
        Transform.flip(
          flipX: seconds > 0,
          child: const Icon(Icons.replay_rounded, size: 32),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${seconds.abs()}',
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.player,
    required this.visible,
    required this.preview,
    required this.onPreview,
    required this.onSeek,
    required this.onDrag,
  });
  final Player player;
  final bool visible;
  final Duration? preview;
  final ValueChanged<Duration> onPreview, onSeek;
  final ValueChanged<bool> onDrag;

  String timestamp(Duration time) {
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = time.inHours == 0 ? '' : '${time.inHours}:';
    return '$hours${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Duration>(
      stream: player.stream.duration,
      initialData: player.state.duration,
      builder: (_, length) => StreamBuilder<Duration>(
        stream: visible ? player.stream.position : null,
        builder: (context, _) {
          final total = length.requireData.inMilliseconds.toDouble();
          final position = preview ?? player.state.position;
          final value = position.inMilliseconds.toDouble().clamp(0.0, total);
          return DefaultTextStyle(
            style: Theme.of(context).textTheme.bodySmall!.copyWith(
              color: Colors.white,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            child: Row(
              children: [
                Text(timestamp(Duration(milliseconds: value.round()))),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      inactiveTrackColor: Colors.white38,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                    ),
                    child: Slider(
                      value: value,
                      max: total,
                      onChangeStart: (_) => onDrag(true),
                      onChanged: (v) =>
                          onPreview(Duration(milliseconds: v.round())),
                      onChangeEnd: (v) {
                        onSeek(Duration(milliseconds: v.round()));
                        onDrag(false);
                      },
                    ),
                  ),
                ),
                Text(timestamp(length.requireData)),
              ],
            ),
          );
        },
      ),
    );
  }
}
