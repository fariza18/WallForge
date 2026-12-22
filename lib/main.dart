import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:media_kit/media_kit.dart';

import 'src/browse_controls.dart';
import 'src/cover.dart';
import 'src/downloads.dart';
import 'src/theme.dart';
import 'src/filters.dart';
import 'src/models/workshop_item.dart';
import 'src/services/workshop_repository.dart';
import 'src/services/workshop_pages.dart';
import 'src/services/app_log.dart';
import 'src/services/image_cache.dart';
import 'src/services/bridge.dart';
import 'src/viewer.dart';
import 'src/settings_page.dart';
import 'src/layout_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _registerNativeLicenses();
  installErrorLogging();
  PaintingBinding.instance.imageCache
    ..maximumSize = 160
    ..maximumSizeBytes = 64 << 20;
  await loadThemeMode();
  await loadBrowseLayoutSettings();
  final saved = await loadBrowseFilters();
  MediaKit.ensureInitialized();
  startBridge();
  runApp(WallForgeApp(saved: saved));
  WidgetsBinding.instance.addPostFrameCallback((_) => logEvent(LogEvent.ready));
}

class WallForgeApp extends StatelessWidget {
  const WallForgeApp({super.key, this.saved});
  final BrowseFilters? saved;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: themeMode,
    builder: (context, mode, _) => MaterialApp(
      title: '轻幕',
      debugShowCheckedModeBanner: false,
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: wallForgeTheme(Brightness.light),
      darkTheme: wallForgeTheme(Brightness.dark),
      themeMode: mode,
      builder: (context, child) {
        final brightness = switch (mode) {
          ThemeMode.light => Brightness.light,
          ThemeMode.dark => Brightness.dark,
          ThemeMode.system => MediaQuery.platformBrightnessOf(context),
        };
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBars(brightness),
          child: child!,
        );
      },
      home: WorkshopHomePage(saved: saved),
    ),
  );
}

class WorkshopHomePage extends StatefulWidget {
  const WorkshopHomePage({super.key, this.repository, this.saved});
  final WorkshopRepository? repository;
  final BrowseFilters? saved;
  @override
  State<WorkshopHomePage> createState() => _HomeState();
}

class _HomeState extends State<WorkshopHomePage> {
  late final repo = widget.repository ?? WorkshopRepository();
  final search = TextEditingController(), scroll = ScrollController();
  final items = <WorkshopItem>[];
  final itemIds = <String>{};
  final selected = <String, WorkshopItem>{};
  bool sending = false;
  bool hasDownloads = downloads(snapshot.value).isNotEmpty;
  String query = '';
  late Filters filters = widget.saved?.filters ?? Filters();
  late Ranking sort = widget.saved?.sort ?? Ranking.year;
  late WorkshopPages pages = WorkshopPages(repo);
  final browseCache = WorkshopBrowseCache();
  bool loading = false;
  bool showBackToTop = false;
  String? error;
  String? lastAuth;

  String get _cacheKey => browseCacheKey(query, filters, sort);

  void _saveCurrentCache() {
    if (items.isEmpty || error != null) return;
    browseCache.save(
      _cacheKey,
      items,
      pages,
      scroll.hasClients ? scroll.offset : 0,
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
    if (lastAuth != null && auth != lastAuth) browseCache.clear();
    lastAuth = auth;
    final active = downloads(snapshot.value).isNotEmpty;
    if (hasDownloads != active) setState(() => hasDownloads = active);
    if (loading && pages.next == 1 && snapshot.value['auth'] == 'ready') {
      checkAheadAfterLayout();
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  void onScroll() {
    if (!scroll.hasClients) return;
    pages.scrolled(
      scroll.position,
      WidgetsBinding.instance.currentSystemFrameTimeStamp,
    );
    final show = scroll.offset > 700;
    if (show != showBackToTop) {
      setState(() => showBackToTop = show);
    }
    loadAhead();
  }

  void loadAhead() {
    if (!pages.canPrefetch ||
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
    final current = pages;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pages == current) loadAhead();
    });
  }

  void updateLayout() {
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
    if (sending || !const ['Video', 'Scene', 'Web'].contains(item.type)) return;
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
      pages = WorkshopPages(repo);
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
        _saveCurrentCache();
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
    final restored = WorkshopPages(
      repo,
      next: cached.next,
      lastPage: cached.last,
      emptyPages: cached.emptyPages,
    );
    setState(() {
      items
        ..clear()
        ..addAll(cached.items);
      itemIds
        ..clear()
        ..addAll(cached.items.map((item) => item.id));
      pages = restored;
      loading = false;
      error = null;
      showBackToTop = cached.scrollOffset > 700;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || pages != restored) return;
      final target = cached.scrollOffset.clamp(
        0.0,
        scroll.position.maxScrollExtent,
      );
      if (scroll.offset != target) {
        scroll.jumpTo(target);
      } else if (pages.canPrefetch) {
        loadAhead();
      }
    });
  }

  void submit() {
    FocusScope.of(context).unfocus();
    final previousKey = _cacheKey;
    _saveCurrentCache();
    query = search.text.trim();
    _switchBrowse(forceRefresh: _cacheKey == previousKey);
  }

  void applyFilters(Filters value, {Ranking? ranking}) {
    FocusScope.of(context).unfocus();
    final previousKey = _cacheKey;
    _saveCurrentCache();
    query = search.text.trim();
    filters = value;
    if (ranking != null) sort = ranking;
    unawaited(saveBrowseFilters(filters, sort));
    if (_cacheKey == previousKey && items.isNotEmpty && error == null) return;
    _switchBrowse();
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

  @override
  Widget build(BuildContext context) {
    final initial = loading && items.isEmpty;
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
      sort: sort,
      showSearch: !landscape,
      changeSort: (r) {
        if (r == sort) return;
        applyFilters(filters, ranking: r);
      },
      changeFilters: applyFilters,
    );
    final inline =
        landscape &&
        !hasDownloads &&
        width >= 700 &&
        MediaQuery.textScalerOf(context).scale(16) <= 18 &&
        controls.extraLabels.isEmpty;
    final status = DownloadStatus(onTap: () => showDownloads(context));
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && selecting && !sending) setState(selected.clear);
      },
      child: Scaffold(
        floatingActionButton: showBackToTop
            ? FloatingActionButton.small(
                tooltip: '回到顶部',
                onPressed: () => scroll.animateTo(
                  0,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                ),
                child: const Icon(Icons.arrow_upward_rounded),
              )
            : null,
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: () {
              browseCache.remove(_cacheKey);
              return load(reset: true);
            },
            child: CustomScrollView(
              controller: scroll,
              scrollCacheExtent: const ScrollCacheExtent.viewport(2),
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverAppBar(
                  pinned: selecting || hasDownloads,
                  floating: true,
                  snap: true,
                  primary: false,
                  titleSpacing: 12,
                  toolbarHeight: landscape ? 48 : 52,
                  leading: selecting
                      ? IconButton(
                          tooltip: '退出多选',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: sending
                              ? null
                              : () => setState(selected.clear),
                        )
                      : null,
                  title: selecting
                      ? Text(
                          '已选 ${selected.length} 项',
                          style: const TextStyle(fontSize: 16),
                        )
                      : landscape
                      ? Row(
                          children: [
                            Flexible(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 292,
                                ),
                                child: BrowseSearch(
                                  search: search,
                                  submit: submit,
                                  adjust: adjust,
                                  compact: true,
                                ),
                              ),
                            ),
                            if (hasDownloads) ...[
                              const SizedBox(width: 10),
                              Flexible(child: status),
                            ],
                            if (inline) ...[
                              const SizedBox(width: 12),
                              SizedBox(width: 326, child: controls),
                            ],
                          ],
                        )
                      : Row(
                          children: [
                            Icon(
                              Icons.blur_on_rounded,
                              size: 27,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            if (width >= 330 || !hasDownloads)
                              const Text(
                                '轻幕',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 20,
                                  letterSpacing: 1,
                                ),
                              ),
                            if (hasDownloads) ...[
                              const SizedBox(width: 10),
                              Expanded(child: status),
                            ],
                          ],
                        ),
                  actions: selecting
                      ? [
                          TextButton.icon(
                            onPressed: sending ? null : downloadSelected,
                            icon: const Icon(Icons.download_rounded),
                            label: const Text('下载'),
                          ),
                          const SizedBox(width: 8),
                        ]
                      : [
                          IconButton(
                            tooltip: '设置',
                            icon: const Icon(Icons.settings_outlined),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const SettingsPage(),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '本地库',
                            icon: const Icon(Icons.video_library_outlined),
                            onPressed: () => showDownloads(context),
                          ),
                          ValueListenableBuilder(
                            valueListenable: snapshot,
                            builder: (context, s, _) => IconButton(
                              tooltip: 'Steam 账号',
                              onPressed: () => account(context),
                              icon: SteamAvatar(s),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                ),
                if (!inline && !selecting)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverToBoxAdapter(child: controls),
                  ),
                if (initial || items.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, landscape ? 3 : 0, 16, 0),
                    sliver: SliverGrid.builder(
                      gridDelegate: WorkshopGrid(
                        items.length,
                        columns,
                        landscape,
                        (first, last, ahead) =>
                            previewPriority.update(items, first, last, ahead),
                      ),
                      itemCount: initial ? 6 : items.length,
                      itemBuilder: (context, i) {
                        if (initial) return const BrowsePlaceholderCard();
                        final item = items[i];
                        return WallpaperTile(
                          item,
                          key: ValueKey(item.id),
                          compact: !landscape && columns >= 4,
                          selected:
                              selecting &&
                                  const [
                                    'Video',
                                    'Scene',
                                    'Web',
                                  ].contains(item.type)
                              ? selected.containsKey(item.id)
                              : null,
                          onLongPress:
                              const [
                                'Video',
                                'Scene',
                                'Web',
                              ].contains(item.type)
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
                  onRetry: load,
                  onReset: () {
                    search.clear();
                    applyFilters(Filters());
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _registerNativeLicenses() {
  LicenseRegistry.addLicense(() async* {
    final lgpl21 = await rootBundle.loadString('LICENSES/LGPL-2.1.txt');
    final lgpl30 = await rootBundle.loadString('LICENSES/LGPL-3.0.txt');
    final gpl30 = await rootBundle.loadString('LICENSES/GPL-3.0.txt');
    yield LicenseEntryWithLineBreaks(
      const ['mpv (libmpv.so)', 'media_kit_libs_android_video'],
      'Built without GPL encoders (-Dgpl=false) via media_kit_libs_android_video (native build v1.1.7).\n'
      'Upstream sources: https://github.com/mpv-player/mpv and '
      'https://github.com/media-kit/libmpv-android-video-build\n\n'
      '$lgpl21',
    );
    yield LicenseEntryWithLineBreaks(
      const ['FFmpeg (via libmpv.so)', 'media_kit_libs_android_video'],
      'Built without GPL encoders (--disable-gpl --enable-version3) via media_kit_libs_android_video (native build v1.1.7).\n'
      'Upstream sources: https://github.com/FFmpeg/FFmpeg and '
      'https://github.com/media-kit/libmpv-android-video-build\n\n'
      '$lgpl30\n\n$gpl30',
    );
  });
}
