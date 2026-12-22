import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'services/bridge.dart';

const brandSeed = Color(0xffc6ff66);
final themeMode = ValueNotifier(ThemeMode.system);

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
    systemNavigationBarColor: dark
        ? const Color(0xff0d0e11)
        : const Color(0xfff6f7f3),
    systemNavigationBarIconBrightness: dark
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );
}

ThemeData wallForgeTheme([Brightness brightness = Brightness.dark]) {
  final dark = brightness == Brightness.dark;
  final background = dark ? const Color(0xff0d0e11) : const Color(0xfff6f7f3);
  final surface = dark ? const Color(0xff17181d) : Colors.white;
  final control = dark ? const Color(0xff23252b) : const Color(0xffeceee8);
  final muted = dark ? const Color(0xffb1b4be) : const Color(0xff62665d);
  final subtle = dark ? const Color(0xff35373f) : const Color(0xffd7dbd1);
  final accent = dark ? brandSeed : const Color(0xff456b20);
  final onAccent = dark ? const Color(0xff18200d) : Colors.white;
  final onSurface = dark ? const Color(0xfff4f4f6) : const Color(0xff20211e);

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
          surface: surface,
          onSurface: onSurface,
          onSurfaceVariant: muted,
          outlineVariant: subtle,
          surfaceContainer: control,
          surfaceContainerHigh: control,
          surfaceContainerHighest: control,
          primaryContainer: dark
              ? const Color(0xff303d22)
              : const Color(0xffe6efd9),
          onPrimaryContainer: dark
              ? const Color(0xffe5f5cf)
              : const Color(0xff263b13),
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
