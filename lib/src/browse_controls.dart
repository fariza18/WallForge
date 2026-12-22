import 'package:material_ui/material_ui.dart';

import 'filters.dart';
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

  Map<String, String> get extraLabels {
    final extras = <String, String>{
      if (filters.mobileOnly) mobileLabel: mobileLabel,
    };
    for (final group in groups.entries) {
      if (group.value == types && quickTypes.containsKey(quickType)) continue;
      final picked = filters.inGroup(group.value);
      if (picked.length == group.value.length) continue;
      extras[group.key] = picked.length == 1
          ? group.value[picked.single]!
          : '${group.key} ${picked.length} 项';
    }
    return extras;
  }

  @override
  Widget build(BuildContext context) {
    final type = quickType;
    final extras = extraLabels;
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

    final chips = Row(
      spacing: 6,
      children: [
        for (final extra in extras.entries)
          InputChip(
            label: Text(
              extra.value,
              style: TextStyle(fontSize: showSearch ? 13 : 12),
            ),
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
            side: BorderSide.none,
            deleteIcon: const Icon(Icons.close_rounded, size: 16),
            onDeleted: () {
              if (extra.key == mobileLabel) {
                changeFilters(filters.withMobile(false));
              } else {
                final group = groups[extra.key]!;
                replaceGroup(group, group.keys);
              }
            },
            onPressed: adjust,
          ),
      ],
    );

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
                    if (!showSearch && extras.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      chips,
                    ],
                  ],
                ),
              ),
            ),
            Builder(
              builder: (buttonContext) {
                final colors = Theme.of(buttonContext).colorScheme;
                return Tooltip(
                  message: '排序',
                  child: InkWell(
                    splashFactory: NoSplash.splashFactory,
                    splashColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    onTap: () async {
                      final box = buttonContext.findRenderObject() as RenderBox;
                      final overlay =
                          Overlay.of(buttonContext).context.findRenderObject()
                              as RenderBox;
                      final position = RelativeRect.fromRect(
                        Rect.fromPoints(
                          box.localToGlobal(
                            Offset(0, box.size.height),
                            ancestor: overlay,
                          ),
                          box.localToGlobal(
                            box.size.bottomRight(Offset.zero),
                            ancestor: overlay,
                          ),
                        ),
                        Offset.zero & overlay.size,
                      );
                      final picked = await showMenu<Ranking>(
                        context: buttonContext,
                        position: position,
                        initialValue: sort,
                        color: colors.surfaceContainerHigh,
                        elevation: 0,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                          side: BorderSide(color: colors.outlineVariant),
                        ),
                        items: [
                          for (final r in Ranking.values)
                            PopupMenuItem(
                              value: r,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      r.label,
                                      style: TextStyle(
                                        color: r == sort
                                            ? colors.primary
                                            : colors.onSurface,
                                      ),
                                    ),
                                  ),
                                  if (r == sort)
                                    Icon(
                                      Icons.check_rounded,
                                      color: colors.primary,
                                      size: 18,
                                    ),
                                ],
                              ),
                            ),
                        ],
                      );
                      if (picked != null && buttonContext.mounted) {
                        changeSort(picked);
                      }
                    },
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: showSearch ? 12 : 9,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            switch (sort) {
                              Ranking.year => '近一年热门',
                              Ranking.month => '近一月热门',
                              Ranking.week => '近一周热门',
                              Ranking.day => '近一天热门',
                              _ => sort.label,
                            },
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                          Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        if (showSearch && extras.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: chips,
            ),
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
                fillColor: Theme.of(context).colorScheme.surface,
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
        color: scheme.surface,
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
  });

  final bool loading;
  final bool empty;
  final bool more;
  final String? error;
  final VoidCallback onRetry;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    if (!loading && empty && (error != null || !more)) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: error != null
            ? StatusView(Icons.cloud_off_rounded, error!, '重试', onRetry)
            : StatusView(
                Icons.search_off_rounded,
                '没有匹配的作品',
                '重置搜索和筛选',
                onReset,
              ),
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: loading
              ? const CircularProgressIndicator()
              : error != null
              ? Column(
                  children: [
                    Text(error!),
                    TextButton(onPressed: onRetry, child: const Text('重试')),
                  ],
                )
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
