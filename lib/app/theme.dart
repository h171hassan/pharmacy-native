import 'package:flutter/material.dart';

import 'app_prefs.dart';

/// هوية نظام الصيدلية — نفس ألوان الواجهة الحالية (styles.css).
class PharmColors {
  static const primary = Color(0xFF0A7C5C);
  static const primaryDark = Color(0xFF075F47);
  // أغمق شوية عشان يبقى مقروء على الأبيض (4.98:1).
  static const accent = Color(0xFF0C7F60);
  static const mint = Color(0xFFE6F4EF);
  static const mintSoft = Color(0xFFEEF6F3);
  static const bg = Color(0xFFF3F8F6);
  static const ink = Color(0xFF12312A);
  // أغمق من الأول عشان التباين على الأبيض يبقى 4.5:1 أو أكتر.
  static const muted = Color(0xFF41544C);

  /// النص الثانوي حسب وضع الشاشة: غامق على الفاتح، فاتح على الغامق (≥ 4.5:1).
  static Color mutedOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFFAFC4BC)
          : const Color(0xFF41544C);

  /// نص ثانوي أفتح شوية (تلميحات صغيرة) بنفس المنطق.
  /// النص الأساسي حسب الوضع.
  static Color inkOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFFE7F1ED) : ink;

  /// خلفية ناعمة (mint) حسب الوضع: فاتحة على الفاتح، وغامقة على الغامق.
  /// أي سطح بيستخدم mint/mintSoft كخلفية لازم يستخدم دي، وإلا النص الفاتح
  /// في الوضع الغامق يقع على خلفية فاتحة (تباين شبه معدوم).
  static Color mintSoftOf(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    // خليها معتمة (مش شفافة): بنركّب لون الثيم على سطح الشاشة، عشان التباين
    // يتحسب على لون فعلي والوضع الغامق يفضل غامق.
    return Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: dark ? 0.16 : 0.08),
      surfaceOf(context),
    );
  }

  static Color mintOf(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: dark ? 0.24 : 0.12),
      surfaceOf(context),
    );
  }

  /// سطح الكارت حسب الوضع (أبيض على الفاتح، غامق على الغامق).
  static Color surfaceOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1B2724) : Colors.white;

  static Color faintOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF93A8A0)
          : const Color(0xFF5A6E66);
  /// ألوان من الثيم الحالي (اللون اللي المستخدم اختاره) — أي عنصر مشترك
  /// (كارت/زر/شارة/سايدبار) لازم ياخد من هنا، مش من ثابت، وإلا اللون
  /// مايتغيّرش غير في الهيدر.
  static Color primaryOf(BuildContext context) => Theme.of(context).colorScheme.primary;

  static Color onPrimaryOf(BuildContext context) => Theme.of(context).colorScheme.onPrimary;

  static Color accentOf(BuildContext context) =>
      Theme.of(context).colorScheme.secondary;

  static Color lineOf(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF2A3A35)
      : const Color(0xFFCFE2DB);

  static Color dangerOf(BuildContext context) => Theme.of(context).colorScheme.error;

  static Color warnOf(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFFE0B25C)
      : const Color(0xFF9A6412);

  static const line = Color(0xFFCFE2DB);
  static const danger = Color(0xFFC0392B);
  static const warn = Color(0xFF9A6412);
}

const String kFontFamily = 'Tajawal';

ThemeData buildPharmacyTheme({PharmPalette? palette, Brightness brightness = Brightness.light}) {
  final pal = palette ?? PharmPalette.all.first;
  final dark = brightness == Brightness.dark;
  final base = dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
  final surface = dark ? const Color(0xFF15201D) : Colors.white;
  final ink = dark ? const Color(0xFFE7F1ED) : PharmColors.ink;
  // في الوضع الغامق بنفتّح لون الثيم عشان النص/الأيقونات عليه يبانوا (≥ 4.5:1).
  final themePrimary = dark ? Color.lerp(pal.primary, Colors.white, 0.45)! : pal.primary;
  final scheme = ColorScheme.fromSeed(seedColor: pal.primary, brightness: brightness).copyWith(
    primary: themePrimary,
    onPrimary: dark ? const Color(0xFF06231B) : Colors.white,
    secondary: pal.accent,
    surface: surface,
    onSurface: ink,
    error: PharmColors.danger,
  );
  final text = base.textTheme.apply(fontFamily: kFontFamily, bodyColor: ink, displayColor: ink);

  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: w),
      );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF0E1715) : Color.lerp(pal.mint, Colors.white, 0.55),
    textTheme: text,
    appBarTheme: AppBarTheme(
      backgroundColor: pal.primary,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: const TextStyle(
        fontFamily: kFontFamily,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: border(PharmColors.line),
      enabledBorder: border(PharmColors.line),
      focusedBorder: border(PharmColors.primary, 2),
      errorBorder: border(PharmColors.danger),
      focusedErrorBorder: border(PharmColors.danger, 2),
      labelStyle: TextStyle(fontFamily: kFontFamily, color: dark ? Color(0xFFAFC4BC) : PharmColors.muted),
      hintStyle: TextStyle(
          fontFamily: kFontFamily,
          color: (dark ? Color(0xFFAFC4BC) : PharmColors.muted).withValues(alpha: 0.8)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: pal.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(54),
        textStyle: const TextStyle(fontFamily: kFontFamily, fontSize: 17, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        // في الوضع الغامق الأخضر الغامق مش مقروء على الخلفية الغامقة.
        foregroundColor: dark ? themePrimary : pal.primary,
        textStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w600),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: pal.primaryDark,
      contentTextStyle: const TextStyle(fontFamily: kFontFamily, color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
    tabBarTheme: TabBarThemeData(
      // التبويب المفتوح: خلفية فاتحة واضحة + نص أبيض عريض، وغير المفتوح شفاف وباهت.
      labelColor: Colors.white,
      unselectedLabelColor: Colors.white.withValues(alpha: 0.62),
      indicator: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(10),
      ),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      labelStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w800, fontSize: 14),
      unselectedLabelStyle: const TextStyle(fontFamily: kFontFamily, fontWeight: FontWeight.w500, fontSize: 13.5),
    ),
    dividerTheme: const DividerThemeData(color: PharmColors.line, thickness: 1, space: 24),
  );
}
