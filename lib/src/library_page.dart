import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'downloads.dart';
import 'library_item_tile.dart';
import 'services/bridge.dart';
import 'theme.dart';
import 'video_cover.dart';
import 'viewer.dart' show library, play;

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final selected = <String, Map>{};
  bool deleting = false;
  String filter = 'video';
  int? revision;
  Future<VideoCovers>? videos;

  void toggle(Map row) {
    if (deleting) return;
    final path = row['path'] as String;
    setState(() {
      if (selected.remove(path) == null) selected[path] = row;
    });
  }

  Future<void> _delete(List<Map> rows) async {
    if (deleting) return;
    final videosOnly = rows.every((row) => (row['type'] ?? 'video') == 'video');
    final noun = videosOnly
        ? '视频'
        : rows.length == 1
        ? switch (rows.single['type']) {
            'scene' => '场景',
            'web' => '网页',
            _ => '作品',
          }
        : '作品';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          rows.length == 1 ? '删除本地$noun？' : '删除 ${rows.length} 个本地$noun？',
        ),
        content: Text(
          rows.length == 1 ? rows.single['title'] : '将从手机中删除选中的本地文件，此操作无法撤销。',
          maxLines: 5,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => deleting = true);
    var failures = 0;
    String? reason;
    for (final row in rows) {
      try {
        await channel.invokeMethod<void>(
          row['type'] == 'scene' || row['type'] == 'web'
              ? 'deleteItem'
              : 'deleteVideo',
          {
            if (row['type'] != null) 'type': row['type'],
            'id': row['id'],
            'path': row['path'],
          },
        );
      } on PlatformException catch (e) {
        failures++;
        reason ??= e.message;
      }
    }
    if (failures < rows.length) libraryRevision.value++;
    if (!mounted) return;
    setState(() {
      selected.clear();
      deleting = false;
    });
    if (failures > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            rows.length == 1
                ? reason ?? '删除失败'
                : '$failures 个${videosOnly ? '视频' : '作品'}未删除，${reason ?? '请重试'}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final selecting = selected.isNotEmpty;
    const tabs = TabBar(
      dividerHeight: 0,
      labelStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      tabs: [
        Tab(text: '下载列表'),
        Tab(text: '本地库'),
      ],
    );
    return PopScope(
      canPop: !selecting && !deleting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !deleting) setState(selected.clear);
      },
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 50,
            titleSpacing: 0,
            leading: selecting
                ? IconButton(
                    tooltip: '退出多选',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: deleting ? null : () => setState(selected.clear),
                  )
                : null,
            title: selecting
                ? Text('已选 ${selected.length} 项')
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: tabs,
                  ),
            actions: selecting
                ? [
                    TextButton.icon(
                      onPressed: deleting
                          ? null
                          : () => _delete(selected.values.toList()),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(deleting ? '删除中' : '删除'),
                    ),
                  ]
                : [SizedBox(width: landscape ? 56 : 38)],
            centerTitle: true,
          ),
          body: SafeArea(
            top: false,
            child: TabBarView(
              physics: selecting || deleting
                  ? const NeverScrollableScrollPhysics()
                  : null,
              children: [
                const DownloadList(),
                ValueListenableBuilder(
                  valueListenable: libraryRevision,
                  builder: (context, current, _) {
                    if (revision != current) {
                      revision = current;
                      videos = library().then(VideoCovers.new);
                    }
                    return FutureBuilder(
                      future: videos,
                      builder: (context, result) {
                        if (result.hasError) {
                          return const Center(child: Text('读取本地库失败'));
                        }
                        if (!result.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        final covers = result.data!;
                        final validPaths = covers.rows
                            .map((row) => row['path'] as String?)
                            .whereType<String>()
                            .toSet();
                        if (selected.keys.any(
                          (path) => !validPaths.contains(path),
                        )) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) {
                              setState(
                                () => selected.removeWhere(
                                  (path, _) => !validPaths.contains(path),
                                ),
                              );
                            }
                          });
                        }
                        if (covers.rows.isEmpty) {
                          return SingleChildScrollView(
                            child: StatusView(
                              Icons.video_library_outlined,
                              '还没有本地作品',
                              '返回浏览',
                              () => Navigator.pop(context),
                            ),
                          );
                        }
                        final columns =
                            landscape &&
                                MediaQuery.sizeOf(context).width -
                                        MediaQuery.paddingOf(context)
                                            .horizontal >=
                                    620
                            ? 2
                            : 1;
                        final indices = [
                          for (var i = 0; i < covers.rows.length; i++)
                            if ((covers.rows[i]['type'] ?? 'video') == filter)
                              i,
                        ];
                        return Stack(
                          children: [
                            indices.isEmpty
                                ? const Center(child: Text('暂无此类作品'))
                                : ListView.builder(
                                    padding: const EdgeInsets.only(bottom: 84),
                                    itemCount: (indices.length / columns)
                                        .ceil(),
                                    itemBuilder: (context, index) => Row(
                                      children: [
                                        for (
                                          int i = index * columns;
                                          i < (index + 1) * columns;
                                          i++
                                        )
                                          Expanded(
                                            child: i >= indices.length
                                                ? const SizedBox.shrink()
                                                : _video(
                                                    context,
                                                    covers,
                                                    indices[i],
                                                  ),
                                          ),
                                      ],
                                    ),
                                  ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: 12,
                              child: Center(
                                child: _LibraryTypeDock(
                                  filter: filter,
                                  deleting: deleting,
                                  counts: {
                                    'video': covers.rows
                                        .where(
                                          (row) =>
                                              (row['type'] ?? 'video') ==
                                              'video',
                                        )
                                        .length,
                                    'scene': covers.rows
                                        .where(
                                          (row) =>
                                              (row['type'] ?? 'video') ==
                                              'scene',
                                        )
                                        .length,
                                    'web': covers.rows
                                        .where(
                                          (row) =>
                                              (row['type'] ?? 'video') == 'web',
                                        )
                                        .length,
                                  },
                                  onChanged: (key) {
                                    if (filter == key) return;
                                    setState(() {
                                      filter = key;
                                      selected.clear();
                                    });
                                  },
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _video(BuildContext context, VideoCovers covers, int index) {
    final row = covers.rows[index];
    return LibraryItemTile(
      row: row,
      covers: covers,
      index: index,
      selected: selected.containsKey(row['path']),
      selecting: selected.isNotEmpty,
      deleting: deleting,
      onToggle: () => toggle(row),
      onDelete: () => _delete([row]),
      onPlay: () => play(context, row),
    );
  }
}

class _LibraryTypeDock extends StatelessWidget {
  const _LibraryTypeDock({
    required this.filter,
    required this.deleting,
    required this.counts,
    required this.onChanged,
  });

  final String filter;
  final bool deleting;
  final Map<String, int> counts;
  final ValueChanged<String> onChanged;

  static const _tabs = [
    ('video', '视频', Icons.play_circle_outline_rounded),
    ('scene', '场景', Icons.view_in_ar_rounded),
    ('web', '网页', Icons.public_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHigh.withValues(
          alpha: dark ? 0.92 : 0.96,
        ),
        shape: StadiumBorder(
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: dark ? 0.45 : 0.7),
          ),
        ),
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.42 : 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: StadiumBorder()),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (key, label, icon) in _tabs)
                  _buildTab(context, key, label, icon, counts[key] ?? 0),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTab(
    BuildContext context,
    String key,
    String label,
    IconData icon,
    int count,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final selected = filter == key;
    final fg = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: deleting ? 0.45 : 1,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: ShapeDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          shape: const StadiumBorder(),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: deleting ? null : () => onChanged(key),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 5),
                  Text(
                    '$label $count',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
