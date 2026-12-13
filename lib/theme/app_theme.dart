import 'package:flutter/material.dart';

// Silver Citron: keep bright pigment on the action, and dark ink on paper.
const citronSignal = Color(0xffdcf47b);
const citronInk = Color(0xff20291b);
const citronMast = Color(0xff212820);
const photoPanel = Color(0xff1c2422);

ThemeData buildAppTheme() {
  final colors = ColorScheme.fromSeed(seedColor: const Color(0xff314836))
      .copyWith(
        primary: const Color(0xff314836),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xffe5e9df),
        onPrimaryContainer: const Color(0xff314836),
        secondary: const Color(0xff314836),
        onSecondary: Colors.white,
        secondaryContainer: citronSignal,
        onSecondaryContainer: citronInk,
        surface: const Color(0xfff3f4ed),
        onSurface: const Color(0xff202720),
        onSurfaceVariant: const Color(0xff566056),
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Colors.white,
        surfaceContainer: const Color(0xfff3f4ed),
        surfaceContainerHigh: const Color(0xffe5e9df),
        surfaceContainerHighest: const Color(0xffe5e9df),
        outline: const Color(0xff566056),
        outlineVariant: const Color(0xffc5cabe),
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
    scaffoldBackgroundColor: const Color(0xfff3f4ed),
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
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
    ),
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
