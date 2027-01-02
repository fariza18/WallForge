import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';

class DownloadFolderTile extends StatefulWidget {
  const DownloadFolderTile({super.key});

  @override
  State<DownloadFolderTile> createState() => _DownloadFolderTileState();
}

class _DownloadFolderTileState extends State<DownloadFolderTile>
    with WidgetsBindingObserver {
  static String? folder;
  static bool loaded = false;
  bool busy = !loaded;
  bool loadFailed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!loaded) update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> scan() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('扫描已有下载'),
        content: const Text(
          '只将当前下载位置中符合轻幕命名规则的视频和场景加入本地库。扫描不会移动或删除文件，之后从本地库删除作品会同时删除原文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('开始扫描'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted || busy) return;
    setState(() => busy = true);
    try {
      final count = await channel.invokeMethod<int>('downloadFolderScan') ?? 0;
      if (count > 0) libraryRevision.value++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(count == 0 ? '没有可恢复的新作品' : '已恢复 $count 件作品到本地库'),
        ),
      );
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message ?? '扫描失败，请检查下载位置')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> update([String? action]) async {
    setState(() => busy = true);
    var changed = false;
    try {
      if (action == 'choose') {
        if (await channel.invokeMethod<bool>('downloadFolderChoose') != true) {
          return;
        }
        changed = true;
      } else if (action == 'reset') {
        await channel.invokeMethod<void>('downloadFolderReset');
        folder = null;
        changed = true;
      }
      if (changed) libraryRevision.value++;
      if (action != 'reset') {
        folder = await channel.invokeMethod<String>('downloadFolderGet');
      }
      loaded = true;
      loadFailed = false;
    } on PlatformException catch (e) {
      if (action == null || changed) {
        loadFailed = true;
        loaded = false;
      }
      if (action != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message ?? '无法读取下载位置')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 2,
          ),
          leading: Icon(
            Icons.folder_outlined,
            size: 22,
            color: colors.onSurfaceVariant,
          ),
          title: const Text('下载位置'),
          subtitle: Text(
            loadFailed ? '无法读取下载位置' : (folder ?? '应用目录'),
            style: TextStyle(
              fontSize: 13,
              color: loadFailed ? colors.error : colors.onSurfaceVariant,
            ),
          ),
          onTap: busy ? null : () => update('choose'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (folder != null)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: busy ? null : () => update('reset'),
                  child: const Text('恢复默认'),
                ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
        if (folder != null && !loadFailed)
          ListTile(
            leading: Icon(
              Icons.folder_copy_outlined,
              size: 22,
              color: colors.onSurfaceVariant,
            ),
            title: const Text('扫描已有下载'),
            onTap: busy ? null : scan,
            trailing: busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right_rounded),
          ),
      ],
    );
  }
}
