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

  Future<void> update([String? action]) async {
    if (action != null) setState(() => busy = true);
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
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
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
    );
  }
}
