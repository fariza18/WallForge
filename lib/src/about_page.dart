import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'about_info.dart';
import 'licenses_page.dart';
import 'log_page.dart';
import 'services/app_update.dart';
import 'services/bridge.dart';

bool isDebugAppVersion(String? version) {
  if (version == null) return false;
  final head = version.split(RegExp(r'[(\+]')).first.trim().toLowerCase();
  return head.endsWith('-debug');
}

class _DebugVersionBadge extends StatelessWidget {
  const _DebugVersionBadge();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'Debug',
        style: TextStyle(
          color: colors.onTertiaryContainer,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          height: 1.2,
        ),
      ),
    );
  }
}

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
  OverlayEntry? _noticeEntry;
  Timer? _noticeTimer;

  void _dismissTopNotice() {
    _noticeTimer?.cancel();
    _noticeTimer = null;
    _noticeEntry?.remove();
    _noticeEntry = null;
  }

  void _showTopNotice(String message, {bool isError = false}) {
    _dismissTopNotice();
    if (!mounted) return;
    final entry = OverlayEntry(
      builder: (overlayContext) {
        final colors = Theme.of(overlayContext).colorScheme;
        final dark = Theme.of(overlayContext).brightness == Brightness.dark;
        final accent = isError ? colors.error : colors.primary;
        return Positioned(
          top: MediaQuery.paddingOf(overlayContext).top + 12,
          left: 20,
          right: 20,
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              builder: (_, value, child) => Transform.translate(
                offset: Offset(0, -14 * (1 - value)),
                child: Opacity(opacity: value, child: child),
              ),
              child: GestureDetector(
                onTap: _dismissTopNotice,
                child: Material(
                  elevation: dark ? 8 : 5,
                  shadowColor: Colors.black.withValues(
                    alpha: dark ? 0.5 : 0.16,
                  ),
                  color: dark ? const Color(0xff20232b) : colors.surface,
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: isError
                          ? colors.error.withValues(alpha: 0.45)
                          : colors.outlineVariant.withValues(
                              alpha: dark ? 0.65 : 0.9,
                            ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isError
                              ? Icons.error_outline_rounded
                              : Icons.check_circle_rounded,
                          size: 18,
                          color: accent,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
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
    _noticeEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
    _noticeTimer = Timer(const Duration(seconds: 3), _dismissTopNotice);
  }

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

  @override
  void dispose() {
    _dismissTopNotice();
    super.dispose();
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
        _showTopNotice('检查更新失败，请稍后重试', isError: true);
        return;
      }
      if (info.hasUpdate) {
        await _showUpdateDialog(info);
      } else {
        _showTopNotice('当前已是最新版本');
      }
    } catch (_) {
      if (!mounted) return;
      _showTopNotice('检查更新失败，请稍后重试', isError: true);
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
              _showTopNotice(e.message ?? '无法打开浏览器', isError: true);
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
    Widget entry(String title, IconData icon, WidgetBuilder page) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Icon(icon, size: 22, color: colors.onSurfaceVariant),
      title: Text(title),
      trailing: Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
      onTap: () {
        _dismissTopNotice();
        Navigator.push<void>(context, MaterialPageRoute(builder: page));
      },
    );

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

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _dismissTopNotice();
      },
      child: Scaffold(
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
                        builder: (context, snap) {
                          final isDebug = isDebugAppVersion(snap.data);
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: Icon(
                              Icons.system_update_outlined,
                              size: 22,
                              color: colors.onSurfaceVariant,
                            ),
                            title: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                const Text('版本'),
                                if (isDebug) const _DebugVersionBadge(),
                                if (hasNew) const NewVersionBadge(),
                              ],
                            ),
                            subtitle: Text(
                              snap.data != null
                                  ? '轻幕 ${snap.data}'
                                  : '点击检查更新',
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
                          );
                        },
                      );
                    },
                  ),
                  const Divider(height: 1, indent: 54, endIndent: 16),
                  entry('意见反馈', Icons.chat_bubble_outline_rounded, (_) => const FeedbackPage()),
                  const Divider(height: 1, indent: 54, endIndent: 16),
                  entry('使用声明', Icons.policy_outlined, (_) => const UsageNoticePage()),
                  const Divider(height: 1, indent: 54, endIndent: 16),
                  entry('软件日志', Icons.article_outlined, (_) => const LogPage()),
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
                      _dismissTopNotice();
                      final appVersion = await _version;
                      if (!context.mounted) return;
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              LicensesPage(applicationVersion: appVersion),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
