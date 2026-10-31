import 'package:flutter/material.dart';

ThemeData buildAppTheme() {
  final colors = ColorScheme.fromSeed(seedColor: const Color(0xff345fc6))
      .copyWith(
        primary: const Color(0xff345fc6),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xffeef2fb),
        onPrimaryContainer: const Color(0xff345fc6),
        secondary: const Color(0xff345fc6),
        onSecondary: Colors.white,
        secondaryContainer: const Color(0xffeef2fb),
        onSecondaryContainer: const Color(0xff345fc6),
        surface: Colors.white,
        onSurface: const Color(0xff1e283a),
        onSurfaceVariant: const Color(0xff657087),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: const Color(0xfff7f9fc),
        surfaceContainerHigh: const Color(0xffeef2fb),
        surfaceContainerHighest: const Color(0xffeef2fb),
        outline: const Color(0xff657087),
        outlineVariant: const Color(0xffe5eaf2),
        error: const Color(0xffb3261e),
        onError: Colors.white,
        errorContainer: const Color(0xfffff0ed),
        onErrorContainer: const Color(0xffb3261e),
      );
  final base = ThemeData(useMaterial3: true, colorScheme: colors);
  final text = base.textTheme
      .copyWith(
        headlineSmall: const TextStyle(
          fontSize: 24,
          height: 32 / 24,
          fontWeight: FontWeight.w600,
        ),
        titleLarge: const TextStyle(
          fontSize: 22,
          height: 28 / 22,
          fontWeight: FontWeight.w600,
        ),
        titleMedium: const TextStyle(
          fontSize: 16,
          height: 24 / 16,
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: const TextStyle(fontSize: 14, height: 20 / 14),
        bodySmall: const TextStyle(fontSize: 12, height: 16 / 12),
        labelSmall: const TextStyle(fontSize: 12, height: 16 / 12),
      )
      .apply(bodyColor: colors.onSurface, displayColor: colors.onSurface);
  final buttonStyle = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    textStyle: WidgetStatePropertyAll(text.labelLarge),
  );
  return base.copyWith(
    scaffoldBackgroundColor: const Color(0xfff7f9fc),
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(style: buttonStyle),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: buttonStyle.copyWith(
        side: WidgetStatePropertyAll(BorderSide(color: colors.outlineVariant)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: buttonStyle),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48))),
    ),
    checkboxTheme: CheckboxThemeData(
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.disabled)
              ? colors.onSurface.withValues(alpha: .38)
              : states.contains(WidgetState.selected)
              ? colors.primary
              : colors.outline,
          width: 2,
        ),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    ),
    dividerTheme: DividerThemeData(
      color: colors.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.primary,
      linearTrackColor: colors.outlineVariant,
      borderRadius: BorderRadius.circular(3),
      linearMinHeight: 5,
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide.none,
      backgroundColor: Colors.transparent,
      selectedColor: colors.primaryContainer,
      labelStyle: text.labelLarge?.copyWith(
        color: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? colors.primary
              : colors.onSurfaceVariant,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    ),
  );
}
