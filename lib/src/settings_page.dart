import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'about_page.dart';
import 'download_folder.dart';
import 'services/app_update.dart';
import 'theme.dart';
import 'layout_settings.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.checkUpdate});

  final Future<AppUpdateInfo?> Function({bool force})? checkUpdate;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool savingTheme = false;
  bool savingLayout = false;

  @override
  void initState() {
    super.initState();
    _silentCheckUpdate();
  }

  Future<void> _silentCheckUpdate() async {
    try {
      await (widget.checkUpdate?.call(force: false) ??
          checkAppUpdate(force: false));
    } catch (_) {}
  }

  Future<void> updateTheme(ThemeMode mode) async {
    if (savingTheme) return;
    setState(() => savingTheme = true);
    try {
      await saveThemeMode(mode);
    } on PlatformException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message ?? '设置失败')));
      }
    } finally {
      if (mounted) setState(() => savingTheme = false);
    }
  }

  Future<void> updateLayout(BrowseLayoutSettings updated) async {
    if (savingLayout) return;
    setState(() => savingLayout = true);
    try {
      await saveBrowseLayoutSettings(updated);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message ?? '布局设置失败')));
      }
    } finally {
      if (mounted) setState(() => savingLayout = false);
    }
  }

  Widget _sectionLabel(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _card(BuildContext context, Widget child) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(18),
        child: child,
      ),
    );
  }

  ButtonStyle _segmentStyle(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SegmentedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      side: BorderSide(color: colors.outlineVariant),
      selectedBackgroundColor: colors.primaryContainer,
      selectedForegroundColor: colors.onPrimaryContainer,
      foregroundColor: colors.onSurface,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final segmentStyle = _segmentStyle(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          slivers: [
            SliverList.list(
              children: [
                _sectionLabel(context, '外观'),
                _card(
                  context,
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: ValueListenableBuilder<ThemeMode>(
                      valueListenable: themeMode,
                      builder: (context, mode, _) => SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThemeMode>(
                          style: segmentStyle,
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: ThemeMode.system,
                              icon: Icon(
                                Icons.settings_brightness_outlined,
                                size: 17,
                              ),
                              label: Text(
                                '系统',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              icon: Icon(Icons.light_mode_outlined, size: 17),
                              label: Text(
                                '浅色',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              icon: Icon(Icons.dark_mode_outlined, size: 17),
                              label: Text(
                                '深色',
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          selected: {mode},
                          onSelectionChanged: savingTheme
                              ? null
                              : (selection) => updateTheme(selection.single),
                        ),
                      ),
                    ),
                  ),
                ),
                _sectionLabel(context, '浏览布局'),
                _card(
                  context,
                  ValueListenableBuilder<BrowseLayoutSettings>(
                    valueListenable: browseLayoutSettings,
                    builder: (context, layout, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                '屏幕方向',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SegmentedButton<OrientationPreference>(
                                style: segmentStyle,
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: OrientationPreference.system,
                                    label: Text(
                                      '跟随系统',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: OrientationPreference.portrait,
                                    label: Text(
                                      '竖屏',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: OrientationPreference.landscape,
                                    label: Text(
                                      '横屏',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                selected: {layout.orientation},
                                onSelectionChanged: savingLayout
                                    ? null
                                    : (selection) => updateLayout(
                                        layout.copyWith(
                                          orientation: selection.single,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                '竖屏每行',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SegmentedButton<int>(
                                style: segmentStyle,
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: 2,
                                    label: Text(
                                      '2列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 3,
                                    label: Text(
                                      '3列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 4,
                                    label: Text(
                                      '4列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                selected: {layout.portraitColumns},
                                onSelectionChanged: savingLayout
                                    ? null
                                    : (selection) => updateLayout(
                                        layout.copyWith(
                                          portraitColumns: selection.single,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                '横屏每行',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SegmentedButton<int>(
                                style: segmentStyle,
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: 2,
                                    label: Text(
                                      '2列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 3,
                                    label: Text(
                                      '3列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 4,
                                    label: Text(
                                      '4列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 5,
                                    label: Text(
                                      '5列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: 6,
                                    label: Text(
                                      '6列',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                selected: {layout.landscapeColumns},
                                onSelectionChanged: savingLayout
                                    ? null
                                    : (selection) => updateLayout(
                                        layout.copyWith(
                                          landscapeColumns: selection.single,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                '浏览方式',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SegmentedButton<BrowseMode>(
                                style: segmentStyle,
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: BrowseMode.infinite,
                                    label: Text(
                                      '无限滚动',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: BrowseMode.paged,
                                    label: Text(
                                      '分页浏览',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                selected: {layout.browseMode},
                                onSelectionChanged: savingLayout
                                    ? null
                                    : (selection) => updateLayout(
                                        layout.copyWith(
                                          browseMode: selection.single,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                '订阅视图',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 10),
                              SegmentedButton<bool>(
                                style: segmentStyle,
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(
                                    value: false,
                                    label: Text(
                                      '单列列表',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: true,
                                    label: Text(
                                      '多列网格',
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                selected: {layout.subscriptionsGrid},
                                onSelectionChanged: savingLayout
                                    ? null
                                    : (selection) => updateLayout(
                                        layout.copyWith(
                                          subscriptionsGrid: selection.single,
                                        ),
                                      ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '多列网格沿用上方「竖屏每行 / 横屏每行」的列数设置',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _sectionLabel(context, '存储与关于'),
                _card(
                  context,
                  Column(
                    children: [
                      const DownloadFolderTile(),
                      const Divider(height: 1, indent: 54, endIndent: 16),
                      ValueListenableBuilder<AppUpdateInfo?>(
                        valueListenable: latestAppUpdate,
                        builder: (context, update, _) => ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 2,
                          ),
                          leading: Icon(
                            Icons.info_outline_rounded,
                            size: 22,
                            color: colors.onSurfaceVariant,
                          ),
                          title: const Text('关于'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (update?.hasUpdate == true) ...[
                                const NewVersionBadge(),
                                const SizedBox(width: 6),
                              ],
                              Icon(
                                Icons.chevron_right_rounded,
                                color: colors.onSurfaceVariant,
                              ),
                            ],
                          ),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  AboutPage(checkUpdate: widget.checkUpdate),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
