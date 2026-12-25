import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/theme.dart';

/// حارس تباين الوضع الغامق: أي سطح بيستخدم mint/mintSoft كخلفية لازم يبقى
/// غامق في الوضع الغامق، والنص اللي فوقه يوصل 4.5:1 على الأقل.
///
/// السبب: قبل كده الأسطح دي كانت ثابتة فاتحة، والنص بيتحول فاتح في الوضع
/// الغامق، فبقى فاتح على فاتح (تباين شبه معدوم) في شاشة التفعيل وتنبيه تليجرام
/// وكروت الرئيسية.
void main() {
  double lum(Color c) {
    double ch(double v) =>
        v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
  }

  double ratio(Color a, Color b) {
    final la = lum(a), lb = lum(b);
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// الألوان المحسوبة جوه الشجرة (مش من context محفوظ: الـcontext بيفضل حيّ
  /// وبيرجع ثيم آخر شجرة اتبنت).
  Future<Map<String, Color>> colors(WidgetTester tester, Brightness brightness) async {
    late Map<String, Color> out;
    await tester.pumpWidget(MaterialApp(
      theme: buildPharmacyTheme(brightness: brightness),
      home: Builder(builder: (c) {
        out = {
          'mintSoft': PharmColors.mintSoftOf(c),
          'mint': PharmColors.mintOf(c),
          'surface': PharmColors.surfaceOf(c),
          'ink': PharmColors.inkOf(c),
          'muted': PharmColors.mutedOf(c),
          'textButton': Theme.of(c)
              .textButtonTheme
              .style!
              .foregroundColor!
              .resolve(<WidgetState>{})!,
        };
        return const SizedBox.shrink();
      }),
    ));
    // الثيم بيتغيّر بأنيميشن؛ من غير استقرار بنقيس ألوان الثيم القديم.
    await tester.pumpAndSettle();
    return out;
  }

  testWidgets('الأسطح الناعمة غامقة في الوضع الغامق وفاتحة في الفاتح', (tester) async {
    final dark = await colors(tester, Brightness.dark);
    final light = await colors(tester, Brightness.light);

    // الأسطح بقت مشتقة من لون الثيم اللي المستخدم اختاره، فبنختبر الخصيصة
    // (فاتح/غامق) مش قيمة ثابتة قديمة.
    expect(lum(light['mintSoft']!), greaterThan(0.8));
    expect(lum(light['mint']!), greaterThan(0.8));
    expect(light['surface'], Colors.white);

    expect(dark['mintSoft'], isNot(PharmColors.mintSoft));
    expect(dark['mint'], isNot(PharmColors.mint));
    expect(dark['surface'], isNot(Colors.white));
    expect(lum(dark['mintSoft']!), lessThan(0.1));
    expect(lum(dark['mint']!), lessThan(0.1));
    expect(lum(dark['surface']!), lessThan(0.1));
  });

  testWidgets('النص على كل سطح: 4.5:1 على الأقل في الوضعين', (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final c = await colors(tester, brightness);
      for (final textKey in ['ink', 'muted']) {
        for (final surfaceKey in ['mintSoft', 'mint', 'surface']) {
          final r = ratio(c[textKey]!, c[surfaceKey]!);
          expect(r, greaterThanOrEqualTo(4.5),
              reason: '${brightness.name}: $textKey على $surfaceKey = ${r.toStringAsFixed(2)}:1');
        }
      }
    }
  });

  testWidgets('أزرار النص مقروءة على خلفية الوضع الغامق', (tester) async {
    final dark = await colors(tester, Brightness.dark);
    final r = ratio(dark['textButton']!, const Color(0xFF0E1715));
    expect(r, greaterThanOrEqualTo(3.0),
        reason: 'زرار النص على الخلفية الغامقة = ${r.toStringAsFixed(2)}:1');
  });
}
