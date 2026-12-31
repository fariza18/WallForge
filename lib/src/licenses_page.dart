import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

void registerNativeLicenses() {
  LicenseRegistry.addLicense(() async* {
    final lgpl21 = await rootBundle.loadString('LICENSES/LGPL-2.1.txt');
    final lgpl30 = await rootBundle.loadString('LICENSES/LGPL-3.0.txt');
    final gpl30 = await rootBundle.loadString('LICENSES/GPL-3.0.txt');
    yield LicenseEntryWithLineBreaks(
      const ['mpv (libmpv.so)', 'media_kit_libs_android_video'],
      'Built without GPL encoders (-Dgpl=false) via media_kit_libs_android_video (native build v1.1.7).\n'
      'Upstream sources: https://github.com/mpv-player/mpv and '
      'https://github.com/media-kit/libmpv-android-video-build\n\n'
      '$lgpl21',
    );
    yield LicenseEntryWithLineBreaks(
      const ['FFmpeg (via libmpv.so)', 'media_kit_libs_android_video'],
      'Built without GPL encoders (--disable-gpl --enable-version3) via media_kit_libs_android_video (native build v1.1.7).\n'
      'Upstream sources: https://github.com/FFmpeg/FFmpeg and '
      'https://github.com/media-kit/libmpv-android-video-build\n\n'
      '$lgpl30\n\n$gpl30',
    );
  });
}

class _CoreComponent {
  const _CoreComponent(this.name, this.version, this.license, this.file);
  final String name;
  final String version;
  final String license;
  final String file;
}

const _androidComponents = [
  _CoreComponent('JavaSteam', '1.8.0', 'MIT', 'JavaSteam.txt'),
  _CoreComponent('OkHttp', '5.3.2', 'Apache-2.0', 'OkHttp.txt'),
  _CoreComponent('Ktor Client', '3.3.3', 'Apache-2.0', 'Ktor.txt'),
  _CoreComponent(
    'Protocol Buffers',
    '4.31.1',
    'BSD-3-Clause',
    'protobuf-java.txt',
  ),
  _CoreComponent('SpongyCastle', '1.58.0.0', 'MIT-style', 'SpongyCastle.txt'),
  _CoreComponent('XZ for Java', '1.10', '0BSD', 'XZ.txt'),
  _CoreComponent(
    'kotlinx.coroutines',
    '1.10.2',
    'Apache-2.0',
    'kotlinx.coroutines.txt',
  ),
  _CoreComponent('zstd-jni', '1.5.7-6', 'BSD-2 / BSD-3', 'zstd-jni.txt'),
];

class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key, this.applicationVersion});

  final String? applicationVersion;

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  final TextEditingController _search = TextEditingController();
  late final Future<Map<String, List<LicenseEntry>>> _registryFuture =
      _loadRegistry();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<Map<String, List<LicenseEntry>>> _loadRegistry() async {
    final grouped = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final pkg in entry.packages) {
        grouped.putIfAbsent(pkg, () => <LicenseEntry>[]).add(entry);
      }
    }
    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final key in sortedKeys) key: grouped[key]!};
  }

  Future<void> _openAssetLicense({
    required String title,
    required String subtitle,
    required List<String> assets,
    String? header,
  }) async {
    final parts = <String>[?header];
    for (final path in assets) {
      try {
        parts.add(await rootBundle.loadString(path));
      } on FlutterError {
        parts.add('无法读取许可正文：$path');
      }
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _LicenseTextPage(title: title, subtitle: subtitle, sections: parts),
      ),
    );
  }

  Future<void> _openPackageLicense(String name, List<LicenseEntry> entries) =>
      Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => _LicenseTextPage(
            title: name,
            subtitle: '${entries.length} 份许可声明',
            sections: [
              for (final entry in entries)
                entry.paragraphs
                    .map((p) => p.text)
                    .where((text) => text.isNotEmpty)
                    .join('\n\n'),
            ],
          ),
        ),
      );

  Widget _sectionTitle(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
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
  }

  Widget _licensePill(BuildContext context, String label) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final versionText = widget.applicationVersion;
    return Scaffold(
      appBar: AppBar(title: const Text('开源许可')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(top: 12, bottom: 28),
          children: [
            _card(
              context,
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: colors.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.blur_on_rounded,
                            size: 24,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'WallForge · 轻幕',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (versionText != null && versionText.isNotEmpty)
                                Text(
                                  versionText,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _licensePill(context, 'MIT'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '本项目原创源代码采用 MIT License 发布，不覆盖第三方依赖及内嵌原生共享库。',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _openAssetLicense(
                          title: 'WallForge · 轻幕',
                          subtitle: 'MIT License',
                          assets: const ['LICENSE'],
                        ),
                        icon: const Icon(Icons.article_outlined, size: 17),
                        label: const Text('查看 MIT 正文'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _sectionTitle(context, '原生媒体库（LGPL）'),
            _card(
              context,
              Column(
                children: [
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    title: const Text('mpv (libmpv.so)'),
                    subtitle: const Text('非 GPL 构建（-Dgpl=false） · LGPL-2.1+'),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                    onTap: () => _openAssetLicense(
                      title: 'mpv (libmpv.so)',
                      subtitle: 'GNU LGPL v2.1 or later',
                      header:
                          'Built without GPL encoders (-Dgpl=false) via media_kit_libs_android_video (native build v1.1.7).\n'
                          'Upstream: https://github.com/mpv-player/mpv\n'
                          'Build scripts: https://github.com/media-kit/libmpv-android-video-build',
                      assets: const ['LICENSES/LGPL-2.1.txt'],
                    ),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    title: const Text('FFmpeg (via libmpv.so)'),
                    subtitle: const Text('非 GPL 构建（--disable-gpl） · LGPL-3.0+'),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                    onTap: () => _openAssetLicense(
                      title: 'FFmpeg (via libmpv.so)',
                      subtitle: 'GNU LGPL v3.0 or later',
                      header:
                          'Built without GPL encoders (--disable-gpl --enable-version3) via media_kit_libs_android_video (native build v1.1.7).\n'
                          'Upstream: https://github.com/FFmpeg/FFmpeg\n'
                          'Build scripts: https://github.com/media-kit/libmpv-android-video-build',
                      assets: const [
                        'LICENSES/LGPL-3.0.txt',
                        'LICENSES/GPL-3.0.txt',
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _sectionTitle(context, 'Android 原生组件'),
            _card(
              context,
              Column(
                children: [
                  for (final component in _androidComponents) ...[
                    if (component != _androidComponents.first)
                      const Divider(height: 1, indent: 16, endIndent: 16),
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 2,
                      ),
                      title: Text(
                        component.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      subtitle: Text(
                        'v${component.version}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _licensePill(context, component.license),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                      onTap: () => _openAssetLicense(
                        title: component.name,
                        subtitle:
                            'v${component.version} · ${component.license}',
                        assets: ['LICENSES/${component.file}'],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _sectionTitle(context, 'Flutter 与 Dart 完整依赖许可'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value.trim()),
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '搜索依赖包名称',
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
            ),
            FutureBuilder<Map<String, List<LicenseEntry>>>(
              future: _registryFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        '读取依赖许可失败',
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  );
                }
                final all = snapshot.data ?? const {};
                final lowered = _query.toLowerCase();
                final entries = all.entries
                    .where(
                      (e) =>
                          lowered.isEmpty ||
                          e.key.toLowerCase().contains(lowered),
                    )
                    .toList();
                if (entries.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        '没有匹配的依赖包',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  );
                }
                return _card(
                  context,
                  Column(
                    children: [
                      for (var i = 0; i < entries.length; i++) ...[
                        if (i > 0)
                          const Divider(height: 1, indent: 16, endIndent: 16),
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 2,
                          ),
                          title: Text(
                            entries[i].key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            '${entries[i].value.length} 份许可',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          ),
                          onTap: () => _openPackageLicense(
                            entries[i].key,
                            entries[i].value,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _LicenseTextPage extends StatelessWidget {
  const _LicenseTextPage({
    required this.title,
    required this.subtitle,
    required this.sections,
  });

  final String title;
  final String subtitle;
  final List<String> sections;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        top: false,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          itemCount: sections.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              );
            }
            return Material(
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: colors.outlineVariant.withValues(
                    alpha: dark ? 0.5 : 0.7,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  sections[index - 1].trim(),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.55,
                    color: colors.onSurface,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
