import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // Veygo website brand colours
  static const Color green = Color(0xFF02CA51);
  static const Color greenDark = Color(0xFF00A943);

  static const Color black = Color(0xFF040403);
  static const Color heading = Color(0xFF111820);
  static const Color secondaryText = Color(0xFF64748B);

  static const Color background = Color(0xFFF2FAF5);
  static const Color white = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFE5EEE8);

  // Compatibility with older screens
  static const Color primaryBlue = green;
  static const Color textDark = heading;
  static const Color textMuted = secondaryText;
  static const Color navy = black;

  static ThemeData get lightTheme {
    return ThemeData(
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,

      useMaterial3: true,
      scaffoldBackgroundColor: white,
      fontFamily: 'Roboto',
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        primary: green,
        secondary: greenDark,
        surface: white,
        brightness: Brightness.light,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: white,
        foregroundColor: heading,
        elevation: 0,
        centerTitle: false,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: green,
          foregroundColor: white,
          elevation: 0,
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: const TextStyle(color: secondaryText, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: green, width: 1.5),
        ),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: heading,
          fontSize: 32,
          fontWeight: FontWeight.w800,
        ),
        headlineMedium: TextStyle(
          color: heading,
          fontSize: 26,
          fontWeight: FontWeight.w800,
        ),
        titleLarge: TextStyle(
          color: heading,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: TextStyle(color: heading, fontSize: 16),
        bodyMedium: TextStyle(color: secondaryText, fontSize: 14),
      ),
    );
  }
}
