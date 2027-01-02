import 'package:material_ui/material_ui.dart';

import 'workshop_id.dart';

class SearchModeDropdown extends StatefulWidget {
  const SearchModeDropdown({
    super.key,
    required this.compact,
    required this.searchMode,
    required this.disabledSearchModes,
    required this.onChanged,
    this.onDisabledTap,
  });

  final bool compact;
  final WorkshopSearchMode searchMode;
  final Set<WorkshopSearchMode> disabledSearchModes;
  final ValueChanged<WorkshopSearchMode> onChanged;
  final ValueChanged<WorkshopSearchMode>? onDisabledTap;

  @override
  State<SearchModeDropdown> createState() => _SearchModeDropdownState();
}

class _SearchModeDropdownState extends State<SearchModeDropdown> {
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
      final selected = await Navigator.of(context).push<WorkshopSearchMode>(
        _SearchModeDropdownRoute(
          anchor: rect,
          selected: widget.searchMode,
          disabled: widget.disabledSearchModes,
        ),
      );
      if (selected == null || !mounted) return;
      if (widget.disabledSearchModes.contains(selected)) {
        widget.onDisabledTap?.call(selected);
        return;
      }
      widget.onChanged(selected);
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: '切换搜索方式（当前：${widget.searchMode.label}）',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('search-mode-switch'),
          borderRadius: BorderRadius.circular(12),
          onTap: _openMenu,
          child: Padding(
            padding: EdgeInsets.only(
              left: widget.compact ? 8 : 10,
              right: widget.compact ? 4 : 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.searchMode.label,
                  style: TextStyle(
                    fontSize: widget.compact ? 12 : 13,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: widget.compact ? 16 : 18,
                    color: colors.primary,
                  ),
                ),
                Container(
                  width: 1,
                  height: widget.compact ? 14 : 16,
                  margin: const EdgeInsets.only(left: 2),
                  color: colors.outlineVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchModeDropdownRoute extends PopupRoute<WorkshopSearchMode> {
  _SearchModeDropdownRoute({
    required this.anchor,
    required this.selected,
    required this.disabled,
  });

  final Rect anchor;
  final WorkshopSearchMode selected;
  final Set<WorkshopSearchMode> disabled;
  CurvedAnimation? _curvedAnimation;

  @override
  Color? get barrierColor => Colors.black.withValues(alpha: 0.08);

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => '关闭搜索方式菜单';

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
      128.0,
      168.0,
    );
    final minTop = padding.top + margin;
    final maxTop = (screen.height - padding.bottom - 140).clamp(
      minTop,
      screen.height,
    );
    final top = (anchor.bottom + 6).clamp(minTop, maxTop);
    final availableHeight = screen.height - padding.bottom - top - margin;
    final maxHeight = availableHeight < 120.0 ? 120.0 : availableHeight;
    final minLeft = padding.left + margin;
    final maxLeft = (screen.width - padding.right - maxMenuWidth - margin)
        .clamp(minLeft, screen.width);
    final left = anchor.left.clamp(minLeft, maxLeft);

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
          left: left,
          child: FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.06),
                end: Offset.zero,
              ).animate(curved),
              child: ScaleTransition(
                alignment: Alignment.topLeft,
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
                          for (final mode in WorkshopSearchMode.values)
                            _SearchModeOptionTile(
                              mode: mode,
                              selected: mode == selected,
                              disabled: disabled.contains(mode),
                              onTap: () => Navigator.of(context).pop(mode),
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

class _SearchModeOptionTile extends StatelessWidget {
  const _SearchModeOptionTile({
    required this.mode,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  final WorkshopSearchMode mode;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = disabled
        ? colors.onSurface.withValues(alpha: 0.38)
        : selected
        ? colors.onPrimaryContainer
        : colors.onSurface;
    return Material(
      color: selected && !disabled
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
              Icon(
                switch (mode) {
                  WorkshopSearchMode.name => Icons.title_rounded,
                  WorkshopSearchMode.id => Icons.tag_rounded,
                  WorkshopSearchMode.author => Icons.person_search_rounded,
                },
                size: 17,
                color: selected && !disabled ? colors.primary : foreground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  mode.label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: foreground,
                  ),
                ),
              ),
              if (disabled)
                Icon(Icons.lock_outline_rounded, size: 15, color: foreground)
              else if (selected)
                Icon(Icons.check_rounded, size: 17, color: colors.primary),
            ],
          ),
        ),
      ),
    );
  }
}
