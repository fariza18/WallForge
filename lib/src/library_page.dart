import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'downloads.dart';
import 'library_floating_dock.dart';
import 'library_item_tile.dart';
import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'theme.dart';
import 'video_cover.dart';
import 'viewer.dart' show play;

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> with WidgetsBindingObserver {
  final selected = <String, Map>{};
  final ValueNotifier<double> _dockPosition = ValueNotifier<double>(0);
  bool deleting = false;
  String filter = 'video';
  int? revision;
  Future<VideoCovers>? videos;
  List<ActiveWallpaper> _wallpaper = const [];
  int _wallpaperRequest = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    wallpaperRevision.addListener(_refreshWallpaper);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshWallpaper();
  }

  Future<void> _refreshWallpaper() async {
    if (videos == null) return;
    final request = ++_wallpaperRequest;
    try {
      final current = await getActiveWallpapers();
      if (!mounted || current == null || request != _wallpaperRequest) return;
      if (!listEquals(current, _wallpaper)) {
        setState(() => _wallpaper = current);
      }
    } on PlatformException {
      return;
    }
  }

  @override
  void dispose() {
    wallpaperRevision.removeListener(_refreshWallpaper);
    WidgetsBinding.instance.removeObserver(this);
    _dockPosition.dispose();
    super.dispose();
  }

  void _selectFilter(String key) {
    if (filter == key) return;
    setState(() {
      filter = key;
      selected.clear();
    });
  }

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
                      _refreshWallpaper();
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
                        final validPaths = covers.groups.paths;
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
                        return Stack(
                          children: [
                            _LibraryTypePager(
                              filter: filter,
                              locked: selecting || deleting,
                              covers: covers,
                              wallpaper: _wallpaper,
                              columns: columns,
                              dockPosition: _dockPosition,
                              onFilterChanged: _selectFilter,
                              itemBuilder: (index, pinned) =>
                                  _video(covers, index, pinned),
                            ),
                            Positioned(
                              left: 16,
                              right: 16,
                              bottom: floatingDockBottom,
                              child: Center(
                                child: RepaintBoundary(
                                  child: ValueListenableBuilder<double>(
                                    valueListenable: _dockPosition,
                                    builder: (context, pos, _) =>
                                        LibraryFloatingDock(
                                          filter: filter,
                                          position: pos,
                                          deleting: deleting,
                                          onChanged: _selectFilter,
                                        ),
                                  ),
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

  Widget _video(VideoCovers covers, int index, bool pinned) {
    final row = covers.rows[index];
    return LibraryItemTile(
      row: row,
      covers: covers,
      index: index,
      isWallpaper: pinned,
      selected: selected.containsKey(row['path']),
      selecting: selected.isNotEmpty,
      deleting: deleting,
      onToggle: () => toggle(row),
      onDelete: () => _delete([row]),
      onPlay: () => play(context, row),
    );
  }
}

class _LibraryTypePager extends StatefulWidget {
  const _LibraryTypePager({
    required this.filter,
    required this.locked,
    required this.covers,
    required this.wallpaper,
    required this.columns,
    required this.dockPosition,
    required this.onFilterChanged,
    required this.itemBuilder,
  });

  final String filter;
  final bool locked;
  final VideoCovers covers;
  final List<ActiveWallpaper> wallpaper;
  final int columns;
  final ValueNotifier<double> dockPosition;
  final ValueChanged<String> onFilterChanged;
  final Widget Function(int index, bool pinned) itemBuilder;

  @override
  State<_LibraryTypePager> createState() => _LibraryTypePagerState();
}

class _LibraryTypePagerState extends State<_LibraryTypePager> {
  static const _order = ['video', 'scene', 'web'];
  static const _labels = {'video': '视频', 'scene': '场景', 'web': '网页'};

  late final PageController _controller;
  late String _syncedFilter;
  late Map<String, List<int>> _pins = _findWallpapers();
  int? _animatingToPage;
  double _leftEdgeOverscroll = 0;
  bool _canHandoffToDownloads = false;

  @override
  void initState() {
    super.initState();
    _syncedFilter = widget.filter;
    final initial = _indexFor(widget.filter);
    _controller = PageController(initialPage: initial)..addListener(_syncDock);
    _scheduleDockAlignment(initial.toDouble());
  }

  void _scheduleDockAlignment(double target) {
    if ((widget.dockPosition.value - target).abs() < 0.001) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_controller.hasClients) {
        _syncDock();
      } else {
        widget.dockPosition.value = target;
      }
    });
  }

  void _syncDock() {
    if (!_controller.hasClients) return;
    final page = _controller.page;
    if (page != null) {
      widget.dockPosition.value = page.clamp(
        0.0,
        (_order.length - 1).toDouble(),
      );
    }
  }

  int _indexFor(String key) {
    final index = _order.indexOf(key);
    return index < 0 ? 0 : index;
  }

  Map<String, List<int>> _findWallpapers() {
    final pins = <String, List<int>>{};
    final covers = widget.covers;
    for (final active in widget.wallpaper) {
      final indices = covers.groups.indices[active.type];
      if (indices == null) continue;
      final slot = indices.indexWhere((index) {
        final row = covers.rows[index];
        return row['id'] == active.id &&
            (active.type == 'web' || row['path'] == active.path);
      });
      if (slot >= 0) (pins[active.type] ??= []).add(slot);
    }
    for (final slots in pins.values) {
      slots.sort();
    }
    return pins;
  }

  @override
  void didUpdateWidget(covariant _LibraryTypePager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.covers != oldWidget.covers ||
        widget.wallpaper != oldWidget.wallpaper) {
      _pins = _findWallpapers();
    }
    if (widget.filter == _syncedFilter) return;
    _syncedFilter = widget.filter;
    final target = _indexFor(widget.filter);
    if (!_controller.hasClients) {
      _scheduleDockAlignment(target.toDouble());
      return;
    }
    final currentPage = _controller.page ?? target.toDouble();
    if (_animatingToPage != null || (currentPage - target).abs() > 0.001) {
      _animatingToPage = target;
      _controller
          .animateToPage(
            target,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (_animatingToPage == target) _animatingToPage = null;
          });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncDock);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0 ||
              notification.metrics.axis != Axis.horizontal) {
            return false;
          }
          if (notification is ScrollStartNotification) {
            _leftEdgeOverscroll = 0;
            _canHandoffToDownloads =
                notification.dragDetails != null &&
                !widget.locked &&
                widget.filter == 'video' &&
                (!_controller.hasClients || (_controller.page ?? 0) < 0.01);
          } else if (notification is ScrollEndNotification) {
            _leftEdgeOverscroll = 0;
            _canHandoffToDownloads = false;
            if (_animatingToPage == null && _controller.hasClients) {
              final settled = (_controller.page?.round() ?? 0).clamp(
                0,
                _order.length - 1,
              );
              final settledKey = _order[settled];
              if (settledKey != widget.filter) {
                _syncedFilter = settledKey;
                widget.onFilterChanged(settledKey);
              }
            }
          } else if (notification is UserScrollNotification &&
              notification.direction != ScrollDirection.idle) {
            _animatingToPage = null;
          } else if (notification is OverscrollNotification) {
            if (!_canHandoffToDownloads ||
                notification.dragDetails == null ||
                widget.locked ||
                widget.filter != 'video' ||
                notification.overscroll >= 0) {
              _leftEdgeOverscroll = 0;
            } else {
              _leftEdgeOverscroll += notification.overscroll;
              if (_leftEdgeOverscroll <= -48) {
                _leftEdgeOverscroll = 0;
                _canHandoffToDownloads = false;
                final tabs = DefaultTabController.maybeOf(context);
                if (tabs != null && tabs.index != 0 && !tabs.indexIsChanging) {
                  tabs.animateTo(0);
                }
              }
            }
          }
          return false;
        },
        child: PageView.builder(
          key: const ValueKey('library-type-pager'),
          controller: _controller,
          physics: widget.locked ? const NeverScrollableScrollPhysics() : null,
          itemCount: _order.length,
          onPageChanged: (page) {
            if (_animatingToPage != null && page != _animatingToPage) return;
            _animatingToPage = null;
            final next = _order[page];
            _syncedFilter = next;
            if (widget.filter != next) widget.onFilterChanged(next);
          },
          itemBuilder: (context, page) {
            final pageType = _order[page];
            final groups = widget.covers.groups;
            final indices = groups.indices[pageType];
            if (indices == null) {
              return const Center(child: Text('暂无此类作品'));
            }
            final pins = _pins[pageType] ?? const <int>[];
            // 只调整展示位置，封面回填仍使用原始行号。
            Widget tile(int slot) {
              if (slot < pins.length) {
                return widget.itemBuilder(indices[pins[slot]], true);
              }
              var source = slot - pins.length;
              for (final pin in pins) {
                if (source >= pin) source++;
              }
              return widget.itemBuilder(indices[source], false);
            }

            final totalBytes = groups.bytes[pageType] ?? -1;
            final rowCount = (indices.length / widget.columns).ceil();
            final colors = Theme.of(context).colorScheme;
            return ListView.builder(
              key: PageStorageKey('library-$pageType'),
              padding: const EdgeInsets.only(
                top: 4,
                bottom: LibraryFloatingDock.totalHeight + floatingDockBottom + 8,
              ),
              itemCount: rowCount + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Row(
                      children: [
                        Text(
                          '${_labels[pageType] ?? pageType} · ${indices.length} 项',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '占用 ${formatStorageM(totalBytes)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  );
                }
                final rowIndex = index - 1;
                return Row(
                  children: [
                    for (
                      int i = rowIndex * widget.columns;
                      i < (rowIndex + 1) * widget.columns;
                      i++
                    )
                      Expanded(
                        child: i >= indices.length
                            ? const SizedBox.shrink()
                            : tile(i),
                      ),
                  ],
                );
              },
            );
          },
        ),
      );
}
