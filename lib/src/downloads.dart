import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'models/workshop_item.dart';
import 'services/bridge.dart';
import 'video_cover.dart';
import 'cover.dart';

Iterable<Map> downloads(Map state) =>
    (state['downloads'] as List? ?? const []).whereType<Map>();

bool canDownload(Map state) =>
    state['auth'] == 'ready' || state['remembered'] == true;

const _ownershipRequiredMessage = '请先拥有 Wallpaper Engine：壁纸引擎';

bool _blockUnowned(BuildContext context) {
  if (!wallpaperEngineNotOwned(snapshot.value)) return false;
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text(_ownershipRequiredMessage)));
  return true;
}

Future<bool> enqueueWorks(
  BuildContext context,
  Iterable<WorkshopItem> selection,
) async {
  final items = selection
      .where((item) => const ['Video', 'Scene', 'Web'].contains(item.type))
      .toList();
  if (items.isEmpty || _blockUnowned(context)) return false;
  if (!canDownload(snapshot.value)) {
    await account(context);
    if (!context.mounted || !canDownload(snapshot.value)) return false;
  }
  final accepted = await _submit(context, {
    'items': [
      for (final item in items)
        {
          'id': item.id,
          'title': item.title,
          'type': item.type.toLowerCase(),
          'estimate': item.fileSize,
          'tags': item.tags,
          'resolution': ?item.resolution,
        },
    ],
  });
  if (accepted) unawaited(_sendCovers(items));
  return accepted;
}

OverlayEntry? _notice;
Timer? _dismiss;

void _confirm(BuildContext context, int count, {required bool resume}) {
  _dismiss?.cancel();
  _notice?.remove();
  final message = resume
      ? (count == 0
            ? '下载列表已更新'
            : count == 1
            ? '已继续下载'
            : '已继续下载 · $count 个作品')
      : switch (count) {
          0 => '已在下载列表中',
          1 => '已加入下载列表',
          _ => '已加入下载列表 · $count 个作品',
        };
  final entry = OverlayEntry(
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      return Positioned(
        top: MediaQuery.paddingOf(context).top + 10,
        left: 0,
        right: 0,
        child: IgnorePointer(
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 180),
              builder: (_, value, child) => Transform.translate(
                offset: Offset(0, -12 * (1 - value)),
                child: Opacity(opacity: value, child: child),
              ),
              child: Material(
                elevation: 4,
                color: colors.inverseSurface,
                borderRadius: BorderRadius.circular(22),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 7,
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 19,
                        color: colors.inversePrimary,
                      ),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          message,
                          style: TextStyle(color: colors.onInverseSurface),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
  _notice = entry;
  Overlay.of(context, rootOverlay: true).insert(entry);
  _dismiss = Timer(const Duration(milliseconds: 1500), () {
    if (entry.mounted) entry.remove();
    if (identical(_notice, entry)) _notice = null;
  });
  if (count > 0) unawaited(HapticFeedback.lightImpact());
}

Future<bool> _submit(BuildContext context, Map args) async {
  if (_blockUnowned(context)) return false;
  try {
    final count = await channel.invokeMethod<int>('download', args);
    if (context.mounted) {
      _confirm(
        context,
        count ?? 0,
        resume: args['resume'] == true || args['resumeAll'] == true,
      );
    }
    return true;
  } on PlatformException catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message ?? '操作失败')));
    }
    return false;
  }
}

Future<void> _sendCovers(List<WorkshopItem> items) async {
  for (final item in items) {
    final cover = await workshopPreviewFile(item.previewUrl);
    if (cover == null) continue;
    try {
      final saved = await channel.invokeMethod<String>('downloadCover', {
        'id': item.id,
        'path': cover.path,
      });
      if (saved != null) libraryRevision.value++;
    } catch (_) {
      // The library can fetch missing thumbnails later.
    }
  }
}

double? _progress(Map row) {
  final total = row['totalBytes'] as int? ?? 0;
  return total > 0 ? (row['writtenBytes'] as int) / total : null;
}

class DownloadStatus extends StatelessWidget {
  const DownloadStatus({required this.onTap, super.key});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: snapshot,
    builder: (context, state, _) {
      final row = downloads(state).firstOrNull;
      if (row == null) return const SizedBox.shrink();
      final failed = row['phase'] == 'failed';
      final paused = row['phase'] == 'paused';
      final colors = Theme.of(context).colorScheme;
      final progress = _progress(row);
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 230),
          child: Tooltip(
            message: '查看下载列表',
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                height: 46,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      failed
                          ? Icons.error_outline_rounded
                          : paused
                          ? Icons.pause_circle_outline
                          : Icons.downloading_rounded,
                      size: 17,
                      color: failed ? colors.error : colors.primary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            failed
                                ? '下载失败'
                                : paused
                                ? '下载已暂停'
                                : row['title'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (!failed && !paused) ...[
                            const SizedBox(height: 4),
                            LinearProgressIndicator(
                              value: progress,
                              minHeight: 3,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class DownloadList extends StatelessWidget {
  const DownloadList({super.key});

  Future<void> _resumeAll(BuildContext context) async {
    if (_blockUnowned(context)) return;
    if (!canDownload(snapshot.value)) {
      await account(context);
      if (!context.mounted || !canDownload(snapshot.value)) return;
    }
    await _submit(context, {'resumeAll': true});
  }

  Future<void> _pauseAll(BuildContext context) async {
    await command(context, 'pauseDownload', {'all': true});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: snapshot,
    builder: (context, state, _) {
      final rows = downloads(state).toList();
      if (rows.isEmpty) return const Center(child: Text('暂无下载任务'));
      final activeCount = rows
          .where((r) => r['phase'] == 'running' || r['phase'] == 'waiting')
          .length;
      final pausedCount = rows.where((r) => r['phase'] == 'paused').length;
      final anyPausing = rows.any(
        (r) => r['pausing'] == true || r['cancelling'] == true,
      );
      final showBatchBar =
          rows.length >= 2 && (activeCount > 0 || pausedCount > 0);
      final colors = Theme.of(context).colorScheme;
      return Column(
        children: [
          if (showBatchBar)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '共 ${rows.length} 个任务',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (activeCount > 0)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: anyPausing ? null : () => _pauseAll(context),
                      icon: const Icon(Icons.pause_rounded, size: 17),
                      label: const Text('全部暂停'),
                    ),
                  if (pausedCount > 0)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: anyPausing ? null : () => _resumeAll(context),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('全部继续'),
                    ),
                ],
              ),
            ),
          Expanded(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) =>
                  const Divider(indent: 16, endIndent: 16, height: 1),
              itemBuilder: (context, i) => _DownloadRow(rows[i], i),
            ),
          ),
        ],
      );
    },
  );
}

class _DownloadRow extends StatelessWidget {
  const _DownloadRow(this.row, this.index);
  final Map row;
  final int index;

  Future<void> retry(BuildContext context) async {
    if (_blockUnowned(context)) return;
    if (!canDownload(snapshot.value)) {
      await account(context);
      if (!context.mounted || !canDownload(snapshot.value)) return;
    }
    await _submit(context, {
      if (row['phase'] == 'paused') 'resume': true,
      'items': [
        {
          'id': row['id'],
          'title': row['title'],
          'type': row['type'] ?? 'video',
          'estimate': row['estimate'],
        },
      ],
    });
  }

  Future<void> pause(BuildContext context) async {
    await command(context, 'pauseDownload', {'id': row['id']});
  }

  Future<void> remove(BuildContext context) async {
    final written = row['writtenBytes'] as int? ?? 0;
    if (written > 0 || row['restored'] == true || row['phase'] == 'running') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('移除任务并删除下载进度？'),
          content: Text(
            row['title'],
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('保留任务'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除进度'),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
    }
    await command(context, 'cancel', {'id': row['id']});
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final failed = row['phase'] == 'failed';
    final paused = row['phase'] == 'paused';
    final running = row['phase'] == 'running';
    final cancelling = row['cancelling'] == true;
    final pausing = row['pausing'] == true;
    final waiting = row['phase'] == 'waiting';
    final progress = _progress(row);
    final speed = row['bytesPerSecond'] as int? ?? 0;
    final route = row['route'] as String? ?? '';
    final transferring =
        progress != null &&
        progress < 1 &&
        running &&
        !cancelling &&
        !pausing &&
        row['transferring'] != false;
    final estimate = row['estimate'] as int? ?? 0;
    final label = paused
        ? '已暂停'
        : waiting && estimate > 0
        ? '等待下载 · 约 ${formatMB(estimate)}'
        : row['message'] as String;
    final detailStyle = TextStyle(
      fontSize: 12,
      color: failed ? colors.error : colors.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: waiting
                ? Text('${index + 1}', style: detailStyle)
                : Icon(
                    failed
                        ? Icons.error_outline
                        : paused
                        ? Icons.pause_circle_outline_rounded
                        : typeIcon(
                            row['type'] == 'scene'
                                ? 'Scene'
                                : row['type'] == 'web'
                                ? 'Web'
                                : 'Video',
                          ),
                    color: failed
                        ? colors.error
                        : paused
                        ? colors.onSurfaceVariant
                        : colors.primary,
                    size: 20,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row['title'],
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                if (!waiting && !failed && !paused) ...[
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 5),
                ],
                if (progress != null)
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(18),
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        spacing: 12,
                        children: [
                          Text(
                            '${formatMB(row['writtenBytes'])} / ${formatMB(row['totalBytes'])}',
                            style: detailStyle,
                          ),
                          if (transferring)
                            Text(
                              '${(speed / 1000000).toStringAsFixed(2)} MB/s',
                              style: detailStyle.copyWith(
                                color: colors.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (!transferring) Text(label, style: detailStyle),
                if (route.isNotEmpty || transferring)
                  Row(
                    spacing: 8,
                    children: [
                      if (transferring && label != '正在下载')
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle,
                          ),
                        ),
                      if (route.isNotEmpty)
                        Flexible(
                          child: Text(
                            route,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (running || waiting)
            IconButton(
              tooltip: '暂停下载',
              icon: const Icon(Icons.pause_rounded, size: 20),
              onPressed: cancelling || pausing ? null : () => pause(context),
            ),
          if (failed || paused)
            IconButton(
              tooltip: paused ? '继续下载' : '重试下载',
              icon: Icon(
                paused ? Icons.play_arrow_rounded : Icons.refresh_rounded,
              ),
              onPressed: () => retry(context),
            ),
          IconButton(
            tooltip: failed ? '移除任务并删除下载进度' : '取消下载',
            icon: const Icon(Icons.close_rounded, size: 19),
            onPressed: cancelling || pausing ? null : () => remove(context),
          ),
        ],
      ),
    );
  }
}
