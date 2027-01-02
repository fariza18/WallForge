import 'package:material_ui/material_ui.dart';

class BrowseSortDropdown extends StatefulWidget {
  const BrowseSortDropdown({
    super.key,
    required this.options,
    required this.index,
    required this.shortLabel,
    required this.iconOnly,
    required this.compact,
    required this.onSelected,
  });

  final List<String> options;
  final int index;
  final String? shortLabel;
  final bool iconOnly;
  final bool compact;
  final ValueChanged<int> onSelected;

  @override
  State<BrowseSortDropdown> createState() => _BrowseSortDropdownState();
}

class _BrowseSortDropdownState extends State<BrowseSortDropdown> {
  bool _open = false;

  Future<void> _openMenu() async {
    if (_open) return;
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final rect = Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    );
    setState(() => _open = true);
    try {
      final picked = await Navigator.of(context).push<int>(
        _SortDropdownRoute(
          anchor: rect,
          options: widget.options,
          selected: widget.index,
        ),
      );
      if (picked != null && mounted) widget.onSelected(picked);
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: '排序',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: _openMenu,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 6,
              vertical: widget.compact ? 4 : 6,
            ),
            child: widget.iconOnly
                ? SizedBox(
                    width: 32,
                    child: Icon(
                      Icons.sort_rounded,
                      size: 21,
                      color: _open ? colors.primary : colors.onSurfaceVariant,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.shortLabel ?? widget.options[widget.index],
                        style: TextStyle(
                          color: _open
                              ? colors.primary
                              : colors.onSurfaceVariant,
                          fontSize: 13,
                          fontWeight: _open ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                      const SizedBox(width: 2),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 19,
                          color: _open
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _SortDropdownRoute extends PopupRoute<int> {
  _SortDropdownRoute({
    required this.anchor,
    required this.options,
    required this.selected,
  });

  final Rect anchor;
  final int selected;
  final List<String> options;
  CurvedAnimation? _curvedAnimation;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.08);

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => '关闭排序菜单';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 200);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 140);

  @override
  void dispose() {
    _curvedAnimation?.dispose();
    _curvedAnimation = null;
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final screen = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    const margin = 12.0;
    final maxMenuWidth = (screen.width - padding.horizontal - margin * 2).clamp(
      140.0,
      192.0,
    );
    final minTop = padding.top + margin;
    final maxTop = (screen.height - padding.bottom - 160).clamp(
      minTop,
      screen.height,
    );
    final top = (anchor.bottom + 6).clamp(minTop, maxTop);
    final availableHeight = screen.height - padding.bottom - top - margin;
    final maxHeight = availableHeight < 120.0 ? 120.0 : availableHeight;
    final minRight = padding.right + margin;
    final maxRight = (screen.width - padding.left - maxMenuWidth - margin)
        .clamp(minRight, screen.width);
    final right = (screen.width - anchor.right).clamp(minRight, maxRight);

    if (_curvedAnimation?.parent != animation) {
      _curvedAnimation?.dispose();
      _curvedAnimation = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
    }
    final curved = _curvedAnimation!;

    return Stack(
      children: [
        Positioned(
          top: top,
          right: right,
          child: FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.06),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                alignment: Alignment.topRight,
                scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
                child: Material(
                  elevation: dark ? 10 : 8,
                  shadowColor: Colors.black.withValues(
                    alpha: dark ? 0.55 : 0.16,
                  ),
                  color: dark ? colors.surfaceContainer : colors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: colors.outlineVariant.withValues(
                        alpha: dark ? 0.65 : 0.9,
                      ),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: maxMenuWidth,
                      maxWidth: maxMenuWidth,
                      maxHeight: maxHeight,
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, label) in options.indexed)
                            _SortOptionTile(
                              label: label,
                              selected: index == selected,
                              onTap: () => Navigator.of(context).pop(index),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SortOptionTile extends StatelessWidget {
  const _SortOptionTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: 0.85)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? colors.onPrimaryContainer
                        : colors.onSurface,
                  ),
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, size: 17, color: colors.primary),
            ],
          ),
        ),
      ),
    );
  }
}
