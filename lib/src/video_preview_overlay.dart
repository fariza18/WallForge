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
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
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
                            backgroundColor: colors.primary.withValues(
                              alpha: 0.92,
                            ),
                            foregroundColor: colors.onPrimary,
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
  static const _deadZone = 32.0;
  static const _compassRadius = 46.0;
  static const _safeMargin = 70.0;

  OverlayEntry? _compassEntry;
  Offset? _dragStartGlobal;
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
    final colors = Theme.of(context).colorScheme;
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
                child: _DirectionCompass(
                  radius: _compassRadius,
                  activeRotation: _hoveredRotation,
                  colors: colors,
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

  void _removeCompass() {
    _compassEntry?.remove();
    _compassEntry = null;
  }

  void _finishLongPress({required bool commit}) {
    final target = commit ? _hoveredRotation : null;
    _removeCompass();
    _dragStartGlobal = null;
    _hoveredRotation = null;
    if (mounted) setState(() => _dragging = false);
    if (target != null) widget.onRotationChanged(target);
  }

  @override
  void didUpdateWidget(covariant _RotateButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showControls && !widget.showControls && _dragging) {
      _finishLongPress(commit: false);
    }
  }

  @override
  void dispose() {
    _removeCompass();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => widget.onRotationChanged((widget.rotation + 90) % 360),
    onLongPressStart: (details) {
      _dragStartGlobal = details.globalPosition;
      _hoveredRotation = null;
      setState(() => _dragging = true);
      _showCompass(details.globalPosition);
    },
    onLongPressMoveUpdate: (details) {
      final start = _dragStartGlobal;
      if (start == null) return;
      final next = _targetRotation(details.globalPosition - start);
      if (next == _hoveredRotation) return;
      _hoveredRotation = next;
      _compassEntry?.markNeedsBuild();
    },
    onLongPressEnd: (_) => _finishLongPress(commit: true),
    onLongPressCancel: () => _finishLongPress(commit: false),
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
  );
}

class _DirectionCompass extends StatelessWidget {
  const _DirectionCompass({
    required this.radius,
    required this.activeRotation,
    required this.colors,
  });

  final double radius;
  final int? activeRotation;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    const badgeSize = 36.0;
    const half = badgeSize / 2;
    final center = Offset(
      _RotateButtonState._safeMargin,
      _RotateButtonState._safeMargin,
    );
    Widget badge(String label, int angle, Offset offset) {
      final selected = activeRotation == angle;
      return Positioned(
        left: center.dx + offset.dx - half,
        top: center.dy + offset.dy - half,
        width: badgeSize,
        height: badgeSize,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? colors.primaryContainer.withValues(alpha: 0.96)
                : const Color(0xCC14161B),
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? colors.primary : const Color(0x55FFFFFF),
              width: 1,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected ? colors.onPrimaryContainer : Colors.white,
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          Positioned(
            left: center.dx - 16,
            top: center.dy - 16,
            width: 32,
            height: 32,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x8814161B),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x44FFFFFF)),
              ),
            ),
          ),
          badge('上', 180, Offset(0, -radius)),
          badge('下', 0, Offset(0, radius)),
          badge('左', 90, Offset(-radius, 0)),
          badge('右', 270, Offset(radius, 0)),
        ],
      ),
    );
  }
}
