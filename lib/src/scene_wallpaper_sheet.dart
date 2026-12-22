import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';
import 'services/app_log.dart';
import 'wallpaper_sheet_header.dart';

Future<void> showSceneWallpaperSheet(BuildContext context, Map scene) async {
  final removed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 460),
    builder: (_) => _SceneWallpaperSheet(scene: scene),
  );
  if (!context.mounted || removed != true) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text('已删除场景')));
}

class SceneWallpaperActions extends StatelessWidget {
  const SceneWallpaperActions({
    super.key,
    required this.scene,
    required this.onDelete,
  });

  final Map scene;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '删除本地场景',
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
        onPressed: onDelete,
      ),
      IconButton(
        tooltip: '管理场景壁纸',
        icon: const Icon(Icons.ios_share_rounded, size: 20),
        onPressed: () => showSceneWallpaperSheet(context, scene),
      ),
    ],
  );
}

class _SceneWallpaperSheet extends StatefulWidget {
  const _SceneWallpaperSheet({required this.scene});
  final Map scene;

  @override
  State<_SceneWallpaperSheet> createState() => _SceneWallpaperSheetState();
}

class _SceneWallpaperSheetState extends State<_SceneWallpaperSheet> {
  late final Future<Map<Object?, Object?>> info = sceneWallpaperInfo(
    widget.scene['id'] as String,
  );
  bool busy = false;
  String? error;
  String? exported;

  Future<void> export() async {
    await perform(() async {
      final result = await exportSceneWallpaper(widget.scene['id'] as String);
      if (result['shareRequired'] == true) {
        await shareSceneWallpaper(widget.scene['id'] as String);
        setState(() => exported = 'Android 9 已打开分享，可保存到下载目录');
      } else {
        setState(() => exported = result['displayPath'] as String?);
      }
    });
  }

  Future<void> share() =>
      perform(() => shareSceneWallpaper(widget.scene['id'] as String));

  Future<void> openEngine() => perform(openSceneWallpaperEngine);

  Future<void> delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除本地场景？'),
        content: Text(
          widget.scene['title'] as String? ?? '',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('保留'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await perform(() async {
      await channel.invokeMethod<void>('deleteItem', {
        'type': 'scene',
        'id': widget.scene['id'],
        'path': widget.scene['path'],
      });
      libraryRevision.value++;
      if (mounted) Navigator.pop(context, true);
    });
  }

  Future<void> perform(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on PlatformException catch (exception) {
      if (mounted) setState(() => error = exception.message ?? '操作失败');
    } catch (exception) {
      logEvent(LogEvent.framework, error: exception);
      if (mounted) setState(() => error = '操作失败，请重试');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<Object?, Object?>>(
    future: info,
    builder: (context, result) {
      final values = result.data;
      final installed = values?['installedWe'] == true;
      final colors = Theme.of(context).colorScheme;
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            WallpaperSheetHeader(
              item: widget.scene,
              type: '场景',
              icon: Icons.layers_rounded,
            ),
            const SizedBox(height: 12),
            WallpaperControlGroup(
              child: Row(
                children: [
                  Icon(
                    result.hasError
                        ? Icons.info_outline_rounded
                        : installed
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    color: installed ? colors.primary : colors.onSurfaceVariant,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      result.connectionState == ConnectionState.waiting
                          ? '正在检查官方应用'
                          : result.hasError
                          ? '无法读取 Wallpaper Engine 状态'
                          : installed
                          ? '已安装 Wallpaper Engine'
                          : '未检测到 Wallpaper Engine',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  if (result.connectionState == ConnectionState.waiting)
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: busy ? null : export,
              icon: const Icon(Icons.download_rounded),
              label: Text(busy ? '正在处理' : '导出到下载目录'),
            ),
            if (exported != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  exported!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : openEngine,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('打开官方 Wallpaper Engine'),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: Text(
                '官方应用内选择「添加 → 导入文件」，找到已导出的 .mpkg。',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            TextButton.icon(
              onPressed: busy ? null : share,
              icon: const Icon(Icons.share_rounded),
              label: const Text('分享 .mpkg'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: busy ? null : delete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('删除本地场景'),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
      );
    },
  );
}
