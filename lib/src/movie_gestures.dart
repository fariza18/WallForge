import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/app_log.dart';
import 'services/bridge.dart';

class MovieSeekPreview extends ValueNotifier<Duration?> {
  MovieSeekPreview() : super(null);

  StreamSubscription<Duration>? _position;
  Timer? _timeout;

  bool get dragging => value != null && _timeout == null;

  void show(Duration? target) {
    _stopWaiting();
    value = target;
  }

  void waitForPosition(Stream<Duration> positions, Duration target) {
    show(target);
    // seek 完成只代表命令已发送，旧进度可能还在回报。
    _position = positions.listen((position) {
      if ((position - target).abs() <= const Duration(milliseconds: 300)) {
        show(null);
      }
    });
    _timeout = Timer(const Duration(milliseconds: 800), () => show(null));
  }

  void _stopWaiting() {
    _position?.cancel();
    _position = null;
    _timeout?.cancel();
    _timeout = null;
  }

  @override
  void dispose() {
    _stopWaiting();
    super.dispose();
  }
}

class MovieGestures extends StatefulWidget {
  const MovieGestures({
    super.key,
    required this.locked,
    required this.onTap,
    required this.onDoubleTap,
    required this.startHold,
    required this.stopHold,
    this.position,
    this.duration,
    this.onSeekPreview,
    this.onSeek,
  });

  final bool locked;
  final VoidCallback onTap, onDoubleTap, startHold, stopHold;
  final Duration Function()? position;
  final Duration Function()? duration;
  final ValueChanged<Duration?>? onSeekPreview;
  final ValueChanged<Duration>? onSeek;

  @override
  State<MovieGestures> createState() => _MovieGesturesState();
}

class _MovieGesturesState extends State<MovieGestures> {
  Timer? hide;
  int gesture = 0;
  bool light = false;
  double? start, level;
  double movement = 0;

  bool seeking = false;
  final Set<int> _downPointers = <int>{};
  Duration? seekStart, seekTarget, seekTotal;
  double seekDx = 0;

  @override
  void dispose() {
    hide?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(MovieGestures oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.locked && !oldWidget.locked) {
      gesture++;
      hide?.cancel();
      start = level = null;
      seeking = false;
      _downPointers.clear();
      seekStart = seekTarget = seekTotal = null;
    }
  }

  Future<double?> change([double? value]) async {
    try {
      return await channel.invokeMethod<double>('movieLevel', {
        'light': light,
        'value': ?value,
      });
    } on PlatformException catch (e) {
      unawaited(logEvent(LogEvent.playback, error: e));
      return null;
    }
  }

  Future<void> begin(DragStartDetails details) async {
    final ticket = ++gesture;
    hide?.cancel();
    seeking = false;
    seekStart = seekTarget = seekTotal = null;
    light = details.localPosition.dx < context.size!.width / 2;
    movement = 0;
    start = null;
    setState(() => level = null);
    final initial = await change();
    if (!mounted || ticket != gesture || initial == null) return;
    start = initial;
    update(0);
  }

  Future<void> update(double dy) async {
    movement -= dy / (context.size!.height * .65);
    if (start == null || widget.locked) return;
    final value = (start! + movement).clamp(light ? .01 : 0.0, 1.0);
    if (value == level) return;
    setState(() => level = value);
    if (movement == 0 && dy == 0) return;
    final ticket = gesture;
    final actual = await change(value);
    if (mounted &&
        ticket == gesture &&
        level == value &&
        actual != null &&
        actual != value) {
      setState(() => level = actual);
    }
  }

  void end() {
    hide?.cancel();
    hide = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      gesture++;
      setState(() => level = null);
    });
  }

  void beginSeek(DragStartDetails details) {
    final total = widget.duration?.call();
    final rawCurrent = widget.position?.call();
    if (total == null || rawCurrent == null || total <= Duration.zero) return;
    final current = Duration(
      milliseconds: rawCurrent.inMilliseconds.clamp(0, total.inMilliseconds),
    );
    gesture++;
    hide?.cancel();
    start = level = null;
    seeking = true;
    seekDx = 0;
    seekTotal = total;
    seekStart = current;
    previewSeek(current);
  }

  void previewSeek(Duration target) {
    setState(() => seekTarget = target);
    widget.onSeekPreview?.call(target);
  }

  void updateSeek(double dx) {
    final total = seekTotal;
    final origin = seekStart;
    if (!seeking || total == null || origin == null || widget.locked) return;
    final width = context.size?.width ?? 0;
    if (width <= 0) return;
    final fullSwipeMs = math.min(total.inMilliseconds, 90000);
    if (fullSwipeMs <= 0) return;
    final minDx = -origin.inMilliseconds * width / fullSwipeMs;
    final maxDx =
        (total.inMilliseconds - origin.inMilliseconds) * width / fullSwipeMs;
    seekDx = (seekDx + dx).clamp(minDx, maxDx);
    final deltaMs = (seekDx / width * fullSwipeMs).round();
    final targetMs = (origin.inMilliseconds + deltaMs).clamp(
      0,
      total.inMilliseconds,
    );
    final next = Duration(milliseconds: targetMs);
    if (next != seekTarget) previewSeek(next);
  }

  void endSeek({required bool commit}) {
    if (!seeking) return;
    seeking = false;
    final target = seekTarget;
    final origin = seekStart;
    hide?.cancel();
    if (!commit) {
      widget.onSeekPreview?.call(null);
      setState(() {
        seekStart = null;
        seekTarget = null;
        seekTotal = null;
      });
      return;
    }
    if (target != null && origin != null && target != origin) {
      widget.onSeek?.call(target);
    } else {
      widget.onSeekPreview?.call(null);
    }
    hide = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      setState(() {
        seekStart = null;
        seekTarget = null;
        seekTotal = null;
      });
    });
  }

  String _timestamp(Duration time) {
    String two(int n) => n.toString().padLeft(2, '0');
    final hours = time.inHours == 0 ? '' : '${time.inHours}:';
    return '$hours${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final canSeek = !widget.locked && widget.onSeek != null;
    Widget? hud;
    if (seekTarget != null && seekTotal != null) {
      final deltaSec = seekStart == null
          ? 0
          : ((seekTarget!.inMilliseconds - seekStart!.inMilliseconds) / 1000)
                .round();
      final deltaText = deltaSec > 0
          ? '+${deltaSec}s'
          : deltaSec < 0
          ? '${deltaSec}s'
          : '0s';
      final progress = seekTotal!.inMilliseconds > 0
          ? (seekTarget!.inMilliseconds / seekTotal!.inMilliseconds).clamp(
              0.0,
              1.0,
            )
          : 0.0;
      hud = Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Icon(
                      deltaSec < 0
                          ? Icons.fast_rewind_rounded
                          : Icons.fast_forward_rounded,
                      color: colors.primary,
                      size: 20,
                    ),
                    Text(
                      '${_timestamp(seekTarget!)} / ${_timestamp(seekTotal!)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      deltaText,
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: 150,
                  child: LinearProgressIndicator(
                    value: progress,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: Colors.white24,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (level != null) {
      hud = Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                Icon(
                  light
                      ? Icons.brightness_6_rounded
                      : level == 0
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  color: colors.primary,
                  size: 20,
                ),
                SizedBox(
                  width: 90,
                  child: LinearProgressIndicator(
                    value: level,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: Colors.white24,
                  ),
                ),
                Text(
                  '${(level! * 100).round()}%',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _downPointers.add(event.pointer),
      onPointerUp: (event) => _downPointers.remove(event.pointer),
      onPointerCancel: (event) {
        if (_downPointers.remove(event.pointer) &&
            seeking &&
            _downPointers.isEmpty) {
          endSeek(commit: false);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onDoubleTap: widget.locked ? null : widget.onDoubleTap,
        onLongPress: widget.locked ? null : widget.startHold,
        onLongPressUp: widget.stopHold,
        onLongPressCancel: widget.stopHold,
        onVerticalDragStart: widget.locked ? null : begin,
        onVerticalDragUpdate: widget.locked ? null : (e) => update(e.delta.dy),
        onVerticalDragEnd: widget.locked ? null : (_) => end(),
        onVerticalDragCancel: widget.locked ? null : end,
        onHorizontalDragStart: canSeek ? beginSeek : null,
        onHorizontalDragUpdate: canSeek ? (e) => updateSeek(e.delta.dx) : null,
        onHorizontalDragEnd: canSeek ? (_) => endSeek(commit: true) : null,
        onHorizontalDragCancel: canSeek ? () => endSeek(commit: false) : null,
        child: hud,
      ),
    );
  }
}
