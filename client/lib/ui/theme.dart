import 'package:material_ui/material_ui.dart';

/// The same grays as in Music Player.
abstract final class Grays {
  static const window = Color(0xFF111112);
  static const panel = Color(0xFF1B1B1D);
  static const hover = Color(0xFF29292C);
  static const raised = Color(0xFF323236);
  static const line = Color(0xFF3E3E43);
  static const faint = Color(0xFFA9A9B0);
  static const text = Color(0xFFF4F4F5);
}

ThemeData buildTheme() {
  const blue = Color(0xFF3B8CFF);
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );
  return ThemeData(
    splashFactory: NoSplash.splashFactory,
    scaffoldBackgroundColor: Grays.window,
    colorScheme: const ColorScheme.dark(
      primary: blue,
      onPrimary: Colors.white,
      secondary: blue,
      onSecondary: Colors.white,
      surface: Grays.panel,
      onSurface: Grays.text,
      onSurfaceVariant: Grays.faint,
      surfaceContainerLow: Grays.panel,
      surfaceContainer: Grays.hover,
      surfaceContainerHigh: Grays.hover,
      surfaceContainerHighest: Grays.raised,
      secondaryContainer: Grays.raised,
      onSecondaryContainer: Grays.text,
      primaryContainer: blue,
      onPrimaryContainer: Colors.white,
      outline: Grays.line,
      outlineVariant: Grays.hover,
      error: Color(0xFFFF7B72),
    ),
    appBarTheme: const AppBarThemeData(
      backgroundColor: Grays.window,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: const InputDecorationThemeData(
      border: OutlineInputBorder(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Grays.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Grays.raised,
      contentTextStyle: const TextStyle(color: Grays.text),
      behavior: SnackBarBehavior.floating,
      width: 420,
      shape: rounded,
    ),
    listTileTheme: ListTileThemeData(shape: rounded),
  );
}
