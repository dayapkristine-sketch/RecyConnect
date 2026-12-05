import 'package:flutter/material.dart';

class AppTheme {
  /// Brand teal (was green). Name kept so existing code still compiles.
  static const green = Color(0xFF0F9D8F);
  static const deepGreen = Color(0xFF0B6E65);
  static const lightAccent = Color(0xFF5EEAD4);
  static const verifiedBlue = Color(0xFF1877F2);

  // ---- Theme-aware helpers (use these instead of hard-coded colors) ----
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  /// Main accent color that is readable in both modes.
  static Color brand(BuildContext context) =>
      isDark(context) ? lightAccent : green;

  /// Soft green background for icon circles / empty states.
  static Color softGreen(BuildContext context) => isDark(context)
      ? lightAccent.withValues(alpha: 0.14)
      : const Color(0xFFE0F4F2);

  /// Secondary text color that is readable in both modes.
  static Color muted(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final dark = b == Brightness.dark;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: dark ? lightAccent : green,
          brightness: b,
        ).copyWith(
          surface: dark ? const Color(0xFF0F1717) : const Color(0xFFF0F2F5),
          onSurface: dark ? const Color(0xFFE7EFEE) : const Color(0xFF1C2B2A),
          onSurfaceVariant: dark
              ? const Color(0xFFB3C4C2)
              : const Color(0xFF5B6B6A),
        );

    final cardColor = dark ? const Color(0xFF1A2726) : Colors.white;
    final border = dark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFDDE3E3);
    final focus = dark ? lightAccent : green;
    final dialogColor = dark
        ? const Color(0xFF1B2928)
        : Colors.white;

    OutlineInputBorder outline(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c, width: w),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: cardColor,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dialogColor,
        surfaceTintColor: dark
            ? lightAccent.withValues(alpha: 0.04)
            : green.withValues(alpha: 0.035),
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: border),
        ),
        alignment: Alignment.center,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          height: 1.25,
        ),
        contentTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 15,
          height: 1.45,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardColor,
        selectedColor: dark
            ? lightAccent.withValues(alpha: 0.22)
            : const Color(0xFFCDEDEA),
        side: BorderSide(color: border),
        labelStyle: TextStyle(color: scheme.onSurface),
      ),
      dividerTheme: DividerThemeData(color: border),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark
            ? Colors.white.withValues(alpha: 0.07)
            : Colors.white.withValues(alpha: 0.95),
        border: outline(border),
        enabledBorder: outline(border),
        focusedBorder: outline(focus, 1.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        floatingLabelStyle: TextStyle(
          color: focus,
          fontWeight: FontWeight.w600,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        insetPadding: const EdgeInsets.all(16),
      ),
    );
  }
}
