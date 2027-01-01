import 'package:material_ui/material_ui.dart';

/// The colors to choose from. Each has its own app icon; see tool/make_icons.py.
enum Accent {
  blue('Blue', Color(0xFF3B8CFF), Colors.white),
  purple('Purple', Color(0xFF8F63F4), Colors.white),
  green('Green', Color(0xFF1ED760), Colors.black),
  red('Red', Color(0xFFF0434E), Colors.white);

  final String label;
  final Color color, onColor;
  const Accent(this.label, this.color, this.onColor);
}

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

/// A hand over everything that can be clicked. By default, only browsers get one.
const clickable = WidgetStateMouseCursor.clickable;

ThemeData buildTheme(Accent accent) {
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(10),
  );
  const button = ButtonStyle(mouseCursor: clickable);
  return ThemeData(
    textButtonTheme: const TextButtonThemeData(style: button),
    filledButtonTheme: const FilledButtonThemeData(style: button),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: button),
    iconButtonTheme: const IconButtonThemeData(style: button),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      mouseCursor: clickable,
    ),
    tabBarTheme: const TabBarThemeData(mouseCursor: clickable),
    popupMenuTheme: const PopupMenuThemeData(mouseCursor: clickable),
    checkboxTheme: const CheckboxThemeData(mouseCursor: clickable),
    splashFactory: NoSplash.splashFactory,
    scaffoldBackgroundColor: Grays.window,
    colorScheme: ColorScheme.dark(
      primary: accent.color,
      onPrimary: accent.onColor,
      secondary: accent.color,
      onSecondary: accent.onColor,
      surface: Grays.panel,
      onSurface: Grays.text,
      onSurfaceVariant: Grays.faint,
      surfaceContainerLow: Grays.panel,
      surfaceContainer: Grays.hover,
      surfaceContainerHigh: Grays.hover,
      surfaceContainerHighest: Grays.raised,
      secondaryContainer: Grays.raised,
      onSecondaryContainer: Grays.text,
      primaryContainer: accent.color,
      onPrimaryContainer: accent.onColor,
      outline: Grays.line,
      outlineVariant: Grays.hover,
      error: const Color(0xFFFF7B72),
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
    // Would turn into the accent color while hovered, and so disappear.
    switchTheme: SwitchThemeData(
      mouseCursor: clickable,
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) &&
                !states.contains(WidgetState.disabled)
            ? accent.onColor
            : null,
      ),
    ),
    listTileTheme: ListTileThemeData(shape: rounded, mouseCursor: clickable),
  );
}
