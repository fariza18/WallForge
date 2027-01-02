import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'services/image_cache.dart';
import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'services/app_log.dart';
import 'services/workshop_repository.dart';

Future<File?> workshopPreviewFile(String url) async {
  if (Uri.tryParse(url)?.scheme != 'https') return null;
  try {
    final manager = workshopImageCache;
    final preview = workshopPreviewUrl(url);
    final useOriginal = preview == url || prefersOriginalPreview(url);
    for (final target in [if (!useOriginal) preview, url]) {
      final cached = await manager.getFileFromCache(target);
      if (cached == null) continue;
      try {
        final file = await _validated(cached.file);
        if (file != null) return file;
      } catch (error) {
        await discardPreview(target);
      }
    }

    Future<File?> download(String target) async {
      final file = await manager.getSingleFile(target, key: target);
      try {
        return await _validated(file);
      } catch (_) {
        await discardPreview(target);
        rethrow;
      }
    }

    if (!useOriginal) {
      try {
        return await download(preview);
      } catch (error) {
        if (isPreviewNetworkError(error)) rethrow;
        rememberOriginalPreview(url);
      }
    }
    try {
      return await download(url);
    } catch (error) {
      if (!isPreviewNetworkError(error)) clearOriginalPreview(url);
      rethrow;
    }
  } catch (error) {
    logEvent(LogEvent.thumbnail, error: error);
    return null;
  }
}

Future<File?> _validated(File file) async {
  if (await file.length() > (16 << 20)) return null;
  final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    codec = await descriptor.instantiateCodec(
      targetWidth: width >= height && width > 160 ? 160 : null,
      targetHeight: height > width && height > 160 ? 160 : null,
    );
    final frame = await codec.getNextFrame();
    frame.image.dispose();
    return file;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}

Future<String?> backfillCover(
  String id, {
  String previewUrl = '',
  Future<Map<String, String>> Function(List<String>) lookup =
      WorkshopRepository.previewUrls,
}) async {
  try {
    final url = previewUrl.isNotEmpty
        ? previewUrl
        : (await logOperation(LogEvent.lookup, () => lookup([id])))[id] ?? '';
    if (url.isEmpty) return null;
    final file = await workshopPreviewFile(url);
    if (file == null) return null;
    return await channel.invokeMethod<String>('saveVideoCover', {
      'id': id,
      'path': file.path,
    });
  } catch (_) {
    return null;
  }
}

class LibraryGroups {
  LibraryGroups(List<Map> rows) {
    for (final (index, row) in rows.indexed) {
      if (row['path'] case final String path) paths.add(path);
      final type = row['type'] as String? ?? 'video';
      (indices[type] ??= []).add(index);
      final size = row['size'] as int? ?? -1;
      if (size >= 0) bytes[type] = (bytes[type] ?? 0) + size;
    }
  }

  final paths = <String>{};
  final indices = <String, List<int>>{};
  final bytes = <String, int>{};
}

class VideoCovers {
  VideoCovers(
    this.rows, {
    this.lookup = WorkshopRepository.previewUrls,
    this.retryDelays = defaultRetryDelays,
  });
  static const defaultRetryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
  ];
  final List<Map> rows;
  late final groups = LibraryGroups(rows);
  final Future<Map<String, String>> Function(List<String>) lookup;
  final List<Duration> retryDelays;
  final _lookups = <int, Future<Map<String, String>>>{};
  final _covers = <String, Future<String?>>{};

  bool needsPreview(int index) {
    final path = rows[index]['cover'] as String?;
    return path == '';
  }

  Future<String?>? pending(int index) {
    if (!needsPreview(index)) return null;
    return repair(index);
  }

  Future<String?> repair(int index) {
    final id = rows[index]['id'] as String;
    return _covers.putIfAbsent(id, () {
      final task = _backfill(index, id);
      return task.then((saved) {
        if (saved == null || saved.isEmpty) _covers.remove(id);
        return saved;
      });
    });
  }

  Future<String?> _backfill(int index, String id) async {
    const size = 20;
    final start = index ~/ size * size;
    try {
      final urls = await _lookups.putIfAbsent(start, () {
        final ids = <String>[
          for (var i = start; i < rows.length && i < start + size; i++)
            if (needsPreview(i)) rows[i]['id'] as String,
        ];
        final future = logOperation(LogEvent.lookup, () => lookup(ids));
        return future.then(
          (result) {
            if (result.isEmpty && ids.isNotEmpty) _lookups.remove(start);
            return result;
          },
          onError: (Object error, StackTrace stack) {
            _lookups.remove(start);
            Error.throwWithStackTrace(error, stack);
          },
        );
      });
      final url = urls[id] ?? '';
      if (url.isEmpty) {
        _lookups.remove(start);
        return null;
      }
      final file = await workshopPreviewFile(url);
      if (file == null) return null;
      final saved = await channel.invokeMethod<String>('saveVideoCover', {
        'id': id,
        'path': file.path,
      });
      if (saved != null && saved.isNotEmpty && index < rows.length) {
        rows[index]['cover'] = saved;
      }
      return saved;
    } catch (_) {
      return null;
    }
  }
}

class VideoCover extends StatefulWidget {
  const VideoCover(this.covers, this.index, {super.key});
  final VideoCovers covers;
  final int index;

  @override
  State<VideoCover> createState() => _VideoCoverState();
}

class _VideoCoverState extends State<VideoCover> {
  Future<String?>? _future;
  Timer? _retryTimer;
  String? _id;
  int _retryAttempt = 0;

  @override
  void initState() {
    super.initState();
    _syncFuture(resetRetries: true);
  }

  @override
  void didUpdateWidget(VideoCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.covers != widget.covers ||
        oldWidget.index != widget.index ||
        _id != widget.covers.rows[widget.index]['id']) {
      _syncFuture(resetRetries: true);
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  void _syncFuture({required bool resetRetries}) {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (resetRetries) _retryAttempt = 0;
    final row = widget.covers.rows[widget.index];
    _id = row['id'] as String?;
    if (!widget.covers.needsPreview(widget.index)) {
      _future = null;
      return;
    }
    final request = widget.covers.repair(widget.index);
    _future = request;
    unawaited(
      request.then((saved) {
        if (!mounted || !identical(_future, request)) return;
        if (saved != null && saved.isNotEmpty) return;
        if (!widget.covers.needsPreview(widget.index)) return;
        final delays = widget.covers.retryDelays;
        if (_retryAttempt >= delays.length) return;
        final delay = delays[_retryAttempt++];
        _retryTimer?.cancel();
        _retryTimer = Timer(delay, () {
          if (!mounted || !widget.covers.needsPreview(widget.index)) return;
          setState(() => _syncFuture(resetRetries: false));
        });
      }),
    );
  }

  Widget image(BuildContext context, String? path) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.surfaceContainerHigh,
      child: Icon(Icons.image_outlined, color: colors.onSurfaceVariant),
    );
    if (path == null || path.isEmpty) return fallback;
    return Image(
      image: ResizeImage(
        FileImage(File(path)),
        width: 192,
        height: 192,
        policy: ResizeImagePolicy.fit,
      ),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, error, _) {
        logEvent(LogEvent.localCover, error: error);
        return fallback;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.covers.rows[widget.index]['cover'] as String?;
    return SizedBox(
      width: 64,
      height: 48,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: !widget.covers.needsPreview(widget.index)
            ? image(context, path)
            : FutureBuilder<String?>(
                key: ValueKey(_id),
                future: _future,
                builder: (context, result) {
                  if (result.connectionState == ConnectionState.waiting) {
                    return ColoredBox(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      child: const Center(
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    );
                  }
                  return image(context, result.data ?? path);
                },
              ),
      ),
    );
  }
}
