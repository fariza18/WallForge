import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'services/bridge.dart';

class WallpaperRecoveryHost extends StatefulWidget {
  const WallpaperRecoveryHost({super.key, required this.child});

  final Widget child;

  @override
  State<WallpaperRecoveryHost> createState() => _WallpaperRecoveryHostState();
}

class _WallpaperRecoveryHostState extends State<WallpaperRecoveryHost>
    with WidgetsBindingObserver {
  bool _checking = false;
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _check();
      Future<void>.delayed(const Duration(seconds: 2), _check);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _check();
      Future<void>.delayed(const Duration(seconds: 2), _check);
    }
  }

  Future<void> _check() async {
    if (!mounted || _checking || _dialogOpen) return;
    _checking = true;
    try {
      final items = await getWallpaperRecoveries();
      if (!mounted) return;
      final ignored = await getIgnoredWallpaperRecoverySignature();
      if (!mounted) return;
      if (items.isEmpty) {
        if (ignored != null) await clearWallpaperRecoveryIgnore();
        return;
      }
      final signatures = items
          .map((item) => '${item.type}:${item.id}:${item.screens}')
          .toList()
        ..sort();
      final key = signatures.join('|');
      if (ignored == key) return;
      if (ignored != null) await clearWallpaperRecoveryIgnore();
      if (!mounted) return;
      _dialogOpen = true;
      final screens = await showDialog<int>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('恢复动态壁纸'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in items) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_screenLabel(item.screens)),
                  subtitle: Text(
                    '${item.type == 'web' ? '网页' : '视频'} · ${item.title}',
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () => Navigator.pop(dialogContext, item.screens),
                    child: const Text('恢复'),
                  ),
                ),
                if (item != items.last) const Divider(height: 1),
              ],
            ],
          ),
          actions: [
            if (items.length > 1)
              FilledButton.tonal(
                onPressed: () => Navigator.pop(dialogContext, -1),
                child: const Text('顺序恢复'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 0),
              child: const Text('忽略'),
            ),
          ],
        ),
      );
      _dialogOpen = false;
      if (!mounted) return;
      if (screens == null || screens == 0) {
        await ignoreWallpaperRecovery(key);
        return;
      }
      if (screens == -1) {
        for (final item in items) {
          final remaining = await getWallpaperRecoveries();
          if (!mounted) break;
          if (!remaining.any((next) => (next.screens & item.screens) != 0)) {
            continue;
          }
          if (!await _openRecovery(item.screens)) break;
        }
      } else {
        await _openRecovery(screens);
      }
    } on PlatformException {
      // Recovery is optional and must not block opening the app.
    } finally {
      _checking = false;
    }
  }

  Future<bool> _openRecovery(int screens) async {
    try {
      if (screens == 1 || screens == 2) {
        final screen = screens == 1 ? '主屏' : '锁屏';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('请在系统壁纸页选择「$screen」')));
      }
      final applied = await openWallpaperRecovery(screens);
      if (!mounted || applied) return applied;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('壁纸未完成恢复，已停止后续操作')));
      return false;
    } on PlatformException catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message ?? '无法打开系统壁纸设置页')));
      return false;
    }
  }

  String _screenLabel(int screens) => switch (screens) {
    3 => '主屏和锁屏',
    2 => '锁屏',
    _ => '主屏',
  };

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
