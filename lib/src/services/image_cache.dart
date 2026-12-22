import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' show AbortableRequest, ClientException;
import 'package:http/io_client.dart';

import '../models/workshop_item.dart';
import 'app_log.dart';

const _parallel = 14;
final _defaultWorkshopImageCache = WorkshopImageCache(
  Config(
    'workshop_covers_direct',
    stalePeriod: const Duration(days: 45),
    maxNrOfCacheObjects: 600,
    fileService: _PreviewService()..concurrentFetches = _parallel,
  ),
);

class _PreviewService extends FileService {
  final _client = IOClient(
    HttpClient()..connectionTimeout = const Duration(seconds: 7),
  );

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final abort = Completer<void>();
    final request = AbortableRequest(
      'GET',
      Uri.parse(url),
      abortTrigger: abort.future,
    );
    if (headers != null) request.headers.addAll(headers);
    final timer = Timer(const Duration(seconds: 20), abort.complete);
    try {
      final response = await _client.send(request);
      // CacheManager only consumes the body on a fresh download.
      if (response.statusCode != 200 && response.statusCode != 202) {
        timer.cancel();
        await response.stream.listen(null, onError: (_) {}).cancel();
      }
      return _PreviewResponse(response, timer);
    } catch (_) {
      timer.cancel();
      rethrow;
    }
  }
}

class _PreviewResponse extends HttpGetResponse {
  _PreviewResponse(super.response, this.timer);
  final Timer timer;

  @override
  Stream<List<int>> get content async* {
    try {
      yield* super.content;
    } finally {
      timer.cancel();
    }
  }
}

final previewPriority = PreviewPriority();

class PreviewPriority {
  final _ranks = <String, int>{};
  final _details = <Object, WorkshopItem>{};
  (int, int, int, int)? _window;
  bool _down = true;

  void showDetail(Object owner, WorkshopItem? item) {
    if (item == null) {
      _details.remove(owner);
    } else {
      _details[owner] = item;
    }
    _pump();
  }

  void clearGrid() {
    _window = null;
    _down = true;
    _ranks.clear();
  }

  void update(List<WorkshopItem> items, int first, int last, int ahead) {
    final window = (first, last, items.length, ahead);
    if (_window == window) return;
    final previous = _window?.$1;
    if (previous != null && first != previous) _down = first > previous;
    _window = window;
    _ranks.clear();
    for (
      var i = (first - ahead).clamp(0, items.length);
      i < items.length && i <= last + ahead;
      i++
    ) {
      final item = items[i];
      final distance = i < first
          ? first - i
          : i > last
          ? i - last
          : 0;
      final rank = distance == 0
          ? 0
          : distance + ((i > last) == _down ? 0 : ahead);
      for (final url in [item.preview, item.previewUrl]) {
        if (rank < (_ranks[url] ?? 100000)) _ranks[url] = rank;
      }
    }
    _pump();
  }

  int rank(String url) {
    if (_details.values.any(
      (item) => item.preview == url || item.previewUrl == url,
    )) {
      return -1;
    }
    return _ranks[url] ?? 100000;
  }

  void _pump() {
    final cache = workshopImageCache;
    if (cache is WorkshopImageCache) cache.pump();
  }
}

class _PendingImage {
  _PendingImage(this.url, this.start);
  final String url;
  final Future<FileInfo> Function() start;
  final queued = Stopwatch()..start();
  final result = Completer<FileInfo>();
}

class WorkshopImageCache extends CacheManager {
  WorkshopImageCache(super.config);
  final _pending = <String, _PendingImage>{};
  final _active = <String, _PendingImage>{};

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    final timer = Stopwatch()..start();
    final id = key ?? url;
    FileInfo? cached;
    try {
      cached = await getFileFromCache(id);
    } catch (error) {
      unawaited(logEvent(LogEvent.coverCache, timer: timer, error: error));
    }
    if (cached != null) {
      unawaited(logEvent(LogEvent.coverCache, timer: timer));
      yield cached;
      if (cached.validTill.isAfter(DateTime.now())) return;
    }
    try {
      yield await downloadFile(url, key: id, authHeaders: headers);
    } catch (error) {
      if (cached == null) rethrow;
      if (error is HttpExceptionWithStatus && error.statusCode == 404) {
        await removeFile(id);
        rethrow;
      }
    }
  }

  @override
  Future<FileInfo> downloadFile(
    String url, {
    String? key,
    Map<String, String>? authHeaders,
    bool force = false,
  }) {
    final id = key ?? url;
    final existing = _active[id] ?? _pending[id];
    if (existing != null) return existing.result.future;
    final job = _PendingImage(
      url,
      () => super.downloadFile(
        url,
        key: id,
        authHeaders: authHeaders,
        force: force,
      ),
    );
    _pending[id] = job;
    pump();
    return job.result.future;
  }

  void pump() {
    while (_pending.isNotEmpty && _active.length < _parallel) {
      var next = _pending.entries.first;
      var rank = previewPriority.rank(next.value.url);
      for (final entry in _pending.entries.skip(1)) {
        final candidate = previewPriority.rank(entry.value.url);
        if (candidate < rank) {
          next = entry;
          rank = candidate;
        }
      }
      // Keep four slots for a newly visible row, even while prefetching large GIFs.
      if (rank > 0 && _active.length >= _parallel - 4) return;
      _pending.remove(next.key);
      _active[next.key] = next.value;
      unawaited(_run(next.key, next.value));
    }
  }

  Future<void> _run(String id, _PendingImage job) async {
    if (job.queued.elapsedMilliseconds >= 100) {
      unawaited(
        logEvent(
          LogEvent.coverQueue,
          count: _pending.length,
          timer: job.queued,
        ),
      );
    }
    try {
      job.result.complete(await logOperation(LogEvent.coverFetch, job.start));
    } catch (error, stack) {
      job.result.completeError(error, stack);
    } finally {
      _active.remove(id);
      pump();
    }
  }
}

BaseCacheManager? _workshopImageCacheOverride;

BaseCacheManager get workshopImageCache =>
    _workshopImageCacheOverride ?? _defaultWorkshopImageCache;

// Track preview URLs whose resized thumbnail failed so Home, Details, Fullscreen
// and local cover generation reuse the original fallback without re-requesting.
final _fallbackToOriginal = <String>{};
const _maxFallbackEntries = 200;

bool prefersOriginalPreview(String originalUrl) =>
    _fallbackToOriginal.contains(originalUrl);

void rememberOriginalPreview(String originalUrl) {
  _fallbackToOriginal.remove(originalUrl);
  _fallbackToOriginal.add(originalUrl);
  while (_fallbackToOriginal.length > _maxFallbackEntries) {
    _fallbackToOriginal.remove(_fallbackToOriginal.first);
  }
}

void clearOriginalPreview(String originalUrl) {
  _fallbackToOriginal.remove(originalUrl);
}

Future<void> discardPreview(String url) async {
  try {
    await workshopImageCache.removeFile(url);
  } catch (error) {
    await logEvent(LogEvent.cover, error: error);
  }
}

bool isPreviewNetworkError(Object error) =>
    error is ClientException ||
    error is SocketException ||
    error is TimeoutException ||
    error is TlsException ||
    (error is HttpException && error is! HttpExceptionWithStatus) ||
    (error is HttpExceptionWithStatus && error.statusCode == 429);

@visibleForTesting
void resetWorkshopImageCacheForTest([BaseCacheManager? cacheManager]) {
  previewPriority.clearGrid();
  _workshopImageCacheOverride = cacheManager;
  _fallbackToOriginal.clear();
}
