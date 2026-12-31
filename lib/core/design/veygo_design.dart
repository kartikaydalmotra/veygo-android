import 'package:flutter/material.dart';

abstract final class VeygoColors {
  static const primary = Color(0xFF02CA51);
  static const primaryDark = Color(0xFF00A943);
  static const black = Color(0xFF040403);

  static const background = Color(0xFFF2FAF5);
  static const surface = Color(0xFFFFFFFF);

  static const heading = Color(0xFF111820);
  static const secondary = Color(0xFF64748B);
  static const border = Color(0xFFE5EEE8);

  static const success = Color(0xFF008A3B);
  static const error = Color(0xFFDC2626);
  static const warning = Color(0xFFB45309);
  static const info = Color(0xFF2563EB);

  static const primarySoft = Color(0xFFE6F9ED);
  static const errorSoft = Color(0xFFFEF2F2);
  static const warningSoft = Color(0xFFFFF7ED);
}

abstract final class VeygoSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  static const page = EdgeInsets.all(lg);
  static const card = EdgeInsets.all(lg);
  static const horizontal = EdgeInsets.symmetric(horizontal: lg);
}

abstract final class VeygoRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double full = 999;

  static final card = BorderRadius.circular(lg);
  static final button = BorderRadius.circular(md);
  static final sheet = BorderRadius.circular(xl);
}

abstract final class VeygoMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 250);
  static const slow = Duration(milliseconds: 350);

  static const curve = Curves.easeOutCubic;
}

abstract final class VeygoSize {
  static const double buttonHeight = 52;
  static const double inputHeight = 54;
  static const double touchTarget = 48;
  static const double iconSmall = 18;
  static const double iconNormal = 24;
  static const double iconLarge = 32;
}

abstract final class VeygoShadows {
  static const subtle = [
    BoxShadow(color: Color(0x08000000), blurRadius: 12, offset: Offset(0, 4)),
  ];

  static const floating = [
    BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, 8)),
  ];
}
