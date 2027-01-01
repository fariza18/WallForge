import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'browse_controls.dart';
import 'browse_header.dart';
import 'cover.dart';
import 'downloads.dart';
import 'filters.dart';
import 'layout_settings.dart';
import 'light_curtain_refresh.dart';
import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'services/workshop_repository.dart';
import 'subscription_button.dart';
import 'subscription_tile.dart';
import 'theme.dart';
import 'viewer.dart';

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage(
    this.repo,
    this.workshopFilters, {
    super.key,
    this.favorites = false,
  });
  final WorkshopRepository repo;
  final Filters workshopFilters;
  final bool favorites;

  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  final search = TextEditingController();
  final scroll = ScrollController();
  final items = <String, WorkshopItem>{};
  final visible = <WorkshopItem>[];
  late final StreamSubscription<SubscriptionChange> changes;
  int? session = snapshot.value['sessionRevision'];
  late Filters filters = _initialFilters();
  String query = '';
  late bool favorites = widget.favorites;
  bool byUpdate = false;
  bool hasDownloads = downloads(snapshot.value).isNotEmpty;
  bool backToTop = false;
  bool loading = false;
  bool more = true;
  int next = 1;
  String? error;
  CancelToken token = CancelToken();
  String auth = snapshot.value['auth'] ?? 'idle';
  String? blocked = ownershipBlock(snapshot.value);

  Filters _initialFilters() => Filters({
    ...Filters().selected.difference(ratings.keys.toSet()),
    ...widget.workshopFilters.inGroup(ratings),
  });

  @override
  void initState() {
    super.initState();
    snapshot.addListener(_onSnapshot);
    changes = subscriptionChanges.listen(_onChange);
    scroll.addListener(_onScroll);
    if (blocked == null) _refresh();
  }

  @override
  void dispose() {
    token.cancel();
    scroll.dispose();
    search.dispose();
    snapshot.removeListener(_onSnapshot);
    changes.cancel();
    super.dispose();
  }

  void _onSnapshot() {
    final String status = snapshot.value['auth'] ?? 'idle';
    final active = downloads(snapshot.value).isNotEmpty;
    final int? revision = snapshot.value['sessionRevision'];
    final reason = ownershipBlock(snapshot.value);
    final changed = auth != status || session != revision || reason != blocked;
    if (!changed && active == hasDownloads) return;
    setState(() {
      hasDownloads = active;
      if (!changed) return;
      if (session != revision || status == 'idle') {
        search.clear();
        query = '';
        filters = _initialFilters();
        byUpdate = false;
      }
      blocked = reason;
      session = revision;
      auth = status;
    });
    if (changed) _refresh();
  }

  void _onChange(SubscriptionChange change) {
    // 订阅变更只会影响订阅列表；收藏列表与订阅状态无关。
    if (favorites) return;
    if (!change.confirmedWrite && !items.containsKey(change.id)) return;
    if (change.subscribed) {
      if (items.containsKey(change.id)) return;
      _refresh();
      return;
    }
    if (items.remove(change.id) == null && !loading) return;
    token.cancel();
    token = CancelToken();
    loading = false;
    error = null;
    // Removing a subscription shifts one item from the next server page.
    if (more && next > 1) next--;
    setState(() => visible.removeWhere((item) => item.id == change.id));
    _checkAfterLayout();
  }

  Future<void> _refresh() async {
    token.cancel();
    token = CancelToken();
    items.clear();
    visible.clear();
    more = true;
    loading = true;
    next = 1;
    error = null;
    if (scroll.hasClients && scroll.offset != 0) scroll.jumpTo(0);
    loading = false;
    if (blocked != null) return;
    await _load();
  }

  Future<void> _load() async {
    if (blocked != null || loading || !more) return;
    final request = token;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = favorites
          ? await widget.repo.favorites(next, request)
          : await widget.repo.subscriptions(next, byUpdate, request);
      if (request.isCancelled) return;
      next++;
      more = next <= result.pages;
      for (final item in result.items) {
        if (items.containsKey(item.id)) continue;
        items[item.id] = item;
        if (_matches(item)) visible.add(item);
      }
      _checkAfterLayout();
    } on Exception catch (e) {
      if (request.isCancelled) return;
      error = e is PlatformException && e.message != null
          ? e.message
          : '无法读取订阅，请检查网络后重试';
    } finally {
      if (!request.isCancelled) setState(() => loading = false);
    }
  }

  void _onScroll() {
    final show = scroll.offset > 700;
    if (backToTop != show) setState(() => backToTop = show);
    if (scroll.position.extentAfter < 500 && error == null) _load();
  }

  void _checkAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) _onScroll();
    });
  }

  bool _matches(WorkshopItem item) =>
      (query.isEmpty ||
          item.title.toLowerCase().contains(query) ||
          item.id.contains(query)) &&
      filters.accepts(item.tags);

  void _switchMode(bool toFavorites) {
    if (favorites == toFavorites) return;
    setState(() {
      favorites = toFavorites;
      byUpdate = false;
      search.clear();
      query = '';
    });
    _refresh();
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    setState(() {
      query = search.text.trim().toLowerCase();
      visible
        ..clear()
        ..addAll(items.values.where(_matches));
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    _checkAfterLayout();
  }

  Future<void> _adjust() async {
    final value = await showModalBottomSheet<Filters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FilterSheet(filters, showMobile: false),
    );
    if (value == null || !mounted) return;
    filters = value;
    _submit();
  }

  Widget _footer() {
    if (auth != 'ready') {
      final connecting = auth == 'connecting';
      return SliverFillRemaining(
        hasScrollBody: false,
        child: StatusView(
          Icons.account_circle_outlined,
          connecting ? '正在连接 Steam…' : '登录 Steam 查看已订阅的壁纸',
          connecting
              ? '查看进度'
              : auth == 'retry'
              ? '重新连接 Steam'
              : '登录 Steam',
          () => account(context),
        ),
      );
    }
    if (blocked != null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: StatusView(
          Icons.lock_outline_rounded,
          blocked!,
          '查看账号',
          () => account(context),
        ),
      );
    }
    final noun = favorites ? '收藏' : '订阅';
    if (visible.isEmpty && !loading && !more && error == null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: items.isEmpty
            ? StatusView(
                Icons.bookmarks_outlined,
                favorites ? '暂无可查看的收藏作品' : '暂无可查看的壁纸订阅',
                '刷新',
                _refresh,
              )
            : query.isEmpty
            ? StatusView(Icons.tune_rounded, '当前筛选下没有$noun作品', '调整筛选', _adjust)
            : StatusView(Icons.search_off_rounded, '没有匹配的$noun作品', '清除搜索', () {
                search.clear();
                _submit();
              }),
      );
    }
    if (loading && query.isNotEmpty && next > 1) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(child: Text('正在搜索$noun · 已加载 ${next - 1} 页')),
        ),
      );
    }
    return BrowseFooterSliver(
      loading: loading,
      empty: visible.isEmpty,
      more: more,
      error: error,
      onRetry: _load,
      onReset: _adjust,
    );
  }

  @override
  Widget build(BuildContext context) {
    final controls = BrowseControls(
      search: search,
      showSearch: MediaQuery.orientationOf(context) != Orientation.landscape,
      submit: _submit,
      adjust: _adjust,
      filters: widget.workshopFilters,
      changeFilters: (filters) => Navigator.pop(context, filters),
      sortOptions: favorites ? const ['最近更新'] : const ['最近订阅', '最近更新'],
      sortIndex: favorites ? 0 : (byUpdate ? 1 : 0),
      changeSort: (index) {
        if (favorites || byUpdate == (index == 1)) return;
        setState(() => byUpdate = index == 1);
        _refresh();
      },
      openSubscriptions: favorites ? () => _switchMode(false) : null,
      openFavorites: favorites ? null : () => _switchMode(true),
      favorites: favorites,
    );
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
          backgroundColor: Theme.of(
            context,
          ).colorScheme.surfaceContainerLowest,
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
            child: LightCurtainRefresh(
              onRefresh: () async {
                if (blocked != null) throw StateError('无法刷新');
                await _refresh();
                if (mounted && (error != null || blocked != null)) {
                  throw StateError('无法刷新');
                }
              },
              child: CustomScrollView(
                controller: scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  ...browseHeader(
                    context,
                    controls: controls,
                    hasDownloads: hasDownloads,
                  ),
                  if (layout.subscriptionsGrid)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        landscape ? 3 : 0,
                        16,
                        0,
                      ),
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
                          final subscribedSession = session;
                          return WallpaperTile(
                            item,
                            key: ValueKey(item.id),
                            compact: !landscape && columns >= 4,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => Details(
                                  item,
                                  widget.repo,
                                  subscribedSession: subscribedSession,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final item = visible[i];
                        final subscribedSession = session;
                        return SubscriptionTile(
                          item,
                          key: ValueKey(item.id),
                          open: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => Details(
                                item,
                                widget.repo,
                                subscribedSession: subscribedSession,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  _footer(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
