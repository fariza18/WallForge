import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum _RefreshPhase { idle, pulling, armed, refreshing, done }

class LightCurtainRefresh extends StatefulWidget {
  const LightCurtainRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.topInset = 0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;
  final double topInset;

  @override
  State<LightCurtainRefresh> createState() => _LightCurtainRefreshState();
}

class _LightCurtainRefreshState extends State<LightCurtainRefresh>
    with TickerProviderStateMixin {
  static const double _triggerExtent = 52;
  static const double _maxExtent = 74;
  static const double _settledExtent = 48;

  _RefreshPhase _phase = _RefreshPhase.idle;
  double _rawPull = 0;
  double _extent = 0;
  bool _dragging = false;
  Timer? _doneTimer;

  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  double _settleFrom = 0;
  double _settleTo = 0;
  int _settleToken = 0;

  @override
  void initState() {
    super.initState();
    _settle.addListener(_onSettleTick);
  }

  @override
  void dispose() {
    _doneTimer?.cancel();
    _settle.removeListener(_onSettleTick);
    _settle.dispose();
    _wave.dispose();
    super.dispose();
  }

  void _onSettleTick() {
    final t = Curves.easeOutCubic.transform(_settle.value);
    setState(() {
      _extent = _settleFrom + (_settleTo - _settleFrom) * t;
    });
  }

  void _animateExtentTo(double target, {VoidCallback? onComplete}) {
    final token = ++_settleToken;
    _settle.stop();
    _settleFrom = _extent;
    _settleTo = target;
    _settle.forward(from: 0).whenComplete(() {
      if (mounted && token == _settleToken && _settle.isCompleted) {
        onComplete?.call();
      }
    });
  }

  double _dampedExtent(double raw) {
    if (raw <= 0) return 0;
    return _maxExtent * (1 - math.exp(-raw / 120));
  }

  double _inverseDampedExtent(double extent) {
    if (extent <= 0) return 0;
    final ratio = (extent / _maxExtent).clamp(0.0, 0.98);
    return (-120 * math.log(1 - ratio)).clamp(0.0, 420.0);
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (_phase == _RefreshPhase.refreshing || _phase == _RefreshPhase.done) {
      return false;
    }

    if (notification is ScrollStartNotification) {
      _dragging = notification.dragDetails != null;
      if (_dragging && _settle.isAnimating) {
        _settleToken++;
        _settle.stop();
        _rawPull = _inverseDampedExtent(_extent);
      }
    } else if (notification is OverscrollNotification) {
      if (notification.dragDetails != null &&
          notification.overscroll < 0 &&
          notification.metrics.pixels <= 0.5) {
        _dragging = true;
        _updatePull(_rawPull - notification.overscroll);
      } else if (_dragging &&
          _rawPull > 0 &&
          notification.dragDetails != null &&
          notification.overscroll > 0) {
        // 内容不足一屏时向上推回仅触发正向 Overscroll，需同步回缩取消。
        _updatePull(math.max(0, _rawPull - notification.overscroll * 1.4));
      }
    } else if (notification is ScrollUpdateNotification) {
      if (_dragging && _rawPull > 0 && notification.dragDetails != null) {
        final delta = notification.scrollDelta ?? 0;
        if (delta > 0) {
          _updatePull(math.max(0, _rawPull - delta * 1.4));
        }
      }
    } else if (notification is ScrollEndNotification) {
      if (_dragging || _extent > 0) {
        _dragging = false;
        _handleRelease();
      }
    }
    return false;
  }

  void _updatePull(double nextRaw) {
    final prevPhase = _phase;
    _rawPull = nextRaw.clamp(0.0, 420.0);
    final nextExtent = _dampedExtent(_rawPull);
    final nextPhase = nextExtent <= 0.5
        ? _RefreshPhase.idle
        : nextExtent >= _triggerExtent
        ? _RefreshPhase.armed
        : _RefreshPhase.pulling;
    if (nextPhase == _RefreshPhase.armed && prevPhase != _RefreshPhase.armed) {
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() {
      _extent = nextExtent;
      _phase = nextPhase;
    });
  }

  void _handleRelease() {
    if (_phase == _RefreshPhase.armed) {
      unawaited(_startRefresh());
      return;
    }
    _rawPull = 0;
    if (_extent > 0) {
      _animateExtentTo(
        0,
        onComplete: () {
          if (_phase != _RefreshPhase.refreshing) {
            setState(() => _phase = _RefreshPhase.idle);
          }
        },
      );
    } else if (_phase != _RefreshPhase.idle) {
      setState(() => _phase = _RefreshPhase.idle);
    }
  }

  Future<void> _startRefresh() async {
    _doneTimer?.cancel();
    _rawPull = 0;
    setState(() => _phase = _RefreshPhase.refreshing);
    _wave.repeat();
    _animateExtentTo(_settledExtent);
    var succeeded = false;
    try {
      await widget.onRefresh();
      succeeded = true;
    } catch (_) {
      succeeded = false;
    } finally {
      if (mounted) {
        _wave.stop();
        if (succeeded) {
          setState(() => _phase = _RefreshPhase.done);
          _doneTimer = Timer(const Duration(milliseconds: 220), () {
            if (!mounted) return;
            _animateExtentTo(
              0,
              onComplete: () {
                setState(() => _phase = _RefreshPhase.idle);
              },
            );
          });
        } else {
          setState(() => _phase = _RefreshPhase.idle);
          _animateExtentTo(0);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_extent / _triggerExtent).clamp(0.0, 1.0);
    final visible = _extent > 0.5 || _phase == _RefreshPhase.refreshing;
    return NotificationListener<OverscrollIndicatorNotification>(
      onNotification: (notification) {
        if (notification.leading && notification.depth == 0) {
          notification.disallowIndicator();
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: Column(
          children: [
            if (visible)
              SizedBox(
                height: _extent,
                width: double.infinity,
                child: ClipRect(
                  child: Padding(
                    padding: EdgeInsets.only(top: widget.topInset),
                    child: Center(
                      child: AnimatedBuilder(
                        animation: _wave,
                        builder: (context, _) => _LightCurtainIndicator(
                          phase: _phase,
                          progress: progress,
                          wave: _wave.value,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(child: widget.child),
          ],
        ),
      ),
    );
  }
}

class _LightCurtainIndicator extends StatelessWidget {
  const _LightCurtainIndicator({
    required this.phase,
    required this.progress,
    required this.wave,
  });

  final _RefreshPhase phase;
  final double progress;
  final double wave;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label = switch (phase) {
      _RefreshPhase.pulling => '下拉刷新',
      _RefreshPhase.armed => '松手更新',
      _RefreshPhase.refreshing => '正在更新',
      _RefreshPhase.done => '已更新',
      _RefreshPhase.idle => '',
    };
    final opacity = phase == _RefreshPhase.pulling
        ? Curves.easeOut.transform(progress.clamp(0.15, 1.0))
        : 1.0;

    return Opacity(
      opacity: opacity,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: const Size(44, 16),
            painter: _LightCurtainDotsPainter(
              phase: phase,
              progress: progress,
              wave: wave,
              activeColor: colors.primary,
              idleColor: colors.onSurfaceVariant.withValues(alpha: 0.35),
            ),
          ),
          if (label.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: phase == _RefreshPhase.armed
                    ? FontWeight.w600
                    : FontWeight.w500,
                color: phase == _RefreshPhase.armed || phase == _RefreshPhase.done
                    ? colors.primary
                    : colors.onSurfaceVariant,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LightCurtainDotsPainter extends CustomPainter {
  const _LightCurtainDotsPainter({
    required this.phase,
    required this.progress,
    required this.wave,
    required this.activeColor,
    required this.idleColor,
  });

  final _RefreshPhase phase;
  final double progress;
  final double wave;
  final Color activeColor;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 5;
    final centerX = size.width / 2;
    final centerY = size.height / 2;
    final spread = phase == _RefreshPhase.pulling
        ? 4.0 + 5.0 * Curves.easeOutCubic.transform(progress)
        : 9.0;

    for (var i = 0; i < count; i++) {
      final offsetIndex = i - (count - 1) / 2;
      final x = centerX + offsetIndex * spread;
      double y = centerY;
      double radius = 2.4;
      Color color = idleColor;

      if (phase == _RefreshPhase.refreshing) {
        final angle = wave * math.pi * 2 - i * 0.62;
        final pulse = (math.sin(angle) + 1) / 2;
        y = centerY - math.sin(angle) * 2.2;
        radius = 2.1 + pulse * 1.15;
        color = Color.lerp(idleColor, activeColor, 0.25 + pulse * 0.75)!;
      } else if (phase == _RefreshPhase.armed || phase == _RefreshPhase.done) {
        radius = 2.8;
        color = activeColor;
      } else {
        // 随下拉进度由中心向两侧依次点亮，呼应“轻拉开光幕”的层次感
        final distFromCenter = offsetIndex.abs() / ((count - 1) / 2);
        final lit = ((progress - distFromCenter * 0.45) / 0.55).clamp(0.0, 1.0);
        radius = 1.9 + lit * 0.9;
        color = Color.lerp(idleColor, activeColor, lit)!;
      }

      canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _LightCurtainDotsPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.progress != progress ||
      oldDelegate.wave != wave ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.idleColor != idleColor;
}
