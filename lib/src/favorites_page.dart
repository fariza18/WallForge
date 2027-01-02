import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'favorite_button.dart';
import 'models/workshop_item.dart';
import 'services/workshop_repository.dart';
import 'theme.dart';
import 'viewer.dart';
import 'workshop_tiles.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage(this.repo, {super.key});
  final WorkshopRepository repo;

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  final scroll = ScrollController();
  final items = <WorkshopItem>[];
  final loadedIds = <String>{};
  final missing = <String>{};
  late final StreamSubscription<List<String>> changes;
  List<String>? ids;
  bool _forceRemoteSession = false;
  CancelToken token = CancelToken();
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    scroll.addListener(checkMore);
    changes = favoriteChanges.stream.listen((updated) {
      if (!mounted) return;
      if (ids == null || updated.length >= ids!.length) {
        // 取消后重新收藏会移到首位，重排并复用已缓存条目。
        load(refresh: true, forceRemote: false, savedIds: updated);
        return;
      }
      final keep = updated.toSet();
      setState(() {
        ids = updated;
        loadedIds.retainAll(keep);
        missing.retainAll(keep);
        items.removeWhere((item) => !keep.contains(item.id));
      });
      checkMore();
    });
    load();
  }

  @override
  void dispose() {
    token.cancel();
    changes.cancel();
    scroll.dispose();
    super.dispose();
  }

  bool get _hasUnloaded =>
      ids != null && ids!.any((id) => !loadedIds.contains(id));

  void checkMore() {
    if (mounted &&
        !loading &&
        error == null &&
        scroll.hasClients &&
        scroll.position.extentAfter < 400 &&
        _hasUnloaded) {
      load();
    }
  }

  Future<void> load({
    bool refresh = false,
    bool forceRemote = false,
    List<String>? savedIds,
  }) async {
    if (refresh) {
      token.cancel();
      token = CancelToken();
      items.clear();
      loadedIds.clear();
      missing.clear();
      ids = savedIds;
      _forceRemoteSession = forceRemote;
    }
    final useForceRemote = forceRemote || _forceRemoteSession;
    final request = token;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await hydrateFavoriteItemCache();
      if (request.isCancelled) return;
      if (ids == null) {
        final saved = await localFavorites();
        if (request.isCancelled) return;
        ids = saved;
      }
      final batch = [
        for (final id in ids!)
          if (!loadedIds.contains(id)) id,
      ].take(50).toList();
      if (batch.isEmpty) return;
      final uncached = useForceRemote
          ? batch
          : [
              for (final id in batch)
                if (!favoriteItemCache.containsKey(id)) id,
            ];
      Map<String, WorkshopItem> fetched = const {};
      var remoteFailed = false;
      if (uncached.isNotEmpty) {
        try {
          fetched = await widget.repo.lookupItems(uncached, request);
          if (request.isCancelled) return;
          for (final entry in fetched.entries) {
            favoriteItemCache[entry.key] = entry.value;
          }
          if (fetched.isNotEmpty) {
            unawaited(persistFavoriteItems(fetched.values));
          }
          if (useForceRemote) {
            final evicted = <String>[];
            for (final id in uncached) {
              if (!fetched.containsKey(id)) {
                favoriteItemCache.remove(id);
                evicted.add(id);
              }
            }
            if (evicted.isNotEmpty) unawaited(evictFavoriteItems(evicted));
          }
        } on Exception {
          if (request.isCancelled) return;
          remoteFailed = true;
        }
      }
      var added = 0;
      for (final id in batch) {
        if (!ids!.contains(id)) continue;
        if (loadedIds.contains(id)) continue;
        final cached = favoriteItemCache[id];
        final item = useForceRemote && !remoteFailed
            ? fetched[id]
            : (cached ?? fetched[id]);
        if (item == null) {
          if (remoteFailed) continue;
          missing.add(id);
        }
        loadedIds.add(id);
        items.add(
          item ?? WorkshopItem.fromSteam({'publishedfileid': id}, const {}),
        );
        added++;
      }
      if (remoteFailed) {
        error = added > 0 ? '部分收藏离线暂无法更新，请检查网络' : '无法加载收藏，请检查网络';
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => checkMore());
      }
    } on Exception {
      if (!request.isCancelled) {
        error = ids == null ? '无法读取本地收藏' : '无法加载收藏，请检查网络';
      }
    } finally {
      if (!request.isCancelled) setState(() => loading = false);
    }
  }

  Future<void> remove(String id) async {
    try {
      await localFavorites(id: id, saved: false);
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法取消收藏，请重试')));
      }
    }
  }

  Widget? unavailable(WorkshopItem item) {
    if (!missing.contains(item.id)) return null;
    return Card(
      child: TextButton(
        onPressed: () => remove(item.id),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('暂不可用\nID ${item.id}\n取消收藏', textAlign: TextAlign.center),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('我的收藏'), centerTitle: true),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () => load(refresh: true, forceRemote: true),
        child: CustomScrollView(
          controller: scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (items.isNotEmpty)
              WorkshopTiles(
                items: items,
                unavailable: unavailable,
                open: (item) => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => Details(item, widget.repo)),
                ),
              ),
            if (!loading && error == null && items.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: StatusView(
                  Icons.favorite_border_rounded,
                  '在作品详情点爱心，收藏到这台设备',
                  '返回浏览',
                  () => Navigator.pop(context),
                ),
              )
            else
              SliverToBoxAdapter(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: loading
                        ? const CircularProgressIndicator()
                        : error != null
                        ? TextButton(
                            onPressed: load,
                            child: Text('$error，点此重试'),
                          )
                        : items.length < (ids?.length ?? 0)
                        ? TextButton(onPressed: load, child: const Text('加载更多'))
                        : Text('共 ${items.length} 件收藏'),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
