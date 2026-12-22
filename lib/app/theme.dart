import 'package:flutter/material.dart';

/// هوية نظام الصيدلية — نفس ألوان الواجهة الحالية (styles.css).
class PharmColors {
  static const primary = Color(0xFF0A7C5C);
  static const primaryDark = Color(0xFF075F47);
  static const accent = Color(0xFF12A37C);
  static const mint = Color(0xFFE6F4EF);
  static const mintSoft = Color(0xFFEEF6F3);
  static const bg = Color(0xFFF3F8F6);
  static const ink = Color(0xFF12312A);
  static const muted = Color(0xFF5B7169);
  static const line = Color(0xFFCFE2DB);
  static const danger = Color(0xFFC0392B);
  static const warn = Color(0xFFB7791F);
}

const String kFontFamily = 'Tajawal';

ThemeData buildPharmacyTheme() {
  final base = ThemeData.light(useMaterial3: true);
  final scheme = ColorScheme.fromSeed(seedColor: PharmColors.primary).copyWith(
    primary: PharmColors.primary,
    onPrimary: Colors.white,
    secondary: PharmColors.accent,
    surface: Colors.white,
    onSurface: PharmColors.ink,
    error: PharmColors.danger,
  );
  final text = base.textTheme
      .apply(fontFamily: kFontFamily, bodyColor: PharmColors.ink, displayColor: PharmColors.ink);

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: w),
      );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: PharmColors.bg,
    textTheme: text,
    appBarTheme: const AppBarTheme(
      backgroundColor: PharmColors.primary,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: kFontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: border(PharmColors.line),
      enabledBorder: border(PharmColors.line),
      focusedBorder: border(PharmColors.primary, 2),
      errorBorder: border(PharmColors.danger),
      focusedErrorBorder: border(PharmColors.danger, 2),
      labelStyle: const TextStyle(fontFamily: kFontFamily, color: PharmColors.muted),
      hintStyle: TextStyle(fontFamily: kFontFamily, color: PharmColors.muted.withValues(alpha: 0.8)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: PharmColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontFamily: kFontFamily, fontSize: 17, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: PharmColors.primary,
        textStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w600),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: PharmColors.primaryDark,
      contentTextStyle: TextStyle(fontFamily: kFontFamily, color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: const DividerThemeData(color: PharmColors.line, thickness: 1, space: 24),
  );
}
