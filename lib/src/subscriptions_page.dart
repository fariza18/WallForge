import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'browse_controls.dart';
import 'browse_header.dart';
import 'downloads.dart';
import 'filters.dart';
import 'layout_settings.dart';
import 'light_curtain_refresh.dart';
import 'workshop_tiles.dart';
import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'services/workshop_repository.dart';
import 'subscription_button.dart';
import 'subscription_tile.dart';
import 'theme.dart';
import 'viewer.dart';

class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage(this.repo, this.workshopFilters, {super.key});
  final WorkshopRepository repo;
  final Filters workshopFilters;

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
  bool savingLayout = false;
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
      }
      blocked = reason;
      session = revision;
      auth = status;
    });
    if (changed) _refresh();
  }

  void _onChange(SubscriptionChange change) {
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
      final result = await widget.repo.subscriptions(next, false, request);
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
    if (visible.isEmpty && !loading && !more && error == null) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: items.isEmpty
            ? StatusView(Icons.bookmarks_outlined, '暂无可查看的壁纸订阅', '刷新', _refresh)
            : query.isEmpty
            ? StatusView(Icons.tune_rounded, '当前筛选下没有订阅作品', '调整筛选', _adjust)
            : StatusView(Icons.search_off_rounded, '没有匹配的订阅作品', '清除搜索', () {
                search.clear();
                _submit();
              }),
      );
    }
    if (loading && query.isNotEmpty && next > 1) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(child: Text('正在搜索订阅 · 已加载 ${next - 1} 页')),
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
    void open(WorkshopItem item) {
      final subscribedSession = session;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              Details(item, widget.repo, subscribedSession: subscribedSession),
        ),
      );
    }

    final controls = BrowseControls(
      search: search,
      showSearch: MediaQuery.orientationOf(context) != Orientation.landscape,
      submit: _submit,
      adjust: _adjust,
      filters: widget.workshopFilters,
      changeFilters: (filters) => Navigator.pop(context, filters),
      sortOptions: const [],
      sortIndex: 0,
      changeSort: (_) {},
      trailing: ValueListenableBuilder<BrowseLayoutSettings>(
        valueListenable: browseLayoutSettings,
        builder: (context, layout, _) => IconButton(
          key: const ValueKey('subscriptions-layout-toggle'),
          tooltip: layout.subscriptionsGrid ? '切换单列列表' : '切换多列网格',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 36, height: 36),
          padding: EdgeInsets.zero,
          icon: Icon(
            layout.subscriptionsGrid
                ? Icons.view_agenda_outlined
                : Icons.grid_view_rounded,
            size: 20,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onPressed: () async {
            if (savingLayout) return;
            savingLayout = true;
            try {
              await saveBrowseLayoutSettings(
                layout.copyWith(subscriptionsGrid: !layout.subscriptionsGrid),
              );
            } on PlatformException catch (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(error.message ?? '切换视图失败')),
                );
              }
            } finally {
              savingLayout = false;
            }
          },
        ),
      ),
    );
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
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
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              ...browseHeader(
                context,
                controls: controls,
                repo: widget.repo,
                hasDownloads: hasDownloads,
              ),
              ValueListenableBuilder(
                valueListenable: browseLayoutSettings,
                builder: (_, layout, _) => layout.subscriptionsGrid
                    ? WorkshopTiles(items: visible, open: open)
                    : SliverList.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, i) {
                          final item = visible[i];
                          return SubscriptionTile(
                            item,
                            key: ValueKey(item.id),
                            open: () => open(item),
                          );
                        },
                      ),
              ),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }
}
