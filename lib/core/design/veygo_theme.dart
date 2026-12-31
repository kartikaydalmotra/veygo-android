import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;

import 'veygo_design.dart';

abstract final class VeygoTheme {
  static ThemeData light({ThemeData? base}) {
    final original = base ?? ThemeData.light(useMaterial3: true);

    final scheme =
        ColorScheme.fromSeed(
          seedColor: VeygoColors.primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: VeygoColors.primary,
          onPrimary: VeygoColors.black,
          secondary: VeygoColors.primaryDark,
          onSecondary: VeygoColors.black,
          surface: VeygoColors.surface,
          onSurface: VeygoColors.heading,
          error: VeygoColors.error,
          onError: Colors.white,
          outline: VeygoColors.secondary,
          outlineVariant: VeygoColors.border,
        );

    // Construct Material 3 defaults without the deprecated copyWith flag.
    final materialBase = original.useMaterial3
        ? original
        : ThemeData.from(
            colorScheme: original.colorScheme,
            textTheme: original.textTheme,
            useMaterial3: true,
          );

    return materialBase.copyWith(
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      colorScheme: scheme,
      scaffoldBackgroundColor: VeygoColors.background,
      primaryColor: VeygoColors.primary,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,

      textTheme: original.textTheme.apply(
        bodyColor: VeygoColors.heading,
        displayColor: VeygoColors.heading,
      ),

      appBarTheme: const AppBarTheme(
        backgroundColor: VeygoColors.surface,
        foregroundColor: VeygoColors.heading,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          color: VeygoColors.heading,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
      ),

      cardTheme: CardThemeData(
        color: VeygoColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: VeygoRadius.card,
          side: const BorderSide(color: VeygoColors.border),
        ),
      ),

      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: VeygoColors.primary,
          foregroundColor: VeygoColors.black,
          minimumSize: const Size(48, VeygoSize.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: VeygoRadius.button),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: VeygoColors.primary,
          foregroundColor: VeygoColors.black,
          elevation: 0,
          minimumSize: const Size(48, VeygoSize.buttonHeight),
          shape: RoundedRectangleBorder(borderRadius: VeygoRadius.button),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: VeygoColors.heading,
          minimumSize: const Size(48, VeygoSize.buttonHeight),
          side: const BorderSide(color: VeygoColors.border),
          shape: RoundedRectangleBorder(borderRadius: VeygoRadius.button),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: VeygoColors.success,
          minimumSize: const Size(48, 48),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: VeygoColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: const TextStyle(color: VeygoColors.secondary, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: VeygoRadius.button,
          borderSide: const BorderSide(color: VeygoColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: VeygoRadius.button,
          borderSide: const BorderSide(color: VeygoColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: VeygoRadius.button,
          borderSide: const BorderSide(color: VeygoColors.success, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: VeygoRadius.button,
          borderSide: const BorderSide(color: VeygoColors.error),
        ),
      ),

      dividerTheme: const DividerThemeData(
        color: VeygoColors.border,
        thickness: 1,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: VeygoColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: VeygoRadius.sheet),
      ),

      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: VeygoColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(VeygoRadius.xl),
          ),
        ),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: VeygoColors.heading,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: VeygoRadius.button),
      ),

      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: VeygoColors.primary,
      ),
    );
  }
}
