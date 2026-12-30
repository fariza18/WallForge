import 'package:material_ui/material_ui.dart';

import 'filters.dart';
import 'workshop_page_dock.dart';
import 'theme.dart';

const quickTypes = {'': '全部', ...types};

class BrowseControls extends StatelessWidget {
  const BrowseControls({
    super.key,
    required this.search,
    this.showSearch = true,
    required this.submit,
    required this.adjust,
    required this.filters,
    required this.sort,
    required this.changeSort,
    required this.changeFilters,
  });
  final bool showSearch;
  final TextEditingController search;
  final VoidCallback submit, adjust;
  final Filters filters;
  final Ranking sort;
  final ValueChanged<Ranking> changeSort;
  final ValueChanged<Filters> changeFilters;

  String? get quickType {
    final selected = filters.inGroup(types);
    return selected.length == types.length ||
            filters.mobileOnly &&
                selected.length == 2 &&
                !selected.contains('Web')
        ? ''
        : selected.length == 1
        ? selected.single
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final type = quickType;
    void replaceGroup(Map<String, String> group, Iterable<String> values) {
      changeFilters(
        Filters(
          {...filters.selected}
            ..removeAll(group.keys)
            ..addAll(values),
        ).withMobile(
          filters.mobileOnly &&
              !(group == types && values.length == 1 && values.first == 'Web'),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSearch) ...[
          BrowseSearch(search: search, submit: submit, adjust: adjust),
          const SizedBox(height: 2),
        ],
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final option in quickTypes.entries)
                      Semantics(
                        selected: option.key == type,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: type == option.key
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                            minimumSize: Size(46, showSearch ? 44 : 40),
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                          ),
                          onPressed: () {
                            if (option.key != type) {
                              replaceGroup(
                                types,
                                option.key.isEmpty ? types.keys : [option.key],
                              );
                            }
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(height: showSearch ? 4 : 2),
                              Text(
                                option.value,
                                style: TextStyle(
                                  fontWeight: type == option.key
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 5),
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: option.key == type ? 18 : 0,
                                height: 3,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary,
                                  borderRadius: BorderRadius.circular(4),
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
            _SortDropdownButton(
              sort: sort,
              compact: !showSearch,
              onSelected: changeSort,
            ),
          ],
        ),
        if (showSearch) const SizedBox(height: 4),
      ],
    );
  }
}

class _SortDropdownButton extends StatefulWidget {
  const _SortDropdownButton({
    required this.sort,
    required this.compact,
    required this.onSelected,
  });

  final Ranking sort;
  final bool compact;
  final ValueChanged<Ranking> onSelected;

  @override
  State<_SortDropdownButton> createState() => _SortDropdownButtonState();
}

class _SortDropdownButtonState extends State<_SortDropdownButton> {
  bool _open = false;

  String get _shortLabel => switch (widget.sort) {
    Ranking.year => '近一年热门',
    Ranking.month => '近一月热门',
    Ranking.week => '近一周热门',
    Ranking.day => '近一天热门',
    _ => widget.sort.label,
  };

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
      final picked = await Navigator.of(context).push<Ranking>(
        _SortDropdownRoute(anchor: rect, selected: widget.sort),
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
              vertical: widget.compact ? 8 : 11,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _shortLabel,
                  style: TextStyle(
                    color: _open ? colors.primary : colors.onSurfaceVariant,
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
                    color: _open ? colors.primary : colors.onSurfaceVariant,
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

class _SortDropdownRoute extends PopupRoute<Ranking> {
  _SortDropdownRoute({required this.anchor, required this.selected});

  final Rect anchor;
  final Ranking selected;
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
    final maxMenuWidth = (screen.width - padding.horizontal - margin * 2)
        .clamp(140.0, 192.0);
    final minTop = padding.top + margin;
    final maxTop = (screen.height - padding.bottom - 160).clamp(
      minTop,
      screen.height,
    );
    final top = (anchor.bottom + 6).clamp(minTop, maxTop);
    final maxHeight = (screen.height - padding.bottom - top - margin).clamp(
      120.0,
      380.0,
    );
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
                            for (final r in Ranking.values)
                              _SortOptionTile(
                                label: r.label,
                                selected: r == selected,
                                onTap: () => Navigator.of(context).pop(r),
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
                Icon(
                  Icons.check_rounded,
                  size: 17,
                  color: colors.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class BrowseSearch extends StatelessWidget {
  const BrowseSearch({
    super.key,
    required this.search,
    required this.submit,
    required this.adjust,
    this.compact = false,
  });
  final TextEditingController search;
  final VoidCallback submit, adjust;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final side = compact ? 34.0 : 40.0;
    final iconBox = BoxConstraints.tightFor(width: side + 4, height: side);
    final font = compact ? 13.0 : 14.0;
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: search,
            builder: (context, editing, _) => TextField(
              style: TextStyle(fontSize: font),
              controller: search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: compact ? 5 : 7,
                ),
                hintText: '搜索创意工坊',
                hintStyle: TextStyle(
                  fontSize: font,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                prefixIconConstraints: iconBox,
                suffixIconConstraints: iconBox,
                prefixIcon: IconButton(
                  padding: EdgeInsets.zero,
                  icon: Icon(Icons.search_rounded, size: compact ? 18 : 20),
                  tooltip: '搜索',
                  onPressed: submit,
                ),
                suffixIcon: editing.text.isEmpty
                    ? null
                    : IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '清除搜索',
                        onPressed: () {
                          search.clear();
                          submit();
                        },
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton.filled(
          tooltip: '筛选作品',
          onPressed: adjust,
          style: IconButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            padding: EdgeInsets.zero,
            minimumSize: Size.square(side),
            fixedSize: Size.square(side),
            tapTargetSize: MaterialTapTargetSize.padded,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(compact ? 11 : 13),
            ),
          ),
          icon: Icon(Icons.tune_rounded, size: compact ? 19 : 21),
        ),
      ],
    );
  }
}

class BrowsePlaceholderCard extends StatelessWidget {
  const BrowsePlaceholderCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Center(
        child: Icon(
          Icons.landscape_outlined,
          color: scheme.outlineVariant,
          size: 36,
        ),
      ),
    );
  }
}

class BrowseFooterSliver extends StatelessWidget {
  const BrowseFooterSliver({
    super.key,
    required this.loading,
    required this.empty,
    required this.more,
    required this.error,
    required this.onRetry,
    required this.onReset,
    this.paged = false,
    this.hasOtherPages = false,
  });

  final bool loading;
  final bool empty;
  final bool more;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onReset;
  final bool paged;
  final bool hasOtherPages;

  @override
  Widget build(BuildContext context) {
    const pagedBottom = WorkshopPageDock.occupiedHeight + 16;
    if (!loading && empty && (error != null || !more || paged)) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: paged ? pagedBottom : 0),
          child: error != null
              ? StatusView(Icons.cloud_off_rounded, error!, '重试', onRetry)
              : StatusView(
                  Icons.search_off_rounded,
                  paged && (more || hasOtherPages) ? '本页没有匹配的作品' : '没有匹配的作品',
                  '重置搜索和筛选',
                  onReset,
                ),
        ),
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, paged ? pagedBottom : 20),
        child: Center(
          child: loading
              ? (paged && empty
                    ? const SizedBox.shrink()
                    : const CircularProgressIndicator())
              : error != null
              ? Column(
                  children: [
                    Text(error!),
                    TextButton(onPressed: onRetry, child: const Text('重试')),
                  ],
                )
              : paged
              ? const SizedBox.shrink()
              : more
              ? TextButton(onPressed: onRetry, child: const Text('加载更多'))
              : Text(
                  '已显示全部作品',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
        ),
      ),
    );
  }
}
