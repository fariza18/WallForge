import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';

import '../filters.dart';
import '../models/workshop_item.dart';
import 'app_log.dart';
import 'workshop_repository.dart';

String browseCacheKey(String query, Filters filters, Ranking sort) {
  final tags = filters.selected.toList()..sort();
  return '${query.trim()}\u0000${sort.name}\u0000${filters.mobileOnly ? 1 : 0}\u0000${tags.join('|')}';
}

String browsePageKey(String group, int page, int perPage) =>
    '$group\u0000p$page\u0000n$perPage';

class BrowsePageSnapshot {
  BrowsePageSnapshot({
    required List<WorkshopItem> items,
    required this.next,
    required this.last,
    required this.emptyPages,
    required this.scrollOffset,
    required this.savedAt,
    this.group,
  }) : items = List<WorkshopItem>.unmodifiable(items);

  final List<WorkshopItem> items;
  final int next;
  final String? group;
  int? last;
  final int emptyPages;
  final double scrollOffset;
  final DateTime savedAt;

  WorkshopPages restore(WorkshopRepository repo, int perPage) => WorkshopPages(
    repo,
    next: next,
    lastPage: last,
    emptyPages: emptyPages,
    perPage: perPage,
  );
}

class WorkshopBrowseCache {
  WorkshopBrowseCache({
    this.maxEntries = 8,
    this.ttl = const Duration(minutes: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final int maxEntries;
  final Duration ttl;
  final DateTime Function() _clock;
  final _entries = <String, BrowsePageSnapshot>{};

  BrowsePageSnapshot? get(String key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    if (_clock().difference(entry.savedAt) > ttl) return null;
    _entries[key] = entry;
    return entry;
  }

  void put(String key, BrowsePageSnapshot entry) {
    if (entry.items.isEmpty) return;
    _entries.remove(key);
    _entries[key] = entry;
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void save(
    String key,
    List<WorkshopItem> items,
    WorkshopPages pages,
    double scrollOffset, {
    String? group,
  }) => put(
    key,
    BrowsePageSnapshot(
      items: items,
      next: pages.next,
      last: pages.lastPage,
      emptyPages: pages.emptyPages,
      scrollOffset: scrollOffset,
      savedAt: _clock(),
      group: group,
    ),
  );

  void updateLastPage(String group, int last) {
    _entries.removeWhere((_, entry) {
      if (entry.group != group) return false;
      if (entry.next - 1 > last) return true;
      entry.last = last;
      return false;
    });
  }

  void remove(String key) => _entries.remove(key);

  void clear() => _entries.clear();
}

// Only the next page can be read out. A faster second response waits here, not in the grid.
class WorkshopPages {
  WorkshopPages(
    this.repo, {
    this.next = 1,
    this.lastPage,
    this.emptyPages = 0,
    this.perPage = 50,
  });

  final WorkshopRepository repo;
  final int perPage;
  final _pending = <int, ({CancelToken token, Future<_Response> future})>{};
  int next;
  int? lastPage;
  int emptyPages;
  double _secondsPerPage = 1.5, _speed = 0, _lastOffset = 0;
  Duration? _lastScroll;
  Stopwatch? _waiting;
  bool get more => lastPage == null || next <= lastPage!;
  bool get canPrefetch => more && emptyPages < 3;

  void scrolled(ScrollMetrics position, Duration now) {
    final elapsed = (now - (_lastScroll ?? now)).inMilliseconds;
    if (elapsed > 400 || position.pixels < _lastOffset) _speed = 0;
    if (elapsed > 0 && elapsed <= 400 && position.viewportDimension > 0) {
      final delta =
          (position.pixels - _lastOffset) / position.viewportDimension;
      _speed = _speed * .7 + (delta * 1000 / elapsed).clamp(0.0, 8.0) * .3;
    }
    _lastOffset = position.pixels;
    _lastScroll = now;
    if (next > 1 &&
        canPrefetch &&
        position.extentAfter <= 60 &&
        position.pixels > 0) {
      _waiting ??= Stopwatch()..start();
    } else {
      _waiting = null;
    }
  }

  double _recentSpeed(Duration now) =>
      _lastScroll != null && (now - _lastScroll!).inMilliseconds < 500
      ? _speed
      : 0;

  bool fastScrolling(Duration now) => _recentSpeed(now) >= 2;

  double screensAhead(Duration now) =>
      (2 + _recentSpeed(now) * (_secondsPerPage + .6)).clamp(4.0, 10.0);

  void cancel() {
    _waiting = null;
    for (final entry in _pending.values) {
      entry.token.cancel();
    }
    _pending.clear();
  }

  void start(
    String query,
    Filters filters,
    Ranking sort, {
    double? screens,
    bool ahead = false,
  }) {
    if (ahead && !_pending.containsKey(next)) return;
    final page = ahead ? next + 1 : next;
    if (_pending.containsKey(page) || _pending.length >= 2) return;
    if (page > next && (!repo.canPipeline || page > (lastPage ?? 2))) return;
    if (screens != null) {
      logEvent(LogEvent.prefetch, page: page, count: (screens * 10).round());
    }
    final token = CancelToken();
    Future<_Response> request() async {
      final timer = Stopwatch()..start();
      try {
        final result = await repo.browse(
          query,
          filters,
          sort,
          page,
          token,
          perPage: perPage,
        );
        return (result: result, error: null, timer: timer..stop());
      } catch (error) {
        return (result: null, error: error, timer: timer..stop());
      }
    }

    _pending[page] = (token: token, future: request());
  }

  Future<void> append(int Function(Results) add) async {
    final current = _pending[next]!;
    final response = await current.future;
    if (current.token.isCancelled) return;
    _pending.remove(next);
    final timer = response.timer;
    if (response.error != null) {
      cancel();
      logEvent(
        LogEvent.browse,
        page: next,
        error: response.error,
        timer: timer,
      );
      throw response.error!;
    }
    final result = response.result!;
    final added = add(result);
    logEvent(LogEvent.browse, page: next, count: added, timer: timer);
    _secondsPerPage = (_secondsPerPage * .5 + timer.elapsedMilliseconds / 2000)
        .clamp(.5, 5.0);
    if (added > 0 && _waiting != null) {
      logEvent(LogEvent.waitForPage, page: next, timer: _waiting);
      _waiting = null;
    }
    emptyPages = added == 0 ? emptyPages + 1 : 0;
    lastPage = result.pages;
    next++;
    if (!canPrefetch) cancel();
  }
}

typedef _Response = ({Results? result, Object? error, Stopwatch timer});
