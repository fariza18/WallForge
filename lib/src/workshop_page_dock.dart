import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library_floating_dock.dart';

/// 边缘换窗算法（5 槽）：窗口内点击自由滑移圆球，触及左右边格时顺滑滚窗。
int computeEdgePageWindowStart(
  int targetPage,
  int currentWindowStart,
  int totalPages, {
  int windowSize = 5,
}) {
  final total = math.max(1, totalPages);
  final count = math.min(windowSize, total);
  final target = targetPage.clamp(1, total);
  if (total <= count) return 1;
  final maxStart = total - count + 1;
  final safeStart = currentWindowStart.clamp(1, maxStart);
  if (target < safeStart || target > safeStart + count - 1) {
    return (target - (count ~/ 2)).clamp(1, maxStart);
  }
  final idx = target - safeStart;
  if (idx == count - 1 && target < total) {
    return (target - 1).clamp(1, maxStart);
  }
  if (idx == 0 && target > 1) {
    return (target - (count - 2)).clamp(1, maxStart);
  }
  return safeStart;
}

class WorkshopPageDock extends StatefulWidget {
  const WorkshopPageDock({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.loading,
    required this.onPageSelected,
  });

  final int currentPage;
  final int totalPages;
  final bool loading;
  final ValueChanged<int> onPageSelected;

  static const int maxSlots = 5;
  static const double totalHeight = 44;
  static const double occupiedHeight = totalHeight + floatingDockBottom;
  static const double barHeight = 28;
  static const double barTop = totalHeight - barHeight;
  static const double orbSize = 26;
  static const double orbTop = 0;
  static const double notchGap = 3.5;
  static const double notchFillet = 6.0;

  @override
  State<WorkshopPageDock> createState() => _WorkshopPageDockState();
}

class _WorkshopPageDockState extends State<WorkshopPageDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 230),
  );

  late int _windowStart;
  double _fromWin = 1;
  double _toWin = 1;
  double _fromSlot = 0;
  double _toSlot = 0;
  double _fromWorldPage = 1;
  double _toWorldPage = 1;
  bool _winChanged = false;
  int _slideDir = 1;

  int get _safeTotal => math.max(1, widget.totalPages);
  int get _safeCurrent => widget.currentPage.clamp(1, _safeTotal);
  int get _slotCount => math.min(WorkshopPageDock.maxSlots, _safeTotal);

  @override
  void initState() {
    super.initState();
    _windowStart = computeEdgePageWindowStart(_safeCurrent, 1, _safeTotal);
    _syncSettled();
  }

  void _syncSettled() {
    _fromWin = _toWin = _windowStart.toDouble();
    _fromSlot = _toSlot = (_safeCurrent - _windowStart).toDouble();
    _fromWorldPage = _toWorldPage = _safeCurrent.toDouble();
    _winChanged = false;
  }

  ({double winFloat, double slotFloat, double lift}) _sampleFrame({
    int? currentPage,
    int? slotCount,
  }) {
    final activePage = currentPage ?? _safeCurrent;
    final maxSlot = math.max(0, (slotCount ?? _slotCount) - 1).toDouble();
    if (!_controller.isAnimating) {
      return (
        winFloat: _windowStart.toDouble(),
        slotFloat: (activePage - _windowStart).toDouble().clamp(0.0, maxSlot),
        lift: 0.0,
      );
    }
    final t = _controller.value;
    if (_winChanged) {
      final easeWin = Curves.easeInOutCubic.transform(t);
      final easePage = 1.0 - math.pow(1.0 - t, 3.6).toDouble();
      final winFloat = _fromWin + (_toWin - _fromWin) * easeWin;
      final worldPage =
          _fromWorldPage + (_toWorldPage - _fromWorldPage) * easePage;
      return (
        winFloat: winFloat,
        slotFloat: (worldPage - winFloat).clamp(0.0, maxSlot),
        lift: math.sin(t * math.pi) * 2.4,
      );
    }
    final ease = Curves.easeOutCubic.transform(t);
    return (
      winFloat: _toWin,
      slotFloat: (_fromSlot + (_toSlot - _fromSlot) * ease).clamp(0.0, maxSlot),
      lift: math.sin(t * math.pi) * 2.2,
    );
  }

  @override
  void didUpdateWidget(covariant WorkshopPageDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldTotal = math.max(1, oldWidget.totalPages);
    final oldCurrent = oldWidget.currentPage.clamp(1, oldTotal);
    final oldSlotCount = math.min(WorkshopPageDock.maxSlots, oldTotal);
    final nextTotal = _safeTotal;
    final nextCurrent = _safeCurrent;
    final nextSlotCount = _slotCount;

    final nextWin = computeEdgePageWindowStart(
      nextCurrent,
      _windowStart,
      nextTotal,
    );
    final nextSlot = (nextCurrent - nextWin).toDouble();
    if (nextCurrent == oldCurrent &&
        nextWin == _windowStart &&
        nextSlotCount == oldSlotCount) {
      return;
    }

    final sample = _sampleFrame(
      currentPage: oldCurrent,
      slotCount: oldSlotCount,
    );
    final curWin = sample.winFloat;
    final curSlot = sample.slotFloat;
    _slideDir = nextCurrent >= oldCurrent ? 1 : -1;
    _windowStart = nextWin;

    final slotLayoutChanged = nextSlotCount != oldSlotCount;
    final bigJump = (nextWin - curWin).abs() > 6;
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnim ||
        bigJump ||
        (slotLayoutChanged && nextCurrent == oldCurrent)) {
      _controller.stop();
      _syncSettled();
      return;
    }

    _winChanged = (nextWin - curWin).abs() > 0.001;
    _fromWin = curWin;
    _toWin = nextWin.toDouble();
    _fromSlot = curSlot;
    _toSlot = nextSlot;
    _fromWorldPage = curWin + curSlot;
    _toWorldPage = nextCurrent.toDouble();
    _controller.duration = Duration(milliseconds: _winChanged ? 340 : 230);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _showJumpDialog(BuildContext context) async {
    if (_safeTotal <= 1) return;
    final target = await showDialog<int>(
      context: context,
      builder: (_) =>
          _JumpPageDialog(currentPage: _safeCurrent, totalPages: _safeTotal),
    );
    if (!context.mounted) return;
    if (target != null && target != _safeCurrent) {
      widget.onPageSelected(target);
    }
  }

  static const double _orbTextSize = 11.5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final safeTotal = _safeTotal;
    final safeCurrent = _safeCurrent;
    final count = _slotCount;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 340.0;
          final width = math.min(maxWidth, 340.0);
          final sideInset = math.min(16.0, width * 0.05);
          final innerWidth = math.max(0.0, width - sideInset * 2);
          final slotWidth = innerWidth / count;
          final frame = _sampleFrame();
          final edgeCenterX = sideInset + slotWidth * 0.5;
          final cornerRadius = math.min(
            WorkshopPageDock.barHeight / 2,
            math.max(10.0, edgeCenterX * 0.42),
          );
          final notchGap = width < 260.0 ? 3.0 : WorkshopPageDock.notchGap;
          final edgeRoom = edgeCenterX - cornerRadius - 0.5;
          // 按首尾边槽可用余量联动收敛窄宽下的圆球直径，保证 5 槽边缘浅凹槽不退化消失
          final maxOrbByEdge = math.max(18.0, (edgeRoom - 2.0 - notchGap) * 2);
          final orbDiameter = math.min(
            WorkshopPageDock.orbSize,
            math.min(
              maxOrbByEdge,
              math.max(18.0, math.min(width, slotWidth - 6.0)),
            ),
          );
          final rawCenterX = sideInset + slotWidth * (frame.slotFloat + 0.5);
          final orbLeft = (rawCenterX - orbDiameter / 2)
              .clamp(0.0, math.max(0.0, width - orbDiameter))
              .toDouble();
          final effectiveCenterX = orbLeft + orbDiameter / 2;
          final orbCenterY =
              WorkshopPageDock.orbTop +
              orbDiameter / 2 -
              WorkshopPageDock.barTop;

          final minVisible = frame.winFloat.floor();
          final maxVisible = math.min(
            safeTotal,
            frame.winFloat.ceil() + count - 1,
          );

          return SizedBox(
            width: width,
            height: WorkshopPageDock.totalHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // 半透明毛玻璃底栏与浅弧纯圆同心凹槽
                Positioned(
                  left: 0,
                  right: 0,
                  top: WorkshopPageDock.barTop,
                  height: WorkshopPageDock.barHeight,
                  child: NotchedGlassBar(
                    notchCenterX: effectiveCenterX,
                    cornerRadius: cornerRadius,
                    pillWidth: orbDiameter,
                    pillHeight: orbDiameter,
                    pillCenterY: orbCenterY,
                    notchGap: notchGap,
                    filletRadius: WorkshopPageDock.notchFillet,
                    child: const SizedBox.expand(),
                  ),
                ),
                // 水平滚动页码卷轴（触边换窗时整体平顺滑过）
                Positioned(
                  left: sideInset,
                  right: sideInset,
                  top: WorkshopPageDock.barTop,
                  height: WorkshopPageDock.barHeight,
                  child: IgnorePointer(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        stops: [0.0, 0.04, 0.96, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black,
                          Colors.black,
                          Colors.transparent,
                        ],
                      ).createShader(bounds),
                      child: ClipRect(
                        child: Stack(
                          children: [
                            for (var p = minVisible; p <= maxVisible; p++)
                              _TrackPageNumber(
                                page: p,
                                slotPos: p - frame.winFloat,
                                orbSlotPos: frame.slotFloat,
                                slotWidth: slotWidth,
                                color: scheme.onSurfaceVariant,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // 44dp 热区跟随当前帧页码，滚窗期间不能提前跳到目标槽位。
                Positioned.fill(
                  left: sideInset,
                  right: sideInset,
                  child: Stack(
                    children: [
                      for (var p = minVisible; p <= maxVisible; p++)
                        Positioned(
                          key: ValueKey('page-slot-$p'),
                          left: (p - frame.winFloat) * slotWidth,
                          width: slotWidth,
                          top: 0,
                          bottom: 0,
                          child: _PageSlotHit(
                            page: p,
                            selected: p == safeCurrent,
                            onTap: p == safeCurrent
                                ? (safeTotal > 1
                                      ? () => _showJumpDialog(context)
                                      : null)
                                : () => widget.onPageSelected(p),
                          ),
                        ),
                    ],
                  ),
                ),
                // 球外细光环加载指示（沿圆球外缘的凹槽间隙正中旋转，不挤占球内页码空间）
                if (widget.loading)
                  Positioned(
                    left: orbLeft - notchGap / 2,
                    top: WorkshopPageDock.orbTop - frame.lift - notchGap / 2,
                    width: orbDiameter + notchGap,
                    height: orbDiameter + notchGap,
                    child: IgnorePointer(
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: scheme.primary.withValues(
                          alpha: dark ? 0.90 : 0.85,
                        ),
                      ),
                    ),
                  ),
                // 上浮纯圆形当前页球（统一字号，点击弹出跳页框）
                Positioned(
                  left: orbLeft,
                  top: WorkshopPageDock.orbTop - frame.lift,
                  width: orbDiameter,
                  height: orbDiameter,
                  child: Semantics(
                    button: safeTotal > 1,
                    selected: true,
                    label: safeTotal > 1
                        ? '当前第 $safeCurrent 页，点击跳转页码'
                        : '当前第 1 页',
                    child: Tooltip(
                      message: safeTotal > 1 ? '点击跳转页码' : '当前第 1 页',
                      child: GestureDetector(
                        key: const ValueKey('page-orb'),
                        onTap: safeTotal > 1
                            ? () => _showJumpDialog(context)
                            : null,
                        child: FloatingDockOrb(
                          dark: dark,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 1.5,
                            ),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              switchInCurve: Curves.easeOutCubic,
                              switchOutCurve: Curves.easeInCubic,
                              transitionBuilder: (child, animation) {
                                final isIncoming =
                                    child.key == ValueKey(safeCurrent);
                                final beginX = isIncoming
                                    ? _slideDir * 0.65
                                    : -_slideDir * 0.65;
                                return SlideTransition(
                                  position: Tween<Offset>(
                                    begin: Offset(beginX, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                                );
                              },
                              child: FittedBox(
                                key: ValueKey(safeCurrent),
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '$safeCurrent',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: _orbTextSize,
                                    height: 1.1,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onPrimary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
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

class _TrackPageNumber extends StatelessWidget {
  const _TrackPageNumber({
    required this.page,
    required this.slotPos,
    required this.orbSlotPos,
    required this.slotWidth,
    required this.color,
  });

  final int page;
  final double slotPos;
  final double orbSlotPos;
  final double slotWidth;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final closeness = (1.0 - (slotPos - orbSlotPos).abs()).clamp(0.0, 1.0);
    final opacity = (1.0 - closeness * 1.65).clamp(0.0, 1.0);
    return Positioned(
      left: slotPos * slotWidth,
      top: 0,
      bottom: 0,
      width: slotWidth,
      child: Opacity(
        opacity: opacity,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$page',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.0,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  color: color,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageSlotHit extends StatelessWidget {
  const _PageSlotHit({
    required this.page,
    required this.selected,
    required this.onTap,
  });

  final int page;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    excluding: selected,
    child: Semantics(
      excludeSemantics: true,
      button: onTap != null,
      selected: selected,
      label: '第 $page 页',
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: const SizedBox.expand(),
      ),
    ),
  );
}

class _JumpPageDialog extends StatefulWidget {
  const _JumpPageDialog({required this.currentPage, required this.totalPages});
  final int currentPage;
  final int totalPages;
  @override
  State<_JumpPageDialog> createState() => _JumpPageDialogState();
}

class _JumpPageDialogState extends State<_JumpPageDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: '${widget.currentPage}')
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: '${widget.currentPage}'.length,
        );
  String? _errorText;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _controller.text.trim();
    final parsed = int.tryParse(raw);
    if (raw.isEmpty || parsed == null || parsed < 1) {
      setState(() => _errorText = '请输入 1 - ${widget.totalPages} 之间的页码');
      return;
    }
    Navigator.pop(context, parsed.clamp(1, widget.totalPages).toInt());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('跳转页码'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) {
        if (_errorText != null) setState(() => _errorText = null);
      },
      decoration: InputDecoration(
        hintText: '输入 1 - ${widget.totalPages}',
        errorText: _errorText,
        isDense: true,
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('跳转')),
    ],
  );
}
