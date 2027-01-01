import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/about_info.dart';
import 'src/filters.dart';
import 'src/layout_settings.dart';
import 'src/licenses_page.dart';
import 'src/services/app_log.dart';
import 'src/services/bridge.dart';
import 'src/theme.dart';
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
  Widget build(BuildContext context) => _LoginAutoRetry(
    child: ValueListenableBuilder<ThemeMode>(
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
          child: WorkshopHomePage(
            saved: saved,
            initialBrowseSource: initialBrowseSource,
          ),
        ),
      ),
    ),
  );
}

/// 登录恢复失败（`auth == retry` 且本地记住了账号）时在前台自动重连：
/// 回到前台立即试一次；失败后按 5s → 15s → 30s → 60s 退避重试，共 4 次。
/// 重连成功、手动重新登录或退出登录后计数自动清零。
class _LoginAutoRetry extends StatefulWidget {
  const _LoginAutoRetry({required this.child});
  final Widget child;

  @override
  State<_LoginAutoRetry> createState() => _LoginAutoRetryState();
}

class _LoginAutoRetryState extends State<_LoginAutoRetry>
    with WidgetsBindingObserver {
  static const _delays = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  Timer? _timer;
  int _attempt = 0;
  bool _foreground = true;
  bool _retrying = false;

  bool get _shouldRetry {
    final state = snapshot.value;
    return _foreground &&
        state['auth'] == 'retry' &&
        state['remembered'] == true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    snapshot.addListener(_onState);
    _onState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    snapshot.removeListener(_onState);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _timer?.cancel();
    _timer = null;
    if (foreground) {
      _attempt = 0;
      if (_shouldRetry) unawaited(_reconnect());
    }
  }

  void _onState() {
    final auth = snapshot.value['auth'];
    if (auth == 'ready' || auth == 'idle' || auth == 'error') {
      _timer?.cancel();
      _timer = null;
      if (auth != 'error') _attempt = 0;
      return;
    }
    if (!_shouldRetry) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null || _retrying || _attempt >= _delays.length) return;
    _timer = Timer(_delays[_attempt], () {
      _timer = null;
      _attempt++;
      unawaited(_reconnect());
    });
  }

  Future<void> _reconnect() async {
    if (_retrying || !_shouldRetry) return;
    _retrying = true;
    try {
      await channel.invokeMethod<void>('reconnect');
    } on PlatformException {
      // 连接失败会回到 retry 状态，由状态监听按退避继续重试。
    } finally {
      _retrying = false;
      if (mounted) _onState();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
