import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'log_page.dart';
import 'services/app_update.dart';
import 'services/bridge.dart';

class NewVersionBadge extends StatelessWidget {
  const NewVersionBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFFE53935),
      borderRadius: BorderRadius.circular(999),
    ),
    child: const Text(
      'New',
      style: TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
    ),
  );
}

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.checkUpdate});

  final Future<AppUpdateInfo?> Function({bool force})? checkUpdate;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final Future<String?> _version = _loadVersion();
  bool _checking = false;

  Future<String?> _loadVersion() async {
    try {
      return await channel.invokeMethod<String>('appVersion');
    } catch (_) {
      return null;
    }
  }

  Future<AppUpdateInfo?> _runCheck({required bool force}) =>
      widget.checkUpdate?.call(force: force) ?? checkAppUpdate(force: force);

  @override
  void initState() {
    super.initState();
    _silentCheck();
  }

  Future<void> _silentCheck() async {
    try {
      await _runCheck(force: false);
    } catch (_) {}
  }

  Future<void> _onVersionTap() async {
    if (_checking) return;
    final cached = latestAppUpdate.value;
    if (cached != null && cached.hasUpdate) {
      await _showUpdateDialog(cached);
      return;
    }
    setState(() => _checking = true);
    try {
      final info = await _runCheck(force: true);
      if (!mounted) return;
      if (info == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('检查更新失败，请稍后重试')));
        return;
      }
      if (info.hasUpdate) {
        await _showUpdateDialog(info);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('当前已是最新版本')));
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('检查更新失败，请稍后重试')));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _showUpdateDialog(AppUpdateInfo info) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('发现新版本 ${info.latestTag}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: SingleChildScrollView(
          child: Text(
            info.notes.isNotEmpty
                ? info.notes
                : '当前版本 ${info.currentVersion}，可前往 GitHub Releases 下载最新版本。',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('稍后再说'),
        ),
        FilledButton(
          onPressed: () async {
            Navigator.pop(dialogContext);
            try {
              await openReleasePage(info.releaseUrl);
            } on PlatformException catch (e) {
              if (!mounted) return;
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(e.message ?? '无法打开浏览器')));
            }
          },
          child: const Text('前往下载'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget card(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: dark ? 0.5 : 0.7),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 24),
          children: [
            card(
              Column(
                children: [
                  ValueListenableBuilder<AppUpdateInfo?>(
                    valueListenable: latestAppUpdate,
                    builder: (context, update, _) {
                      final hasNew = update?.hasUpdate == true;
                      return FutureBuilder<String?>(
                        future: _version,
                        builder: (context, snap) => ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          leading: Icon(
                            Icons.system_update_outlined,
                            size: 22,
                            color: colors.onSurfaceVariant,
                          ),
                          title: Row(
                            children: [
                              const Text('版本'),
                              if (hasNew) ...[
                                const SizedBox(width: 8),
                                const NewVersionBadge(),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            snap.data != null ? '轻幕 ${snap.data}' : '点击检查更新',
                          ),
                          trailing: _checking
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  Icons.chevron_right_rounded,
                                  color: colors.onSurfaceVariant,
                                ),
                          onTap: _onVersionTap,
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 54, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    leading: Icon(
                      Icons.article_outlined,
                      size: 22,
                      color: colors.onSurfaceVariant,
                    ),
                    title: const Text('软件日志'),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const LogPage()),
                    ),
                  ),
                  const Divider(height: 1, indent: 54, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    leading: Icon(
                      Icons.description_outlined,
                      size: 22,
                      color: colors.onSurfaceVariant,
                    ),
                    title: const Text('开源许可'),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                    onTap: () async {
                      final appVersion = await _version;
                      if (!context.mounted) return;
                      showLicensePage(
                        context: context,
                        applicationName: '轻幕',
                        applicationVersion: appVersion,
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
