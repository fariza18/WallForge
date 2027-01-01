import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'cover.dart';
import 'layout_settings.dart';
import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'services/workshop_repository.dart';
import 'subscription_button.dart';
import 'theme.dart';
import 'viewer.dart';

class AuthorPage extends StatefulWidget {
  const AuthorPage(this.repo, this.authorId, this.authorName, {super.key});
  final WorkshopRepository repo;
  final String authorId;
  final String authorName;

  @override
  State<AuthorPage> createState() => _AuthorPageState();
}

class _AuthorPageState extends State<AuthorPage> {
  final search = TextEditingController();
  final scroll = ScrollController();
  final items = <String, WorkshopItem>{};
  final visible = <WorkshopItem>[];
  CancelToken token = CancelToken();
  bool loading = false;
  bool more = true;
  bool backToTop = false;
  int next = 1;
  String? error;
  String query = '';
  Set<String> downloaded = {};
  final subscribed = <String, bool>{};
  late final StreamSubscription<SubscriptionChange> changes;

  bool get _canCheckSubscriptions => ownershipBlock(snapshot.value) == null;

  @override
  void initState() {
    super.initState();
    scroll.addListener(_onScroll);
    snapshot.addListener(_onSnapshot);
    libraryRevision.addListener(_loadLibrary);
    changes = subscriptionChanges.listen(_onSubscriptionChange);
    _loadLibrary();
    _load();
  }

  @override
  void dispose() {
    token.cancel();
    scroll.dispose();
    search.dispose();
    snapshot.removeListener(_onSnapshot);
    libraryRevision.removeListener(_loadLibrary);
    changes.cancel();
    super.dispose();
  }

  Future<void> _loadLibrary() async {
    try {
      final rows = await library();
      if (!mounted) return;
      setState(() => downloaded = {for (final row in rows) '${row['id']}'});
    } on PlatformException {
      // 读取本地库失败只是不显示「已下载」角标，不影响作品列表。
    }
  }

  void _onSubscriptionChange(SubscriptionChange change) {
    if (!mounted) return;
    setState(() => subscribed[change.id] = change.subscribed);
  }

  void _onSnapshot() {
    if (!mounted || !_canCheckSubscriptions) return;
    if (items.keys.every(subscribed.containsKey)) return;
    unawaited(_loadSubscriptionStatus());
  }

  void _onScroll() {
    final show = scroll.offset > 700;
    if (backToTop != show) setState(() => backToTop = show);
    if (scroll.position.extentAfter < 500 && error == null) _load();
  }

  bool _matches(WorkshopItem item) =>
      query.isEmpty ||
      item.title.toLowerCase().contains(query) ||
      item.id.contains(query);

  void _filter() {
    final value = search.text.trim().toLowerCase();
    setState(() {
      query = value;
      visible
        ..clear()
        ..addAll(items.values.where(_matches));
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> _load() async {
    if (loading || !more) return;
    final request = token;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await widget.repo.authorWorks(
        widget.authorId,
        next,
        request,
      );
      if (request.isCancelled) return;
      next++;
      more = next <= result.pages;
      for (final item in result.items) {
        if (items.containsKey(item.id)) continue;
        items[item.id] = item;
        if (_matches(item)) visible.add(item);
      }
      unawaited(_loadSubscriptionStatus());
    } on Exception catch (e) {
      if (request.isCancelled) return;
      error = e is PlatformException && e.message != null
          ? e.message
          : '无法读取作者作品，请检查网络后重试';
    } finally {
      if (!request.isCancelled) setState(() => loading = false);
    }
  }

  Future<void> _refresh() async {
    token.cancel();
    token = CancelToken();
    items.clear();
    visible.clear();
    subscribed.clear();
    next = 1;
    more = true;
    error = null;
    if (scroll.hasClients) scroll.jumpTo(0);
    await _load();
  }

  Future<void> _loadSubscriptionStatus() async {
    if (!_canCheckSubscriptions) return;
    final pending = items.keys.where((id) => !subscribed.containsKey(id));
    final ids = pending.toList();
    for (var i = 0; i < ids.length; i += 100) {
      final batch = ids.sublist(i, math.min(i + 100, ids.length));
      try {
        final result = await channel.invokeMapMethod<String, dynamic>(
          'workshopSubscriptionStatuses',
          {'ids': batch},
        );
        if (!mounted || result == null) return;
        setState(() {
          for (final entry in result.entries) {
            if (entry.value is bool) {
              subscribed[entry.key] = entry.value as bool;
            }
          }
        });
      } on Exception {
        // 订阅状态角标失败不影响作品列表，下次翻页会再试。
        return;
      }
    }
  }

  Widget _badge(String label, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Text(
        label,
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final name = widget.authorName.trim();
    return ValueListenableBuilder<BrowseLayoutSettings>(
      valueListenable: browseLayoutSettings,
      builder: (context, layout, _) {
        final orientation = MediaQuery.orientationOf(context);
        final landscape = orientation == Orientation.landscape;
        final width =
            MediaQuery.sizeOf(context).width -
            MediaQuery.paddingOf(context).horizontal -
            32;
        final columns = browseGridColumns(
          width: width,
          orientation: orientation,
          portraitColumns: layout.portraitColumns,
          landscapeColumns: layout.landscapeColumns,
        );
        return Scaffold(
          backgroundColor: colors.surfaceContainerLowest,
          appBar: AppBar(
            centerTitle: true,
            title: Text(
              name.isEmpty ? '作者作品' : name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          floatingActionButton: backToTop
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
            top: false,
            child: CustomScrollView(
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: TextField(
                      controller: search,
                      textInputAction: TextInputAction.search,
                      onChanged: (_) => _filter(),
                      onSubmitted: (_) => _filter(),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: '在作者作品中搜索',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: ValueListenableBuilder(
                          valueListenable: search,
                          builder: (context, value, _) => value.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: '清除搜索',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    search.clear();
                                    _filter();
                                  },
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (visible.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, landscape ? 3 : 6, 16, 0),
                    sliver: SliverGrid.builder(
                      gridDelegate: WorkshopGrid(
                        visible.length,
                        columns,
                        landscape,
                        (_, _, _) {},
                      ),
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final item = visible[i];
                        final isSubscribed = subscribed[item.id] == true;
                        final isDownloaded = downloaded.contains(item.id);
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            WallpaperTile(
                              item,
                              key: ValueKey(item.id),
                              compact: !landscape && columns >= 4,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => Details(item, widget.repo),
                                ),
                              ),
                            ),
                            if (isSubscribed || isDownloaded)
                              Positioned(
                                top: 6,
                                left: 6,
                                child: IgnorePointer(
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isSubscribed)
                                        _badge('已订阅', const Color(0xcc1565c0)),
                                      if (isSubscribed && isDownloaded)
                                        const SizedBox(width: 4),
                                      if (isDownloaded)
                                        _badge('已下载', const Color(0xcc2e7d32)),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                _footer(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _footer() {
    if (loading && visible.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    if (error != null && items.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: StatusView(Icons.cloud_off_rounded, error!, '重试', _refresh),
      );
    }
    if (visible.isEmpty && !loading && error == null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: query.isEmpty
            ? StatusView(
                Icons.person_off_outlined,
                '该作者暂无公开作品',
                '刷新',
                _refresh,
              )
            : StatusView(Icons.search_off_rounded, '没有匹配的作品', '清除搜索', () {
                search.clear();
                _filter();
              }),
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        child: Center(
          child: error != null
              ? TextButton(onPressed: _load, child: Text('$error，点击重试'))
              : loading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : more
              ? const SizedBox.shrink()
              : Text(
                  '已显示全部 ${items.length} 个作品',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
        ),
      ),
    );
  }
}
