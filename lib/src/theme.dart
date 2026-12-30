import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';

const brandSeed = Color(0xffc6ff66);
final themeMode = ValueNotifier(ThemeMode.system);

Color _pageColor(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xff080a0e)
    : const Color(0xfff5f7fa);

String themeModeName(ThemeMode mode) => switch (mode) {
  ThemeMode.system => 'system',
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
};

Future<void> loadThemeMode() async {
  try {
    final value = await channel.invokeMethod<String>('appearanceGet');
    themeMode.value = switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  } on MissingPluginException {
    themeMode.value = ThemeMode.system;
  } on PlatformException {
    themeMode.value = ThemeMode.system;
  }
}

Future<void> saveThemeMode(ThemeMode mode) async {
  await channel.invokeMethod<void>('appearanceSet', {
    'mode': themeModeName(mode),
  });
  themeMode.value = mode;
}

SystemUiOverlayStyle systemBars(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: brightness,
    statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: _pageColor(brightness),
    systemNavigationBarIconBrightness: dark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

ThemeData wallForgeTheme([Brightness brightness = Brightness.dark]) {
  final dark = brightness == Brightness.dark;
  final background = _pageColor(brightness);
  final surface = dark ? const Color(0xff15181e) : Colors.white;
  final control = dark ? const Color(0xff20242c) : const Color(0xfff1f4f8);
  final muted = dark ? const Color(0xffbdc5d1) : const Color(0xff536071);
  final subtle = dark ? const Color(0xff343a45) : const Color(0xffdce2ea);
  final accent = dark ? brandSeed : const Color(0xff456b20);
  final onAccent = dark ? const Color(0xff18200d) : Colors.white;
  final onSurface = dark ? const Color(0xfff7f9fc) : const Color(0xff131a23);

  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(15));
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(15),
    borderSide: BorderSide.none,
  );
  return ThemeData(
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: brandSeed,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
          primaryContainer: dark
              ? const Color(0xff303d22)
              : const Color(0xffe6efd9),
          onPrimaryContainer: dark
              ? const Color(0xffe5f5cf)
              : const Color(0xff263b13),
          surface: surface,
          surfaceTint: Colors.transparent,
          onSurface: onSurface,
          onSurfaceVariant: muted,
          outline: dark ? const Color(0xff8994a4) : const Color(0xff748091),
          outlineVariant: subtle,
          surfaceContainerLowest: dark ? background : surface,
          surfaceContainerLow: dark ? surface : background,
          surfaceContainer: control,
          surfaceContainerHigh: dark
              ? const Color(0xff272c35)
              : const Color(0xffebeff5),
          surfaceContainerHighest: dark
              ? const Color(0xff313742)
              : const Color(0xffe3e9f0),
        ),
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarThemeData(
      backgroundColor: background,
      foregroundColor: onSurface,
      systemOverlayStyle: systemBars(brightness),
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        color: onSurface,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surface,
      showDragHandle: true,
      dragHandleColor: subtle,
      dragHandleSize: const Size(42, 4),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 54),
        shape: shape,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: control,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: accent)),
      hintStyle: TextStyle(color: muted, fontSize: 15),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    dividerColor: subtle,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

class StatusView extends StatelessWidget {
  const StatusView(
    this.icon,
    this.title,
    this.action,
    this.onPressed, {
    super.key,
  });
  final IconData icon;
  final String title, action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: colors.surfaceContainerHigh,
              child: Icon(icon, color: colors.onSurfaceVariant, size: 32),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      ),
    );
  }
}
