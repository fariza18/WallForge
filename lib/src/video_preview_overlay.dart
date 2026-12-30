import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'wallpaper_crop.dart';

class VideoPreviewOverlay extends StatelessWidget {
  const VideoPreviewOverlay({
    super.key,
    required this.padding,
    required this.axis,
    required this.rotation,
    required this.showControls,
    required this.onClose,
    this.onRotationChanged,
    this.onApply,
  });

  final EdgeInsets padding;
  final WallpaperCropAxis axis;
  final int rotation;
  final bool showControls;
  final VoidCallback onClose;
  final ValueChanged<int>? onRotationChanged;
  final VoidCallback? onApply;

  static const _shadow = [
    Shadow(color: Color(0xAA000000), blurRadius: 4, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !showControls,
    child: AnimatedOpacity(
      opacity: showControls ? 1 : 0,
      duration: const Duration(milliseconds: 160),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          padding.left + 14,
          padding.top + 10,
          padding.right + 14,
          padding.bottom + 14,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (axis != WallpaperCropAxis.none)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x6614161B),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: const Color(0x33FFFFFF),
                      width: 0.7,
                    ),
                  ),
                  child: Text(
                    axis == WallpaperCropAxis.horizontal
                        ? '左右拖动画面调整位置'
                        : '上下拖动画面调整位置',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      shadows: _shadow,
                    ),
                  ),
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0x7814161B),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: const Color(0x38FFFFFF),
                    width: 0.9,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _CapsuleButton(
                      label: '‹ 返回',
                      onTap: onClose,
                      shadows: _shadow,
                    ),
                    if (onRotationChanged != null) ...[
                      const SizedBox(width: 2),
                      _RotateButton(
                        rotation: rotation,
                        showControls: showControls,
                        onRotationChanged: onRotationChanged!,
                        shadows: _shadow,
                      ),
                    ],
                    const SizedBox(width: 4),
                    SizedBox(
                      height: 38,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFC6FF66)
                              .withValues(alpha: 0.94),
                          foregroundColor: const Color(0xFF18200D),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          minimumSize: const Size(0, 38),
                          tapTargetSize: MaterialTapTargetSize.padded,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        onPressed: onApply,
                        child: const Text(
                          '应用壁纸',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CapsuleButton extends StatelessWidget {
  const _CapsuleButton({
    required this.label,
    required this.onTap,
    required this.shadows,
  });

  final String label;
  final VoidCallback onTap;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(99),
    child: InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40, minWidth: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                shadows: shadows,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _RotateButton extends StatefulWidget {
  const _RotateButton({
    required this.rotation,
    required this.showControls,
    required this.onRotationChanged,
    required this.shadows,
  });

  final int rotation;
  final bool showControls;
  final ValueChanged<int> onRotationChanged;
  final List<Shadow> shadows;

  @override
  State<_RotateButton> createState() => _RotateButtonState();
}

class _RotateButtonState extends State<_RotateButton> {
  static const _dragSlop = 10.0;
  static const _deadZone = 24.0;
  static const _joystickRadius = 52.0;
  static const _knobMaxTravel = 28.0;
  static const _safeMargin = 72.0;

  OverlayEntry? _compassEntry;
  int? _activePointer;
  Offset? _downGlobal;
  Offset _dragDelta = Offset.zero;
  int? _hoveredRotation;
  bool _dragging = false;

  int? _targetRotation(Offset delta) {
    if (delta.distance < _deadZone) return null;
    if (delta.dx.abs() >= delta.dy.abs()) {
      return delta.dx > 0 ? 270 : 90;
    }
    return delta.dy < 0 ? 180 : 0;
  }

  void _showCompass(Offset globalPosition) {
    _removeCompass();
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(
      builder: (overlayContext) {
        final screen = MediaQuery.sizeOf(overlayContext);
        final safe = MediaQuery.paddingOf(overlayContext);
        final minX = safe.left + _safeMargin;
        final maxX = screen.width - safe.right - _safeMargin;
        final minY = safe.top + _safeMargin;
        final maxY = screen.height - safe.bottom - _safeMargin;
        final center = Offset(
          minX <= maxX ? globalPosition.dx.clamp(minX, maxX) : screen.width / 2,
          minY <= maxY
              ? globalPosition.dy.clamp(minY, maxY)
              : screen.height / 2,
        );
        return IgnorePointer(
          child: Stack(
            children: [
              Positioned(
                left: center.dx - _safeMargin,
                top: center.dy - _safeMargin,
                width: _safeMargin * 2,
                height: _safeMargin * 2,
                child: _DirectionJoystick(
                  key: const ValueKey('rotation-joystick'),
                  radius: _joystickRadius,
                  knobOffset: _clampedKnobOffset(_dragDelta),
                  activeRotation: _hoveredRotation,
                ),
              ),
            ],
          ),
        );
      },
    );
    _compassEntry = entry;
    overlay.insert(entry);
  }

  Offset _clampedKnobOffset(Offset delta) {
    final dist = delta.distance;
    if (dist <= 0.001) return Offset.zero;
    final clamped = math.min(dist, _knobMaxTravel);
    return Offset(delta.dx / dist * clamped, delta.dy / dist * clamped);
  }

  void _removeCompass() {
    _compassEntry?.remove();
    _compassEntry = null;
  }

  void _finishPointer({required bool commit}) {
    final wasDragging = _dragging;
    final target = commit && wasDragging ? _hoveredRotation : null;
    _removeCompass();
    _activePointer = null;
    _downGlobal = null;
    _dragDelta = Offset.zero;
    _hoveredRotation = null;
    if (mounted && wasDragging) setState(() => _dragging = false);
    if (commit) {
      if (!wasDragging) {
        widget.onRotationChanged((widget.rotation + 90) % 360);
      } else if (target != null) {
        widget.onRotationChanged(target);
      }
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    _downGlobal = event.position;
    _dragDelta = Offset.zero;
    _hoveredRotation = null;
    _dragging = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer) return;
    final start = _downGlobal;
    if (start == null) return;
    final delta = event.position - start;
    if (!_dragging) {
      if (delta.distance < _dragSlop) return;
      HapticFeedback.selectionClick();
      setState(() => _dragging = true);
      _showCompass(start);
    }
    _dragDelta = delta;
    final next = _targetRotation(delta);
    if (next != _hoveredRotation) {
      _hoveredRotation = next;
      if (next != null) HapticFeedback.selectionClick();
    }
    _compassEntry?.markNeedsBuild();
  }

  @override
  void didUpdateWidget(covariant _RotateButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showControls &&
        !widget.showControls &&
        _activePointer != null) {
      _finishPointer(commit: false);
    }
  }

  @override
  void dispose() {
    _removeCompass();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '旋转',
    onTap: () => widget.onRotationChanged((widget.rotation + 90) % 360),
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (event) {
        if (event.pointer != _activePointer) return;
        var commit = true;
        if (!_dragging) {
          final box = context.findRenderObject() as RenderBox?;
          if (box != null &&
              !box.paintBounds.contains(box.globalToLocal(event.position))) {
            commit = false;
          }
        }
        _finishPointer(commit: commit);
      },
      onPointerCancel: (event) {
        if (event.pointer == _activePointer) _finishPointer(commit: false);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Match single-axis 1x touch slop so child wins arena over outer video crop drag recognizers.
        onTap: () {},
        onHorizontalDragStart: (_) {},
        onHorizontalDragUpdate: (_) {},
        onHorizontalDragEnd: (_) {},
        onVerticalDragStart: (_) {},
        onVerticalDragUpdate: (_) {},
        onVerticalDragEnd: (_) {},
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _dragging ? const Color(0x33FFFFFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                child: Text(
                  '旋转',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    shadows: widget.shadows,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DirectionJoystick extends StatelessWidget {
  const _DirectionJoystick({
    super.key,
    required this.radius,
    required this.knobOffset,
    required this.activeRotation,
  });

  final double radius;
  final Offset knobOffset;
  final int? activeRotation;

  // Always rendered over dark fullscreen video/HUD, so keep high-contrast brand accent.
  static const _accent = Color(0xFFC6FF66);
  static const _onAccent = Color(0xFF18200D);

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: CustomPaint(
      painter: _JoystickPainter(
        radius: radius,
        knobOffset: knobOffset,
        activeRotation: activeRotation,
        accent: _accent,
        onAccent: _onAccent,
      ),
    ),
  );
}

class _JoystickPainter extends CustomPainter {
  const _JoystickPainter({
    required this.radius,
    required this.knobOffset,
    required this.activeRotation,
    required this.accent,
    required this.onAccent,
  });

  final double radius;
  final Offset knobOffset;
  final int? activeRotation;
  final Color accent;
  final Color onAccent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Outer translucent disc
    final basePaint = Paint()..color = const Color(0xCC14161B);
    canvas.drawCircle(center, radius, basePaint);

    // Active directional sector highlight
    if (activeRotation != null) {
      final startAngle = switch (activeRotation) {
        180 => -3 * math.pi / 4, // up
        270 => -math.pi / 4, // right
        0 => math.pi / 4, // down
        90 => 3 * math.pi / 4, // left
        _ => 0.0,
      };
      final sectorPaint = Paint()..color = accent.withValues(alpha: 0.28);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius - 2),
        startAngle,
        math.pi / 2,
        true,
        sectorPaint,
      );
    }

    // Outer ring border
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = activeRotation != null
          ? accent.withValues(alpha: 0.85)
          : const Color(0x55FFFFFF);
    canvas.drawCircle(center, radius, ringPaint);

    // Subtle inner dead-zone ring
    final innerRing = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = const Color(0x28FFFFFF);
    canvas.drawCircle(center, 22, innerRing);

    // Cardinal direction labels
    const labels = [
      ('上', 180, Offset(0, -1)),
      ('下', 0, Offset(0, 1)),
      ('左', 90, Offset(-1, 0)),
      ('右', 270, Offset(1, 0)),
    ];
    final labelRadius = radius - 14;
    for (final (text, angle, dir) in labels) {
      final selected = activeRotation == angle;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: selected ? 13 : 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? accent : const Color(0xB8FFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pos =
          center +
          Offset(dir.dx * labelRadius, dir.dy * labelRadius) -
          Offset(tp.width / 2, tp.height / 2);
      tp.paint(canvas, pos);
    }

    // Joystick stick line
    final knobCenter = center + knobOffset;
    if (knobOffset.distance > 2) {
      final stemPaint = Paint()
        ..color = (activeRotation != null ? accent : Colors.white).withValues(
          alpha: 0.45,
        )
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(center, knobCenter, stemPaint);
    }

    // Thumbstick knob with shadow & specular ring
    canvas.drawCircle(
      knobCenter + const Offset(0, 2),
      15,
      Paint()..color = const Color(0x55000000),
    );
    canvas.drawCircle(
      knobCenter,
      15,
      Paint()
        ..color = activeRotation != null ? accent : const Color(0xE8F2F4F8),
    );
    canvas.drawCircle(
      knobCenter,
      15,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = activeRotation != null
            ? onAccent.withValues(alpha: 0.35)
            : Colors.white,
    );
    canvas.drawCircle(
      knobCenter,
      5.5,
      Paint()
        ..color = activeRotation != null
            ? onAccent.withValues(alpha: 0.32)
            : const Color(0x3314161B),
    );
  }

  @override
  bool shouldRepaint(covariant _JoystickPainter old) =>
      old.radius != radius ||
      old.knobOffset != knobOffset ||
      old.activeRotation != activeRotation ||
      old.accent != accent ||
      old.onAccent != onAccent;
}
