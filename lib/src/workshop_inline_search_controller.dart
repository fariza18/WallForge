import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models/workshop_item.dart';
import 'services/workshop_repository.dart';
import 'workshop_id.dart';
import 'workshop_inline_search.dart';

class InlineSearchController extends ChangeNotifier {
  InlineSearchController(this.repo);

  final WorkshopRepository repo;

  CancelToken? _token;
  InlineSearchKind? kind;
  String query = '';
  bool loading = false;
  String? error;
  final List<WorkshopItem> items = [];
  final Set<String> _itemIds = {};
  final List<WorkshopAuthorCandidate> authors = [];
  int _authorPage = 1;
  bool authorsHasMore = false;
  bool authorsLoadingMore = false;
  String? authorsMoreError;
  WorkshopAuthorCandidate? author;
  String? _resolvedSteamId;
  int _authorWorksPage = 1;
  bool authorWorksMore = true;
  bool authorFallback = false;
  bool _disposed = false;

  bool get active => kind != null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void cancelPending({bool notify = true}) {
    _token?.cancel();
    _token = null;
    if (loading && items.isEmpty && authors.isEmpty) {
      _resetFields();
      if (notify) _notify();
    } else if (loading || authorsLoadingMore) {
      loading = false;
      authorsLoadingMore = false;
      if (notify) _notify();
    }
  }

  void _resetFields() {
    _token?.cancel();
    _token = null;
    kind = null;
    query = '';
    loading = false;
    error = null;
    items.clear();
    _itemIds.clear();
    authors.clear();
    _authorPage = 1;
    authorsHasMore = false;
    authorsLoadingMore = false;
    authorsMoreError = null;
    author = null;
    _resolvedSteamId = null;
    _authorWorksPage = 1;
    authorWorksMore = true;
    authorFallback = false;
  }

  void clear() {
    final wasActive = active || _token != null;
    _resetFields();
    if (wasActive) _notify();
  }

  Future<void> runIdSearch(String raw) async {
    final id = parseWorkshopId(raw);
    _resetFields();
    if (id == null) {
      kind = InlineSearchKind.id;
      query = raw;
      error = '请输入有效的数字工坊 ID';
      _notify();
      return;
    }
    final token = CancelToken();
    _token = token;
    kind = InlineSearchKind.id;
    query = id;
    loading = true;
    _notify();
    try {
      final item = await repo.lookupItem(id, token);
      if (_disposed || token.isCancelled || _token != token) return;
      loading = false;
      if (item == null) {
        error = '找不到公开的 Wallpaper Engine 作品';
      } else {
        items.add(item);
        _itemIds.add(item.id);
      }
      _notify();
    } on Exception {
      if (_disposed || token.isCancelled || _token != token) return;
      loading = false;
      error = '查询工坊失败，请检查网络后重试';
      _notify();
    }
  }

  Future<void> runAuthorSearch(String raw) async {
    if (isSteamId64(raw)) {
      await selectAuthor(
        WorkshopAuthorCandidate(name: '作者 $raw', steamId: raw),
        fromCandidates: false,
      );
      return;
    }
    _resetFields();
    final token = CancelToken();
    _token = token;
    kind = InlineSearchKind.authorCandidates;
    query = raw;
    loading = true;
    _notify();
    try {
      final result = await repo.searchAuthors(raw, 1, token);
      if (_disposed || token.isCancelled || _token != token) return;
      if (result.authors.isEmpty) {
        loading = false;
        error = '未找到匹配的 Steam 作者';
        _notify();
        return;
      }
      if (result.authors.length == 1 && !result.hasMore) {
        await selectAuthor(result.authors.single, fromCandidates: false);
        return;
      }
      loading = false;
      authors.addAll(result.authors);
      _authorPage = 1;
      authorsHasMore = result.hasMore;
      _notify();
    } on Exception catch (e) {
      if (_disposed || token.isCancelled || _token != token) return;
      loading = false;
      error = e is FormatException ? e.message : '搜索作者失败，请检查网络后重试';
      _notify();
    }
  }

  Future<void> loadMoreAuthors() async {
    if (authorsLoadingMore || !authorsHasMore) return;
    final token = _token ?? CancelToken();
    _token = token;
    authorsLoadingMore = true;
    authorsMoreError = null;
    _notify();
    try {
      final next = await repo.searchAuthors(query, _authorPage + 1, token);
      if (_disposed || token.isCancelled || _token != token) return;
      _authorPage++;
      authorsHasMore = next.hasMore;
      authors.addAll(next.authors);
    } on Exception {
      if (_disposed || token.isCancelled || _token != token) return;
      authorsMoreError = '加载更多作者失败，请重试';
    } finally {
      if (!_disposed && !token.isCancelled && _token == token) {
        authorsLoadingMore = false;
        _notify();
      }
    }
  }

  Future<void> selectAuthor(
    WorkshopAuthorCandidate target, {
    bool fromCandidates = true,
  }) async {
    final keptAuthors = fromCandidates
        ? List<WorkshopAuthorCandidate>.of(authors)
        : const <WorkshopAuthorCandidate>[];
    final keptQuery = query;
    final keptPage = _authorPage;
    final keptHasMore = authorsHasMore;
    _resetFields();
    final token = CancelToken();
    _token = token;
    kind = InlineSearchKind.authorWorks;
    query = keptQuery;
    authors.addAll(keptAuthors);
    _authorPage = keptPage;
    authorsHasMore = keptHasMore;
    author = target;
    _resolvedSteamId = target.steamId;
    loading = true;
    _authorWorksPage = 1;
    authorWorksMore = true;
    _notify();
    await loadMoreAuthorWorks(initial: true);
  }

  Future<void> loadMoreAuthorWorks({bool initial = false}) async {
    if (!initial && (loading || !authorWorksMore)) return;
    final current = author;
    if (current == null) return;
    final token = _token ?? CancelToken();
    _token = token;
    if (!initial) {
      loading = true;
      error = null;
      _notify();
    }
    try {
      var steamId = _resolvedSteamId;
      if (steamId == null || steamId.isEmpty) {
        final vanity = current.vanity;
        if (vanity == null || vanity.isEmpty) {
          throw const FormatException('无法识别该作者的 SteamID');
        }
        steamId = await repo.resolveAuthorVanity(vanity, token);
        if (_disposed || token.isCancelled || _token != token) return;
        if (steamId == null || steamId.isEmpty) {
          throw const FormatException('无法解析该作者的 Steam 账号');
        }
        _resolvedSteamId = steamId;
      }
      final result = await repo.authorFiles(
        steamId,
        _authorWorksPage,
        token,
        continueOnWeb: authorFallback,
      );
      if (_disposed || token.isCancelled || _token != token) return;
      if (result.incomplete && !authorFallback) {
        items.clear();
        _itemIds.clear();
        _authorWorksPage = 1;
        authorFallback = true;
      }
      _authorWorksPage++;
      authorWorksMore = _authorWorksPage <= result.pages;
      for (final item in result.items) {
        if (_itemIds.add(item.id)) items.add(item);
      }
      loading = false;
      _notify();
    } on Exception catch (e) {
      if (_disposed || token.isCancelled || _token != token) return;
      loading = false;
      error = switch (e) {
        FormatException() => e.message,
        PlatformException() => e.message ?? '无法读取作者作品',
        _ => '无法加载作者作品，请检查网络后重试',
      };
      _notify();
    }
  }

  void backToAuthorCandidates() {
    if (authors.isEmpty) {
      clear();
      return;
    }
    _token?.cancel();
    _token = null;
    kind = InlineSearchKind.authorCandidates;
    loading = false;
    error = null;
    items.clear();
    _itemIds.clear();
    author = null;
    _resolvedSteamId = null;
    _authorWorksPage = 1;
    authorWorksMore = true;
    authorFallback = false;
    _notify();
  }

  Future<void> refresh() async {
    if (kind == InlineSearchKind.id) {
      await runIdSearch(query);
    } else if (kind == InlineSearchKind.authorCandidates) {
      await runAuthorSearch(query);
    } else if (kind == InlineSearchKind.authorWorks && author != null) {
      await selectAuthor(author!, fromCandidates: authors.isNotEmpty);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _token?.cancel();
    super.dispose();
  }
}
