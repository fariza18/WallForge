import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'download_folder.dart';
import 'services/bridge.dart';
import 'theme.dart';
import 'layout_settings.dart';
import 'log_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final version = channel.invokeMethod<String>('appVersion');
  bool savingTheme = false;
  bool savingLayout = false;

  @override
  void initState() {
    super.initState();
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
        ),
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
                                        BrowseLayoutSettings(
                                          orientation: selection.single,
                                          portraitColumns:
                                              layout.portraitColumns,
                                          landscapeColumns:
                                              layout.landscapeColumns,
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
                                        BrowseLayoutSettings(
                                          orientation: layout.orientation,
                                          portraitColumns: selection.single,
                                          landscapeColumns:
                                              layout.landscapeColumns,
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
                                        BrowseLayoutSettings(
                                          orientation: layout.orientation,
                                          portraitColumns:
                                              layout.portraitColumns,
                                          landscapeColumns: selection.single,
                                        ),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                _sectionLabel(context, '存储与日志'),
                _card(
                  context,
                  Column(
                    children: [
                      const DownloadFolderTile(),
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
                          final appVersion = await version;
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
            SliverFillRemaining(
              hasScrollBody: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FutureBuilder<String?>(
                  future: version,
                  builder: (context, result) => result.hasData
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                          child: Text(
                            '轻幕 ${result.data}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
