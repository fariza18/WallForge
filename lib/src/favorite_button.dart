import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';
import 'services/bridge.dart';

final favoriteChanges = StreamController<List<String>>.broadcast();
final favoriteItemCache = <String, WorkshopItem>{};
bool _favoriteCacheHydrated = false;
Future<void>? _hydratingFavoriteCache;

void cacheFavoriteItem(WorkshopItem item) {
  favoriteItemCache[item.id] = item;
  unawaited(persistFavoriteItems([item]));
}

void clearFavoriteItemCache() {
  favoriteItemCache.clear();
  _favoriteCacheHydrated = false;
  _hydratingFavoriteCache = null;
}

Future<void> hydrateFavoriteItemCache() {
  if (_favoriteCacheHydrated) return Future.value();
  return _hydratingFavoriteCache ??= _runHydrateFavoriteItemCache();
}

Future<void> _runHydrateFavoriteItemCache() async {
  try {
    final stored = await channel.invokeMapMethod<String, String>(
      'localFavoriteCacheGet',
    );
    _favoriteCacheHydrated = true;
    if (stored == null || stored.isEmpty) return;
    for (final entry in stored.entries) {
      if (favoriteItemCache.containsKey(entry.key)) continue;
      try {
        final decoded = jsonDecode(entry.value);
        if (decoded is Map) {
          final item = WorkshopItem.fromSteam(
            Map<String, dynamic>.from(decoded),
            const {},
          );
          if (item.id == entry.key) favoriteItemCache[entry.key] = item;
        }
      } catch (_) {}
    }
  } on PlatformException {
    // 读取磁盘缓存失败时允许后续重试。
  } on MissingPluginException {
    _favoriteCacheHydrated = true;
  } finally {
    _hydratingFavoriteCache = null;
  }
}

Future<void> persistFavoriteItems(Iterable<WorkshopItem> items) async {
  final payload = <String, String>{};
  for (final item in items) {
    payload[item.id] = jsonEncode(item.toCacheJson());
  }
  if (payload.isEmpty) return;
  try {
    await channel.invokeMethod<void>('localFavoriteCachePut', {
      'items': payload,
    });
  } on PlatformException {
    // 写入缓存失败不影响主流程。
  } on MissingPluginException {
    // 测试宿主忽略持久化。
  }
}

Future<void> evictFavoriteItems(Iterable<String> ids) async {
  final payload = <String, String>{for (final id in ids) id: ''};
  if (payload.isEmpty) return;
  try {
    await channel.invokeMethod<void>('localFavoriteCachePut', {
      'items': payload,
    });
  } on PlatformException {
    // 清理缓存失败不影响主流程。
  } on MissingPluginException {
    // 测试宿主忽略持久化。
  }
}

Future<List<String>> localFavorites({String? id, bool? saved}) async {
  final ids =
      await channel.invokeListMethod<String>(
        'localFavorites',
        id == null ? null : {'id': id, 'saved': saved},
      ) ??
      const [];
  if (id != null) {
    if (saved == false) favoriteItemCache.remove(id);
    favoriteChanges.add(ids);
  }
  return ids;
}

class FavoriteButton extends StatefulWidget {
  const FavoriteButton(this.id, {super.key, this.item});
  final String id;
  final WorkshopItem? item;

  @override
  State<FavoriteButton> createState() => _FavoriteButtonState();
}

class _FavoriteButtonState extends State<FavoriteButton> {
  late final StreamSubscription<List<String>> changes;
  bool? saved;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    changes = favoriteChanges.stream.listen((ids) {
      final next = ids.contains(widget.id);
      if (mounted && next != saved) setState(() => saved = next);
    });
    update(toggleIfUnknown: false);
  }

  @override
  void dispose() {
    changes.cancel();
    super.dispose();
  }

  Future<void> update({bool toggleIfUnknown = true}) async {
    final previous = saved;
    setState(() => busy = true);
    try {
      List<String> ids;
      bool addedNow = false;
      if (previous == null) {
        ids = await localFavorites();
        if (!mounted) return;
        if (toggleIfUnknown) {
          final currentlySaved = ids.contains(widget.id);
          ids = await localFavorites(id: widget.id, saved: !currentlySaved);
          addedNow = !currentlySaved && ids.contains(widget.id);
        }
      } else {
        ids = await localFavorites(id: widget.id, saved: !previous);
        addedNow = !previous && ids.contains(widget.id);
      }
      if (addedNow && widget.item != null) {
        cacheFavoriteItem(widget.item!);
      }
      if (mounted) setState(() => saved = ids.contains(widget.id));
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法读写本地收藏，请重试')));
      }
    } on MissingPluginException {
      // 部分测试宿主没有本地存储通道。
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: switch (saved) {
      true => '取消收藏',
      false => '加入收藏',
      null => '读取收藏',
    },
    onPressed: busy ? null : update,
    icon: Icon(
      saved == true ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      color: saved == true ? Theme.of(context).colorScheme.primary : null,
    ),
  );
}
