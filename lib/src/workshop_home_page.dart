import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'browse_controls.dart';
import 'browse_header.dart';
import 'cover.dart';
import 'downloads.dart';
import 'filters.dart';
import 'layout_settings.dart';
import 'library_floating_dock.dart' show floatingDockBottom;
import 'light_curtain_refresh.dart';
import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'services/image_cache.dart';
import 'services/workshop_pages.dart';
import 'services/workshop_repository.dart';
import 'subscriptions_page.dart';
import 'viewer.dart';
import 'workshop_id.dart';
import 'workshop_page_dock.dart';

class WorkshopHomePage extends StatefulWidget {
  const WorkshopHomePage({
    super.key,
    this.repository,
    this.saved,
    this.initialBrowseSource,
  });
  final WorkshopRepository? repository;
  final BrowseFilters? saved;
  final String? initialBrowseSource;
  @override
  State<WorkshopHomePage> createState() => _HomeState();
}

class _HomeState extends State<WorkshopHomePage> {
  static const _downloadableTypes = {'Video', 'Scene', 'Web'};
  static const int _pagedSize = 60;
  late final repo =
      widget.repository ??
      WorkshopRepository(
        preferredSource: widget.initialBrowseSource,
        onSourceChanged: (source) => unawaited(saveBrowseSource(source)),
      );
  final search = TextEditingController(), scroll = ScrollController();
  final items = <WorkshopItem>[];
  final itemIds = <String>{};
  final selected = <String, WorkshopItem>{};
  bool sending = false;
  bool hasDownloads = downloads(snapshot.value).isNotEmpty;
  String query = '';
  late Filters filters = widget.saved?.filters ?? Filters();
  late Ranking sort = widget.saved?.sort ?? Ranking.year;
  bool? _sizeAscending;
  BrowseMode _browseMode = browseLayoutSettings.value.browseMode;
  int currentPage = 1;
  int totalPages = 1;
  bool get _paged => _browseMode == BrowseMode.paged;
  late WorkshopPages pages = _newPages();
  final browseCache = WorkshopBrowseCache();
  bool loading = false;
  bool showBackToTop = false;
  String? error;
  String? lastAuth = snapshot.value['auth']?.toString();
  bool _cacheable = true;

  int get _perPage => _paged ? _pagedSize : 50;
  WorkshopPages _newPages() =>
      WorkshopPages(repo, next: currentPage, perPage: _perPage);

  String get _group => browseCacheKey(query, filters, sort);
  String get _cacheKey =>
      _paged ? browsePageKey(_group, currentPage, _perPage) : _group;

  void _saveCurrentCache() {
    if (items.isEmpty || !_cacheable) return;
    browseCache.save(
      _cacheKey,
      items,
      pages,
      scroll.hasClients ? scroll.offset : 0,
      group: _paged ? _group : null,
    );
  }

  @override
  void initState() {
    super.initState();
    browseLayoutSettings.addListener(updateLayout);
    snapshot.addListener(onSnapshotChange);
    scroll.addListener(onScroll);
    load();
  }

  void onSnapshotChange() {
    final auth = snapshot.value['auth']?.toString();
    if (auth != lastAuth) {
      browseCache.clear();
      _cacheable = false;
    }
    lastAuth = auth;
    final active = downloads(snapshot.value).isNotEmpty;
    if (hasDownloads != active) setState(() => hasDownloads = active);
    if (!_paged && loading && pages.next == 1 && auth == 'ready') {
      checkAheadAfterLayout();
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  void onScroll() {
    if (!scroll.hasClients) return;
    if (!_paged) {
      pages.scrolled(
        scroll.position,
        WidgetsBinding.instance.currentSystemFrameTimeStamp,
      );
    }
    final show = scroll.offset > 700;
    if (show != showBackToTop) {
      setState(() => showBackToTop = show);
    }
    if (!_paged) loadAhead();
  }

  void loadAhead() {
    if (_paged ||
        !pages.canPrefetch ||
        error != null ||
        !scroll.hasClients ||
        !scroll.position.hasContentDimensions) {
      return;
    }
    final position = scroll.position;
    if (position.viewportDimension <= 0) return;
    final now = WidgetsBinding.instance.currentSystemFrameTimeStamp;
    final remaining = position.extentAfter / position.viewportDimension;
    if (remaining >= pages.screensAhead(now)) return;
    if (!loading) load(screens: remaining);
    if (browseLayoutSettings.value.portraitColumns >= 3 ||
        pages.fastScrolling(now)) {
      pages.start(query, filters, sort, screens: remaining, ahead: true);
    }
  }

  void checkAheadAfterLayout() {
    if (_paged) return;
    final current = pages;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pages == current) loadAhead();
    });
  }

  void updateLayout() {
    final nextMode = browseLayoutSettings.value.browseMode;
    if (nextMode != _browseMode) {
      _saveCurrentCache();
      _browseMode = nextMode;
      _sizeAscending = null;
      currentPage = 1;
      totalPages = 1;
      _switchBrowse();
      return;
    }
    setState(() {});
    checkAheadAfterLayout();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    checkAheadAfterLayout();
  }

  @override
  void dispose() {
    previewPriority.clearGrid();
    browseLayoutSettings.removeListener(updateLayout);
    snapshot.removeListener(onSnapshotChange);
    pages.cancel();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  void toggleDownload(WorkshopItem item) {
    if (sending || !_downloadableTypes.contains(item.type)) return;
    setState(() {
      if (selected.remove(item.id) == null) selected[item.id] = item;
    });
  }

  Future<void> downloadSelected() async {
    if (sending || selected.isEmpty) return;
    setState(() => sending = true);
    try {
      final added = await enqueueWorks(context, selected.values);
      if (added && mounted) selected.clear();
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> load({bool reset = false, double? screens}) async {
    if (reset) {
      pages.cancel();
      previewPriority.clearGrid();
      items.clear();
      itemIds.clear();
      loading = true;
      if (scroll.hasClients) scroll.jumpTo(0);
      pages = _newPages();
      _cacheable = true;
    } else if (loading || !pages.more) {
      return;
    }
    final current = pages;
    setState(() {
      loading = true;
      error = null;
    });
    current.start(query, filters, sort, screens: screens);
    if (reset) checkAheadAfterLayout();
    try {
      await current.append((result) {
        final before = items.length;
        for (final item in result.items) {
          if (itemIds.add(item.id)) items.add(item);
        }
        return items.length - before;
      });
      if (mounted && pages == current) {
        if (_paged) {
          final last = current.lastPage ?? currentPage;
          browseCache.updateLastPage(_group, last);
          totalPages = math.max(1, last);
          if (currentPage > totalPages) {
            currentPage = totalPages;
            if (last > 0) _switchBrowse();
            return;
          }
        }
        if (pages.canPrefetch) checkAheadAfterLayout();
      }
    } catch (e) {
      if (mounted && pages == current) {
        error = switch (e) {
          FormatException() => e.message,
          PlatformException() => e.message ?? '无法读取工坊作品',
          _ => '无法加载工坊列表，请检查浏览网络后重试',
        };
      }
    } finally {
      if (mounted && pages == current) {
        setState(() => loading = false);
      }
    }
  }

  void _switchBrowse({bool forceRefresh = false}) {
    final key = _cacheKey;
    if (forceRefresh) browseCache.remove(key);
    final cached = forceRefresh ? null : browseCache.get(key);
    if (cached == null) {
      load(reset: true);
      return;
    }
    pages.cancel();
    previewPriority.clearGrid();
    final restored = cached.restore(repo, _perPage);
    setState(() {
      items
        ..clear()
        ..addAll(cached.items);
      itemIds
        ..clear()
        ..addAll(cached.items.map((item) => item.id));
      pages = restored;
      _cacheable = true;
      if (_paged) {
        totalPages = math.max(currentPage, cached.last ?? currentPage);
      }
      loading = false;
      error = null;
      showBackToTop = !_paged && cached.scrollOffset > 700;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || pages != restored) return;
      final target = _paged
          ? 0.0
          : cached.scrollOffset.clamp(0.0, scroll.position.maxScrollExtent);
      if (scroll.offset != target) {
        scroll.jumpTo(target);
      } else if (pages.canPrefetch) {
        loadAhead();
      }
    });
  }

  void goToPage(int page) {
    if (!mounted) return;
    final next = page.clamp(1, math.max(1, totalPages)).toInt();
    if (next == currentPage &&
        (loading || (items.isNotEmpty && error == null))) {
      return;
    }
    _saveCurrentCache();
    currentPage = next;
    _switchBrowse();
  }

  bool lookingUpId = false;

  void submit() {
    FocusScope.of(context).unfocus();
    final text = search.text.trim();
    final id = parseWorkshopId(text);
    if (id != null) {
      unawaited(_openWorkshopId(id));
      return;
    }
    final refresh = text == query;
    if (!refresh || currentPage != 1) _saveCurrentCache();
    query = text;
    currentPage = 1;
    totalPages = 1;
    _switchBrowse(forceRefresh: refresh);
  }

  Future<void> _openWorkshopId(String id) async {
    if (lookingUpId) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    lookingUpId = true;
    try {
      final item = await repo.lookupItem(id, CancelToken());
      if (!mounted) return;
      if (item == null) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('未找到该作品，可能已下架或不是 Wallpaper Engine 作品'),
          ),
        );
        return;
      }
      await navigator.push(
        MaterialPageRoute(builder: (_) => Details(item, repo)),
      );
    } on Exception {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('查询失败，请检查网络后重试')),
        );
      }
    } finally {
      lookingUpId = false;
    }
  }

  void applyFilters(Filters value, {Ranking? ranking}) {
    FocusScope.of(context).unfocus();
    final changed =
        browseCacheKey(search.text, value, ranking ?? sort) != _group;
    if (changed) _saveCurrentCache();
    query = search.text.trim();
    filters = value;
    if (!_canSortSize) _sizeAscending = null;
    if (ranking != null) sort = ranking;
    unawaited(saveBrowseFilters(filters, sort));
    if (!changed && items.isNotEmpty && error == null) return;
    currentPage = 1;
    totalPages = 1;
    _switchBrowse();
  }

  bool get _canSortSize =>
      _paged &&
      filters.inGroup(types).length == 1 &&
      filters.selected.contains('Video');

  List<WorkshopItem> _displayItems() {
    final ascending = _sizeAscending;
    if (ascending == null) return items;
    final indexed = items.indexed.toList();
    indexed.sort((a, b) {
      final x = a.$2.fileSize;
      final y = b.$2.fileSize;
      if ((x <= 0) != (y <= 0)) return x <= 0 ? 1 : -1;
      if (x == y || x <= 0) return a.$1.compareTo(b.$1);
      return ascending ? x.compareTo(y) : y.compareTo(x);
    });
    return [for (final entry in indexed) entry.$2];
  }

  Future<void> adjust() async {
    final value = await showModalBottomSheet<Filters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FilterSheet(filters),
    );
    if (value != null && mounted) applyFilters(value);
  }

  Future<void> openSubscriptions() async {
    FocusScope.of(context).unfocus();
    previewPriority.clearGrid();
    final next = await Navigator.push<Filters>(
      context,
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => SubscriptionsPage(repo, filters),
      ),
    );
    if (mounted && next != null && next != filters) applyFilters(next);
  }

  Future<void> openFavorites() async {
    FocusScope.of(context).unfocus();
    previewPriority.clearGrid();
    final next = await Navigator.push<Filters>(
      context,
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) =>
            SubscriptionsPage(repo, filters, favorites: true),
      ),
    );
    if (mounted && next != null && next != filters) applyFilters(next);
  }

  @override
  Widget build(BuildContext context) {
    final initial = loading && items.isEmpty;
    final display = _displayItems();
    final selecting = selected.isNotEmpty;
    final orientation = MediaQuery.orientationOf(context);
    final landscape = orientation == Orientation.landscape;
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal -
        32;
    final columns = browseGridColumns(
      width: width,
      orientation: orientation,
      portraitColumns: browseLayoutSettings.value.portraitColumns,
      landscapeColumns: browseLayoutSettings.value.landscapeColumns,
    );
    final controls = BrowseControls(
      search: search,
      submit: submit,
      adjust: adjust,
      filters: filters,
      openSubscriptions: openSubscriptions,
      openFavorites: openFavorites,
      sortOptions: [
        for (final r in Ranking.values) r.label,
        if (_canSortSize) ...['本页体积从小到大', '本页体积从大到小'],
      ],
      sortIndex: switch (_sizeAscending) {
        null => sort.index,
        true => Ranking.values.length,
        false => Ranking.values.length + 1,
      },
      shortLabel: _sizeAscending != null
          ? (_sizeAscending! ? '体积升序' : '体积降序')
          : switch (sort) {
              Ranking.year => '近一年热门',
              Ranking.month => '近一月热门',
              Ranking.week => '近一周热门',
              Ranking.day => '近一天热门',
              _ => null,
            },
      showSearch: !landscape,
      changeSort: (index) {
        if (index >= Ranking.values.length) {
          if (!_canSortSize) return;
          previewPriority.clearGrid();
          setState(() => _sizeAscending = index == Ranking.values.length);
          if (scroll.hasClients) scroll.jumpTo(0);
          return;
        }
        if (_sizeAscending != null) {
          previewPriority.clearGrid();
          setState(() => _sizeAscending = null);
        }
        final r = Ranking.values[index];
        if (r != sort) applyFilters(filters, ranking: r);
      },
      changeFilters: applyFilters,
    );
    final showPageDock =
        _paged && !selecting && (items.isNotEmpty || totalPages > 1);
    final canvas = Theme.of(context).colorScheme.surfaceContainerLowest;
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && selecting && !sending) setState(selected.clear);
      },
      child: Scaffold(
        backgroundColor: canvas,
        floatingActionButton: showBackToTop
            ? Padding(
                padding: EdgeInsets.only(
                  bottom: showPageDock ? WorkshopPageDock.occupiedHeight : 0,
                ),
                child: FloatingActionButton.small(
                  tooltip: '回到顶部',
                  onPressed: () => scroll.animateTo(
                    0,
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                  ),
                  child: const Icon(Icons.arrow_upward_rounded),
                ),
              )
            : null,
        body: SafeArea(
          child: Stack(
            children: [
              LightCurtainRefresh(
                onRefresh: () async {
                  browseCache.remove(_cacheKey);
                  await load(reset: true);
                  if (mounted && error != null) throw StateError(error!);
                },
                child: CustomScrollView(
                  controller: scroll,
                  scrollCacheExtent: const ScrollCacheExtent.viewport(2),
                  physics: const AlwaysScrollableScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    ...browseHeader(
                      context,
                      controls: controls,
                      hasDownloads: hasDownloads,
                      selectedCount: selected.length,
                      sending: sending,
                      clearSelection: () => setState(selected.clear),
                      downloadSelected: downloadSelected,
                    ),
                    if (initial || items.isNotEmpty)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          landscape ? 3 : 0,
                          16,
                          0,
                        ),
                        sliver: SliverGrid.builder(
                          gridDelegate: WorkshopGrid(
                            items.length,
                            columns,
                            landscape,
                            (first, last, ahead) => previewPriority.update(
                              display,
                              first,
                              last,
                              ahead,
                            ),
                          ),
                          itemCount: initial ? 6 : items.length,
                          itemBuilder: (context, i) {
                            if (initial) return const BrowsePlaceholderCard();
                            final item = display[i];
                            final canDownload = _downloadableTypes.contains(
                              item.type,
                            );
                            return WallpaperTile(
                              item,
                              key: ValueKey(item.id),
                              compact: !landscape && columns >= 4,
                              selected: selecting && canDownload
                                  ? selected.containsKey(item.id)
                                  : null,
                              onLongPress: canDownload
                                  ? () => toggleDownload(item)
                                  : null,
                              onTap: selecting
                                  ? () => toggleDownload(item)
                                  : () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => Details(item, repo),
                                      ),
                                    ),
                            );
                          },
                        ),
                      ),
                    BrowseFooterSliver(
                      loading: loading,
                      empty: items.isEmpty,
                      more: pages.more,
                      error: error,
                      paged: _paged,
                      hasOtherPages: totalPages > 1 || currentPage > 1,
                      onRetry: () => load(reset: _paged),
                      onReset: () {
                        search.clear();
                        applyFilters(Filters());
                      },
                    ),
                  ],
                ),
              ),
              if (showPageDock)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: floatingDockBottom,
                  child: Center(
                    child: RepaintBoundary(
                      child: WorkshopPageDock(
                        currentPage: currentPage,
                        totalPages: totalPages,
                        loading: loading,
                        onPageSelected: goToPage,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
