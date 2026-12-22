import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/app_log.dart';
import 'services/bridge.dart';

class MovieGestures extends StatefulWidget {
  const MovieGestures({
    super.key,
    required this.locked,
    required this.onTap,
    required this.onDoubleTap,
    required this.startHold,
    required this.stopHold,
  });

  final bool locked;
  final VoidCallback onTap, onDoubleTap, startHold, stopHold;

  @override
  State<MovieGestures> createState() => _MovieGesturesState();
}

class _MovieGesturesState extends State<MovieGestures> {
  Timer? hide;
  int gesture = 0;
  bool light = false;
  double? start, level;
  double movement = 0;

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
      gesture++;
      setState(() => level = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return GestureDetector(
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
      child: level == null
          ? null
          : Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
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
            ),
    );
  }
}
