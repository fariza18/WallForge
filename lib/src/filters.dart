import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';

enum Ranking {
  rating('评分最高', 'toprated'),
  year('最热门（近一年）', 'trend', 365),
  month('最热门（近一个月）', 'trend', 30),
  week('最热门（近一周）', 'trend', 7),
  day('最热门（近一天）', 'trend', 1),
  latest('最新', 'mostrecent'),
  votes('最多赞同', 'mostupvotes'),
  subscribers('最多订阅', 'totaluniquesubscribers');

  const Ranking(this.label, this.key, [this.days]);
  final String label, key;
  final int? days;
}

const types = {'Video': '视频', 'Scene': '场景', 'Web': '网页'};
const mobileLabel = '兼容移动设备';
const ratings = {
  'Everyone': '大众级',
  'Questionable': '家长指导级',
  'Mature': '限制级/成人级',
};
const genres = {
  'Abstract': '抽象',
  'Animal': '动物',
  'Anime': '动漫',
  'Cartoon': '卡通',
  'CGI': 'CGI',
  'Cyberpunk': '赛博朋克',
  'Fantasy': '奇幻',
  'Game': '游戏',
  'Girls': '女性',
  'Guys': '男性',
  'Landscape': '风景',
  'Medieval': '中世纪',
  'Memes': '迷因',
  'MMD': 'MMD',
  'Music': '音乐',
  'Nature': '自然',
  'Pixel art': '像素画',
  'Relaxing': '放松',
  'Retro': '复古',
  'Sci-Fi': '科幻',
  'Sports': '运动',
  'Technology': '科技',
  'Television': '电视',
  'Vehicle': '交通工具',
  'Unspecified': '未指定类型',
};
final resolutions = <String, String>{
  for (final group in const {
    '': [
      'Standard Definition',
      '1280 x 720',
      '1366 x 768',
      '1920 x 1080',
      '2560 x 1440',
      '3840 x 2160',
    ],
    'Portrait ': [
      'Standard Definition',
      '720 x 1280',
      '1080 x 1920',
      '1440 x 2560',
      '2160 x 3840',
    ],
    'Ultrawide ': ['Standard Definition', '2560 x 1080', '3440 x 1440'],
    'Dual ': [
      'Standard Definition',
      '3840 x 1080',
      '5120 x 1440',
      '7680 x 2160',
    ],
    'Triple ': [
      'Standard Definition',
      '4096 x 768',
      '5760 x 1080',
      '7680 x 1440',
      '11520 x 2160',
    ],
  }.entries)
    for (final size in group.value)
      '${group.key}$size':
          '${const {'': '', 'Portrait ': '竖屏 ', 'Ultrawide ': '超宽 ', 'Dual ': '双屏 ', 'Triple ': '三屏 '}[group.key]}${size.replaceFirst('Standard Definition', '标清').replaceFirst(' x ', ' × ')}',
  'Other resolution': '其他分辨率',
  'Dynamic resolution': '动态分辨率',
};
final groups = {'类型': types, '年龄分级': ratings, '分辨率': resolutions, '题材': genres};
final tagLabels = {...types, ...ratings, ...genres, ...resolutions};

typedef BrowseFilters = ({Filters filters, Ranking sort});

Future<BrowseFilters?> loadBrowseFilters() async {
  try {
    final map = await channel.invokeMapMethod<String, dynamic>('filtersGet');
    final selected = map?['selected'];
    if (selected is! List) return null;
    final filters = Filters(
      selected.whereType<String>().where(tagLabels.containsKey).toSet(),
    ).withMobile(map?['mobileOnly'] == true);
    if (filters.empty) return null;
    return (
      filters: filters,
      sort: Ranking.values.firstWhere(
        (r) => r.name == map?['sort'],
        orElse: () => Ranking.year,
      ),
    );
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

Future<void> saveBrowseFilters(Filters filters, Ranking sort) async {
  try {
    await channel.invokeMethod<void>('filtersSet', {
      'selected': filters.selected.toList(),
      'mobileOnly': filters.mobileOnly,
      'sort': sort.name,
    });
  } on MissingPluginException {
    return;
  } on PlatformException {
    // The existing selection is still usable in this session.
    return;
  }
}

class Filters {
  Filters([Set<String>? values, this.mobileOnly = false])
    : selected =
          values ??
          {
            ...types.keys,
            'Everyone',
            'Questionable',
            ...resolutions.keys,
            ...genres.keys,
          };
  final Set<String> selected;
  final bool mobileOnly;
  Filters withMobile(bool value) {
    final copy = {...selected};
    if (value) {
      copy.remove('Web');
      if (onlyWeb) copy.addAll(['Video', 'Scene']);
    }
    return Filters(copy, value);
  }

  Set<String> inGroup(Map<String, String> group) =>
      group.keys.where(selected.contains).toSet();
  bool get onlyWeb => inGroup(types).length == 1 && selected.contains('Web');
  bool get empty =>
      (mobileOnly && onlyWeb) || groups.values.any((g) => inGroup(g).isEmpty);
  List<String> get requiredTags => [
    for (final g in groups.values)
      if (inGroup(g).length == 1) inGroup(g).single,
  ];
  List<String> get excludedTags => <String>{
    'Application',
    if (mobileOnly) 'Web',
    for (final g in groups.values)
      if (inGroup(g).length > 1) ...g.keys.where((t) => !selected.contains(t)),
  }.toList();
  bool accepts(List<String> tags) =>
      !tags.contains('Application') &&
      !(mobileOnly && tags.contains('Web')) &&
      groups.values.every((g) {
        final allowed = inGroup(g);
        if (allowed.length == g.length) return true;
        if (allowed.length == 1) return tags.contains(allowed.single);
        final present = tags.where(g.containsKey);
        return present.isNotEmpty && present.every(allowed.contains);
      });
}

class FilterSheet extends StatefulWidget {
  const FilterSheet(this.initial, {super.key});
  final Filters initial;
  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late Filters draft = widget.initial.withMobile(widget.initial.mobileOnly);
  String current = '分辨率';
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: FractionallySizedBox(
      heightFactor: .86,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '筛选作品',
                    style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => draft = Filters()),
                  child: const Text('重置'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                section('类型'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    avatar: const Icon(Icons.phone_android_rounded, size: 17),
                    label: const Text(mobileLabel),
                    selected: draft.mobileOnly,
                    onSelected: (value) => setState(() {
                      draft = draft.withMobile(value);
                    }),
                  ),
                ),
                section('年龄分级'),
                const SizedBox(height: 14),
                const Divider(height: 1),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final label in ['分辨率', '题材'])
                          TextButton(
                            onPressed: () => setState(() => current = label),
                            style: TextButton.styleFrom(
                              foregroundColor: label == current
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                            ),
                            child: Text(
                              label,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          ),
                      ],
                    ),
                    actions(current),
                  ],
                ),
                options(context, groups[current]!),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: draft.empty
                    ? null
                    : () => Navigator.pop(context, draft),
                child: Text(
                  draft.onlyWeb && draft.mobileOnly
                      ? '请选择视频或场景'
                      : draft.empty
                      ? '请至少选择一项${groups.entries.firstWhere((g) => draft.inGroup(g.value).isEmpty).key}'
                      : '显示结果',
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget section(String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
          actions(label),
        ],
      ),
      options(context, groups[label]!),
    ],
  );
  Widget actions(String label) {
    final group = groups[label]!;
    final available = group.keys.where(
      (tag) => tag != 'Web' || !draft.mobileOnly,
    );
    final count = draft.inGroup(group).length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$count / ${available.length}',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 13,
          ),
        ),
        for (final all in [true, false])
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            onPressed: (all ? count == available.length : count == 0)
                ? null
                : () => setState(() {
                    if (all) {
                      draft.selected.addAll(available);
                    } else {
                      draft.selected.removeAll(group.keys);
                    }
                  }),
            child: Text(all ? '全选' : '清空'),
          ),
      ],
    );
  }

  Widget options(BuildContext context, Map<String, String> group) => Wrap(
    spacing: 8,
    children: [
      for (final tag in group.entries)
        Builder(
          builder: (context) {
            final colors = Theme.of(context).colorScheme;
            final selected = draft.selected.contains(tag.key);
            return FilterChip(
              label: Text(tag.value),
              selected: selected,
              showCheckmark: false,
              side: BorderSide.none,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              selectedColor: colors.primaryContainer,
              backgroundColor: colors.surfaceContainerHigh,
              labelStyle: TextStyle(
                color: selected
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              onSelected: draft.mobileOnly && tag.key == 'Web'
                  ? null
                  : (on) => setState(() {
                      if (on) {
                        draft.selected.add(tag.key);
                      } else {
                        draft.selected.remove(tag.key);
                      }
                    }),
            );
          },
        ),
    ],
  );
}
