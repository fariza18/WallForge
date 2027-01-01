import 'package:material_ui/material_ui.dart';

import 'browse_sort.dart';
import 'filters.dart';
import 'workshop_page_dock.dart';
import 'theme.dart';

const quickTypes = {'': '全部', ...types};

class BrowseControls extends StatelessWidget {
  const BrowseControls({
    super.key,
    required this.search,
    required this.showSearch,
    required this.submit,
    required this.adjust,
    required this.filters,
    required this.changeFilters,
    required this.sortOptions,
    required this.sortIndex,
    required this.changeSort,
    this.openSubscriptions,
    this.openFavorites,
    this.favorites = false,
    this.shortLabel,
  });
  final bool showSearch;
  final TextEditingController search;
  final VoidCallback submit, adjust;
  final Filters filters;
  final ValueChanged<Filters> changeFilters;
  final VoidCallback? openSubscriptions;
  final VoidCallback? openFavorites;
  final bool favorites;
  final List<String> sortOptions;
  final int sortIndex;
  final String? shortLabel;
  final ValueChanged<int> changeSort;
  bool get subscriptions => openSubscriptions == null;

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

  void select(String key) {
    if (key == quickType) {
      if (subscriptions || favorites) changeFilters(filters);
      return;
    }
    changeFilters(
      Filters(
        {...filters.selected}
          ..removeAll(types.keys)
          ..addAll(key.isEmpty ? types.keys : [key]),
      ).withMobile(filters.mobileOnly && key != 'Web'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final type = (subscriptions || favorites) ? null : quickType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSearch) ...[
          BrowseSearch(
            search: search,
            submit: submit,
            adjust: adjust,
            subscriptions: subscriptions,
            favorites: favorites,
          ),
          const SizedBox(height: 2),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final scaler = MediaQuery.textScalerOf(context);
            final tabWidth = width >= 356 ? 48.0 : 44.0;
            // 全部/类型（4 个）+ 订阅 + 收藏共 6 个标签；宽度不够时排序只留图标，
            // 保证所有标签在横屏紧凑工具栏里也能一屏显示，不用横向滑动。
            final tabStrip = (quickTypes.length + 2) * tabWidth + 8;
            final sortLabel = 33 + scaler.scale(13) * 5;
            final iconOnly = width < tabStrip + sortLabel;
            Widget tab(String label, bool active, VoidCallback? onTap) =>
                Semantics(
                  selected: active,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: active
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      minimumSize: Size(tabWidth, showSearch ? 44 : 40),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onPressed: onTap ?? () {},
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(height: showSearch ? 4 : 2),
                        Text(
                          label,
                          style: TextStyle(
                            fontWeight: active
                                ? FontWeight.w800
                                : FontWeight.w500,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 5),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: active ? 18 : 0,
                          height: 3,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
            return Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final option in quickTypes.entries)
                          tab(
                            option.value,
                            option.key == type,
                            () => select(option.key),
                          ),
                        Container(
                          width: 1,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          color: colors.outlineVariant,
                        ),
                        tab('订阅', subscriptions, openSubscriptions),
                        tab('收藏', favorites, openFavorites),
                      ],
                    ),
                  ),
                ),
                BrowseSortDropdown(
                  options: sortOptions,
                  index: sortIndex,
                  shortLabel: shortLabel,
                  iconOnly: iconOnly,
                  compact: !showSearch,
                  onSelected: changeSort,
                ),
              ],
            );
          },
        ),
        if (showSearch) const SizedBox(height: 4),
      ],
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
    this.subscriptions = false,
    this.favorites = false,
  });
  final TextEditingController search;
  final VoidCallback submit, adjust;
  final bool compact, subscriptions, favorites;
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
                hintText: subscriptions
                    ? '搜索我的订阅'
                    : favorites
                    ? '搜索我的收藏'
                    : '搜索工坊 / 输入作品 ID',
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
