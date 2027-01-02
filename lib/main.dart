import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/about_info.dart';
import 'src/filters.dart';
import 'src/layout_settings.dart';
import 'src/licenses_page.dart';
import 'src/services/app_log.dart';
import 'src/services/bridge.dart';
import 'src/theme.dart';
import 'src/wallpaper_recovery.dart';
import 'src/workshop_home_page.dart';

export 'src/workshop_home_page.dart' show WorkshopHomePage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerNativeLicenses();
  installErrorLogging();
  PaintingBinding.instance.imageCache
    ..maximumSize = 160
    ..maximumSizeBytes = 64 << 20;
  startBridge();
  final (_, _, startup, accepted) = await (
    loadThemeMode(),
    loadBrowseLayoutSettings(),
    loadBrowseStartup(),
    checkUsageNotice(),
  ).wait;
  runApp(
    WallForgeApp(
      saved: startup.filters,
      initialBrowseSource: startup.browseSource,
      accepted: accepted,
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    ensureMediaKitInitialized();
    logEvent(LogEvent.ready);
  });
}

class WallForgeApp extends StatelessWidget {
  const WallForgeApp({
    super.key,
    this.saved,
    this.initialBrowseSource,
    required this.accepted,
  });
  final bool accepted;
  final BrowseFilters? saved;
  final String? initialBrowseSource;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: themeMode,
    builder: (context, mode, _) => MaterialApp(
      title: '轻幕',
      debugShowCheckedModeBanner: false,
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: wallForgeTheme(Brightness.light),
      darkTheme: wallForgeTheme(Brightness.dark),
      themeMode: mode,
      builder: (context, child) {
        final brightness = switch (mode) {
          ThemeMode.light => Brightness.light,
          ThemeMode.dark => Brightness.dark,
          ThemeMode.system => MediaQuery.platformBrightnessOf(context),
        };
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: systemBars(brightness),
          child: child!,
        );
      },
      home: UsageNoticeGate(
        accepted: accepted,
        child: WallpaperRecoveryHost(
          child: WorkshopHomePage(
            saved: saved,
            initialBrowseSource: initialBrowseSource,
          ),
        ),
      ),
    ),
  );
}
