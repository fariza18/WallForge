import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

const double floatingDockBottom = 24;

class LibraryFloatingDock extends StatelessWidget {
  const LibraryFloatingDock({
    super.key,
    required this.filter,
    required this.position,
    required this.deleting,
    required this.onChanged,
  });

  final String filter;
  final double position;
  final bool deleting;
  final ValueChanged<String> onChanged;

  static const _tabs = [
    ('video', '视频', Icons.play_circle_outline_rounded),
    ('scene', '场景', Icons.view_in_ar_rounded),
    ('web', '网页', Icons.public_rounded),
  ];

  static const double barHeight = 45;
  static const double barTop = 18;
  static const double totalHeight = barTop + barHeight;
  static const double orbSize = 28;
  static const double orbTop = 0;
  static const double notchGap = 3.5;
  static const double notchFillet = 6.5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final clampedPos = position.clamp(0.0, (_tabs.length - 1).toDouble());
    final activeIndex = clampedPos.round();
    final activeTab = _tabs[activeIndex];

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: deleting ? 0.45 : 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 308.0;
          final width = math.min(maxWidth, 308.0);
          final sideInset = math.min(18.0, width * 0.06);
          final slotWidth = math.max(0.0, width - sideInset * 2) / _tabs.length;
          final notchCenterX = sideInset + slotWidth * (clampedPos + 0.5);
          final orbDiameter = math.min(
            orbSize,
            math.max(20.0, math.min(width, slotWidth - 6.0)),
          );
          final orbLeft = (notchCenterX - orbDiameter / 2)
              .clamp(0.0, math.max(0.0, width - orbDiameter))
              .toDouble();
          final effectiveCenterX = orbLeft + orbDiameter / 2;
          const cornerRadius = barHeight / 2;
          final orbCenterY = orbTop + orbDiameter / 2 - barTop;
          final transit = (clampedPos - clampedPos.round()).abs() * 2;
          final orbLift = math.sin(transit * math.pi / 2) * 1.6;

          return SizedBox(
            width: width,
            height: totalHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 毛玻璃浮岛底栏（浅弧同心凹槽仅承接圆球底部约 1/3）
                Positioned(
                  left: 0,
                  right: 0,
                  top: barTop,
                  height: barHeight,
                  child: NotchedGlassBar(
                    notchCenterX: effectiveCenterX,
                    cornerRadius: cornerRadius,
                    pillWidth: orbDiameter,
                    pillHeight: orbDiameter,
                    pillCenterY: orbCenterY,
                    notchGap: notchGap,
                    filletRadius: notchFillet,
                    child: const SizedBox.expand(),
                  ),
                ),
                // 全高度无水波纹触摸槽位（未选中项图文同行，选中项凹槽下方留分类名）
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: sideInset),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < _tabs.length; i++)
                          Expanded(
                            child: _DockSlot(
                              key: ValueKey('library-dock-${_tabs[i].$1}'),
                              label: _tabs[i].$2,
                              icon: _tabs[i].$3,
                              closeness: (1.0 - (clampedPos - i).abs()).clamp(
                                0.0,
                                1.0,
                              ),
                              selected: filter == _tabs[i].$1,
                              onTap: deleting
                                  ? null
                                  : () => onChanged(_tabs[i].$1),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // 上浮纯圆形图标球（仅显示当前分类图标，浅悬于凹槽正上方）
                Positioned(
                  left: orbLeft,
                  top: orbTop - orbLift,
                  width: orbDiameter,
                  height: orbDiameter,
                  child: IgnorePointer(
                    child: FloatingDockOrb(
                      dark: dark,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) => ScaleTransition(
                          scale: Tween<double>(
                            begin: 0.80,
                            end: 1.0,
                          ).animate(animation),
                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        ),
                        child: Icon(
                          activeTab.$3,
                          key: ValueKey(activeIndex),
                          size: 16,
                          color: scheme.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DockSlot extends StatelessWidget {
  const _DockSlot({
    super.key,
    required this.label,
    required this.icon,
    required this.closeness,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final double closeness;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inlineOpacity = (1.0 - closeness * 1.6).clamp(0.0, 1.0);
    final bottomLabelOpacity = ((closeness - 0.35) / 0.65).clamp(0.0, 1.0);
    return Semantics(
      excludeSemantics: true,
      button: onTap != null,
      selected: selected,
      label: label,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(top: LibraryFloatingDock.barTop),
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Opacity(
                    opacity: inlineOpacity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 14.5,
                            color: scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            label,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.1,
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 3,
                right: 3,
                top: 15,
                bottom: 3,
                child: Opacity(
                  opacity: bottomLabelOpacity,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ),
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

class FloatingDockOrb extends StatelessWidget {
  const FloatingDockOrb({super.key, required this.dark, required this.child});

  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? [
                  Color.lerp(scheme.primary, Colors.white, 0.22)!,
                  scheme.primary,
                ]
              : [
                  Color.lerp(scheme.primary, Colors.white, 0.14)!,
                  scheme.primary,
                ],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.24 : 0.13),
            blurRadius: 4,
            offset: const Offset(0, 1.5),
          ),
        ],
      ),
      child: ClipOval(child: Center(child: child)),
    );
  }
}

class NotchedGlassBar extends StatelessWidget {
  const NotchedGlassBar({
    super.key,
    required this.notchCenterX,
    required this.cornerRadius,
    required this.pillWidth,
    required this.pillHeight,
    required this.pillCenterY,
    this.notchGap = LibraryFloatingDock.notchGap,
    this.filletRadius = LibraryFloatingDock.notchFillet,
    required this.child,
  });

  final double notchCenterX;
  final double cornerRadius;
  final double pillWidth;
  final double pillHeight;
  final double pillCenterY;
  final double notchGap;
  final double filletRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topColor = scheme.surface.withValues(alpha: dark ? 0.86 : 0.92);
    final bottomColor = scheme.surface.withValues(alpha: dark ? 0.91 : 0.87);
    final borderColor = dark
        ? Colors.white.withValues(alpha: 0.14)
        : scheme.outlineVariant.withValues(alpha: 0.82);

    final spec = _NotchedDockSpec(
      notchCenterX: notchCenterX,
      cornerRadius: cornerRadius,
      pillWidth: pillWidth,
      pillHeight: pillHeight,
      pillCenterY: pillCenterY,
      notchGap: notchGap,
      filletRadius: filletRadius,
    );

    return CustomPaint(
      painter: _NotchedDockShadowPainter(
        spec: spec,
        shadowColor: Colors.black.withValues(alpha: dark ? 0.24 : 0.08),
      ),
      child: ClipPath(
        clipper: _NotchedDockClipper(spec),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: CustomPaint(
            painter: _NotchedDockSurfacePainter(
              spec: spec,
              topColor: topColor,
              bottomColor: bottomColor,
              borderColor: borderColor,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _NotchedDockSpec {
  _NotchedDockSpec({
    required this.notchCenterX,
    required this.cornerRadius,
    required this.pillWidth,
    required this.pillHeight,
    required this.pillCenterY,
    required this.notchGap,
    required this.filletRadius,
  });

  final double notchCenterX;
  final double cornerRadius;
  final double pillWidth;
  final double pillHeight;
  final double pillCenterY;
  final double notchGap;
  final double filletRadius;

  Size? _size;
  late Path _path;

  Path build(Size size) {
    if (_size != size) {
      _path = buildNotchedDockPath(
        size: size,
        notchCenterX: notchCenterX,
        cornerRadius: cornerRadius,
        pillWidth: pillWidth,
        pillHeight: pillHeight,
        pillCenterY: pillCenterY,
        notchGap: notchGap,
        filletRadius: filletRadius,
      );
      _size = size;
    }
    return _path;
  }

  @override
  bool operator ==(Object other) =>
      other is _NotchedDockSpec &&
      other.notchCenterX == notchCenterX &&
      other.cornerRadius == cornerRadius &&
      other.pillWidth == pillWidth &&
      other.pillHeight == pillHeight &&
      other.pillCenterY == pillCenterY &&
      other.notchGap == notchGap &&
      other.filletRadius == filletRadius;

  @override
  int get hashCode => Object.hash(
    notchCenterX,
    cornerRadius,
    pillWidth,
    pillHeight,
    pillCenterY,
    notchGap,
    filletRadius,
  );
}

Path buildNotchedDockPath({
  required Size size,
  required double notchCenterX,
  required double cornerRadius,
  required double pillWidth,
  required double pillHeight,
  required double pillCenterY,
  required double notchGap,
  required double filletRadius,
}) {
  final w = size.width;
  final h = size.height;
  if (w <= 0 || h <= 0) return Path();
  final r = math.min(h / 2, math.min(w / 2, cornerRadius));
  Path plain() => Path()
    ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(r)));

  final pillR = pillHeight / 2;
  final maxDepth = h - 4.0;
  final rawDepth = pillCenterY + pillR + notchGap;
  if (maxDepth <= 4.0 || rawDepth <= 1.0) return plain();

  final depth = math.min(rawDepth, maxDepth);
  final arcR = depth - pillCenterY;
  if (arcR < 4.0) return plain();
  final maxHalfSpan = math.min(notchCenterX - r, w - r - notchCenterX) - 0.5;
  if (maxHalfSpan <= 8.0) return plain();

  var flatHalf = math.max(0.0, pillWidth / 2 - pillR);
  var fillet = math.max(2.0, filletRadius);

  double computeDx(double f) {
    final sum = arcR + f;
    final dy = f - pillCenterY;
    final sq = sum * sum - dy * dy;
    return sq > 0 ? math.sqrt(sq) : 0.0;
  }

  var dx = computeDx(fillet);
  if (flatHalf + dx > maxHalfSpan) {
    // 优先解析缩小过渡圆角半径以保住胶囊同心间隙，触底后再收窄平底半宽
    final targetDx = maxHalfSpan - flatHalf;
    if (targetDx > 0 && depth > 0) {
      final solvedFillet =
          (targetDx * targetDx + pillCenterY * pillCenterY - arcR * arcR) /
          (2 * depth);
      fillet = solvedFillet.clamp(2.0, fillet);
      dx = computeDx(fillet);
    } else {
      fillet = 2.0;
      dx = computeDx(fillet);
    }
    if (flatHalf + dx > maxHalfSpan) {
      flatHalf = math.max(0.0, maxHalfSpan - dx);
    }
  }
  if (dx <= 0 || flatHalf + dx > maxHalfSpan + 0.01) return plain();

  final leftFlat = notchCenterX - flatHalf;
  final rightFlat = notchCenterX + flatHalf;
  final leftStart = leftFlat - dx;
  final rightEnd = rightFlat + dx;
  final ratio = arcR / (arcR + fillet);
  final txOffset = dx * ratio;
  final txL = leftFlat - txOffset;
  final txR = rightFlat + txOffset;
  final ty = pillCenterY + (fillet - pillCenterY) * ratio;

  final path = Path()
    ..moveTo(r, 0)
    ..lineTo(leftStart, 0)
    ..arcToPoint(Offset(txL, ty), radius: Radius.circular(fillet), clockwise: true)
    ..arcToPoint(Offset(leftFlat, depth), radius: Radius.circular(arcR), clockwise: false);
  if (flatHalf > 0.01) path.lineTo(rightFlat, depth);
  path
    ..arcToPoint(Offset(txR, ty), radius: Radius.circular(arcR), clockwise: false)
    ..arcToPoint(Offset(rightEnd, 0), radius: Radius.circular(fillet), clockwise: true)
    ..lineTo(w - r, 0)
    ..arcToPoint(Offset(w, r), radius: Radius.circular(r))
    ..lineTo(w, h - r)
    ..arcToPoint(Offset(w - r, h), radius: Radius.circular(r))
    ..lineTo(r, h)
    ..arcToPoint(Offset(0, h - r), radius: Radius.circular(r))
    ..lineTo(0, r)
    ..arcToPoint(Offset(r, 0), radius: Radius.circular(r))
    ..close();
  return path;
}

class _NotchedDockClipper extends CustomClipper<Path> {
  const _NotchedDockClipper(this.spec);
  final _NotchedDockSpec spec;
  @override
  Path getClip(Size size) => spec.build(size);
  @override
  bool shouldReclip(covariant _NotchedDockClipper old) => old.spec != spec;
}

class _NotchedDockShadowPainter extends CustomPainter {
  const _NotchedDockShadowPainter({
    required this.spec,
    required this.shadowColor,
  });
  final _NotchedDockSpec spec;
  final Color shadowColor;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = shadowColor
      ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 4.0);
    canvas.drawPath(spec.build(size), paint);
  }

  @override
  bool shouldRepaint(covariant _NotchedDockShadowPainter old) =>
      old.spec != spec || old.shadowColor != shadowColor;
}

class _NotchedDockSurfacePainter extends CustomPainter {
  const _NotchedDockSurfacePainter({
    required this.spec,
    required this.topColor,
    required this.bottomColor,
    required this.borderColor,
  });

  final _NotchedDockSpec spec;
  final Color topColor;
  final Color bottomColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = spec.build(size);
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, bottomColor],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, fill);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = borderColor;
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _NotchedDockSurfacePainter oldDelegate) =>
      oldDelegate.spec != spec ||
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor ||
      oldDelegate.borderColor != borderColor;
}
