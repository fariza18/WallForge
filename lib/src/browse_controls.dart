import 'package:material_ui/material_ui.dart';

import 'browse_sort.dart';
import 'filters.dart';
import 'search_mode_dropdown.dart';
import 'workshop_id.dart';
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
    this.shortLabel,
    this.trailing,
    this.searchMode = WorkshopSearchMode.name,
    this.onSearchModeChanged,
    this.disabledSearchModes = const {},
    this.onDisabledSearchModeTap,
  });
  final bool showSearch;
  final TextEditingController search;
  final VoidCallback submit, adjust;
  final Filters filters;
  final ValueChanged<Filters> changeFilters;
  final VoidCallback? openSubscriptions;
  final List<String> sortOptions;
  final int sortIndex;
  final String? shortLabel;
  final ValueChanged<int> changeSort;
  final Widget? trailing;
  final WorkshopSearchMode searchMode;
  final ValueChanged<WorkshopSearchMode>? onSearchModeChanged;
  final Set<WorkshopSearchMode> disabledSearchModes;
  final ValueChanged<WorkshopSearchMode>? onDisabledSearchModeTap;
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
      if (subscriptions) changeFilters(filters);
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
    final type = subscriptions ? null : quickType;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSearch) ...[
          BrowseSearch(
            search: search,
            submit: submit,
            adjust: adjust,
            subscriptions: subscriptions,
            searchMode: searchMode,
            onSearchModeChanged: onSearchModeChanged,
            disabledSearchModes: disabledSearchModes,
            onDisabledSearchModeTap: onDisabledSearchModeTap,
          ),
          const SizedBox(height: 2),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final scaler = MediaQuery.textScalerOf(context);
            final iconOnly =
                trailing == null &&
                width <
                    5 * (scaler.scale(14) * 2 + 9) +
                        35 +
                        scaler.scale(13) * 5;
            final height = showSearch ? 46.0 : 42.0;
            Widget tab(String label, bool active, VoidCallback? onTap) =>
                Flexible(
                  child: Semantics(
                    selected: active,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 7.2),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: onTap ?? () {},
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                style: TextStyle(
                                  color: active
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                  fontWeight: active
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 2,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: active ? 18 : 0,
                              height: 3,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
            return SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final option in quickTypes.entries)
                          tab(
                            option.value,
                            option.key == type,
                            () => select(option.key),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2.4),
                          child: Center(
                            child: Container(
                              width: 1,
                              height: 14,
                              color: colors.outlineVariant,
                            ),
                          ),
                        ),
                        tab('订阅', subscriptions, openSubscriptions),
                      ],
                    ),
                  ),
                  Center(
                    child:
                        trailing ??
                        BrowseSortDropdown(
                          options: sortOptions,
                          index: sortIndex,
                          shortLabel: shortLabel,
                          iconOnly: iconOnly,
                          compact: !showSearch,
                          onSelected: changeSort,
                        ),
                  ),
                ],
              ),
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
    this.searchMode = WorkshopSearchMode.name,
    this.onSearchModeChanged,
    this.disabledSearchModes = const {},
    this.onDisabledSearchModeTap,
  });
  final TextEditingController search;
  final VoidCallback submit, adjust;
  final bool compact, subscriptions;
  final WorkshopSearchMode searchMode;
  final ValueChanged<WorkshopSearchMode>? onSearchModeChanged;
  final Set<WorkshopSearchMode> disabledSearchModes;
  final ValueChanged<WorkshopSearchMode>? onDisabledSearchModeTap;

  @override
  Widget build(BuildContext context) {
    final side = compact ? 34.0 : 40.0;
    final iconBox = BoxConstraints.tightFor(width: side + 4, height: side);
    final font = compact ? 13.0 : 14.0;
    final colors = Theme.of(context).colorScheme;
    final showModeSwitch = !subscriptions && onSearchModeChanged != null;
    final hint = subscriptions ? '搜索我的订阅' : searchMode.hint;
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: search,
            builder: (context, editing, _) => TextField(
              style: TextStyle(fontSize: font),
              controller: search,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => submit(),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: compact ? 5 : 7,
                ),
                hintText: hint,
                hintStyle: TextStyle(
                  fontSize: font,
                  color: colors.onSurfaceVariant,
                ),
                prefixIconConstraints: showModeSwitch
                    ? BoxConstraints(minWidth: compact ? 64 : 72, maxHeight: side)
                    : iconBox,
                suffixIconConstraints: BoxConstraints(
                  minWidth: side,
                  maxHeight: side,
                ),
                prefixIcon: showModeSwitch
                    ? SearchModeDropdown(
                        compact: compact,
                        searchMode: searchMode,
                        disabledSearchModes: disabledSearchModes,
                        onChanged: onSearchModeChanged!,
                        onDisabledTap: onDisabledSearchModeTap,
                      )
                    : IconButton(
                        padding: EdgeInsets.zero,
                        icon: Icon(Icons.search_rounded, size: compact ? 18 : 20),
                        tooltip: '搜索',
                        onPressed: submit,
                      ),
                suffixIcon: showModeSwitch
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (editing.text.isNotEmpty)
                            IconButton(
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                minimumSize: Size(side - 6, side),
                                fixedSize: Size(side - 6, side),
                              ),
                              tooltip: '清除搜索',
                              onPressed: () {
                                search.clear();
                                submit();
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          IconButton(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: Size(side - 4, side),
                              fixedSize: Size(side - 4, side),
                            ),
                            icon: Icon(
                              Icons.search_rounded,
                              size: compact ? 18 : 20,
                            ),
                            tooltip: '搜索',
                            onPressed: submit,
                          ),
                        ],
                      )
                    : editing.text.isEmpty
                    ? null
                    : IconButton(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: Size(side, side),
                          fixedSize: Size(side, side),
                        ),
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
