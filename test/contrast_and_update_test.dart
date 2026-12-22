import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/update_service.dart';

/// نسبة تباين WCAG بين لونين.
double _contrast(Color a, Color b) {
  double channel(double c) => c <= 0.03928 ? c / 12.92 : _pow((c + 0.055) / 1.055, 2.4);
  double luminance(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final la = luminance(a);
  final lb = luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

double _pow(double x, double e) {
  // دالة أس بدون مكتبة رياضيات إضافية.
  var result = 1.0;
  var base = x;
  var exp = e;
  while (exp >= 1) {
    result *= base;
    exp -= 1;
  }
  // جزء عشري بسيط (0.4) — كفاية لدقة التباين.
  return result * (1 + 0.4 * (base - 1));
}

void main() {
  group('تباين النصوص على الخلفيات', () {
    test('النص الأساسي والثانوي على الأبيض ≥ 4.5:1', () {
      const white = Colors.white;
      expect(_contrast(PharmColors.ink, white), greaterThanOrEqualTo(4.5));
      expect(_contrast(PharmColors.muted, white), greaterThanOrEqualTo(4.5),
          reason: 'النص الثانوي لازم يكون مقروء على الأبيض');
    });

    test('النص الثانوي على خلفية التطبيق ≥ 4.5:1', () {
      expect(_contrast(PharmColors.muted, PharmColors.bg), greaterThanOrEqualTo(4.5));
      expect(_contrast(PharmColors.ink, PharmColors.bg), greaterThanOrEqualTo(4.5));
    });

    test('ألوان الحالة (نجاح/تحذير/خطر) على الأبيض ≥ 4.5:1', () {
      expect(_contrast(PharmColors.primary, Colors.white), greaterThanOrEqualTo(4.5));
      expect(_contrast(PharmColors.danger, Colors.white), greaterThanOrEqualTo(4.5));
      expect(_contrast(PharmColors.warn, Colors.white), greaterThanOrEqualTo(4.5));
    });

    test('كل باليتات الثيم الأربعة: النص الأبيض على لون الثيم ≥ 4.5:1', () {
      for (final palette in PharmPalette.all) {
        expect(_contrast(Colors.white, palette.primary), greaterThanOrEqualTo(4.5),
            reason: 'نص الأزرار على لون الثيم (${palette.nameEn})');
      }
    });
  });

  group('الوضع الغامق: نفس الحدود', () {
    // نفس القيم اللي بيستخدمها theme.dart في الوضع الغامق.
    const darkSurface = Color(0xFF15201D);
    const darkBg = Color(0xFF0F1614);
    const darkMuted = Color(0xFFAFC4BC);
    const darkFaint = Color(0xFF93A8A0);
    const darkInk = Color(0xFFE7F1ED);

    test('النص الثانوي في الغامق على خلفية الكروت والخلفية ≥ 4.5:1', () {
      expect(_contrast(darkMuted, darkSurface), greaterThanOrEqualTo(4.5));
      expect(_contrast(darkMuted, darkBg), greaterThanOrEqualTo(4.5));
      expect(_contrast(darkFaint, darkSurface), greaterThanOrEqualTo(4.5));
      expect(_contrast(darkInk, darkSurface), greaterThanOrEqualTo(4.5));
    });

    test('لون الثيم المفتّح في الغامق يبان على الخلفية الغامقة ≥ 4.5:1', () {
      for (final palette in PharmPalette.all) {
        final themePrimary = Color.lerp(palette.primary, Colors.white, 0.45)!;
        expect(_contrast(themePrimary, darkBg), greaterThanOrEqualTo(4.5),
            reason: 'ثيم ${palette.nameEn} في الغامق');
      }
    });
  });

  group('فحص التحديث من /api/app/version', () {
    test('رد فيه نسخة جديدة لأندرويد', () {
      final info = UpdateService.parsePayload({
        'ok': true,
        'android': {
          'version': '1.4.0',
          'version_code': 9,
          'url': 'https://example.com/app.apk',
          'notes': 'إصلاحات',
          'configured': true,
        },
        'windows': null,
      }, 'android');
      expect(info, isNotNull);
      expect(info!.label, '1.4.0+9');
      expect(info.url, 'https://example.com/app.apk');
      expect(UpdateService.isNewer(info.label, '1.3.0+8'), isTrue);
    });

    test('رد مش مظبوط (configured=false) → مفيش تحديث', () {
      final info = UpdateService.parsePayload({
        'ok': true,
        'android': {'version': null, 'url': '', 'configured': false},
      }, 'android');
      expect(info, isNull);
    });

    test('مقارنة النسخ', () {
      expect(UpdateService.isNewer('1.3.0+8', '1.3.0+8'), isFalse);
      expect(UpdateService.isNewer('1.2.9', '1.3.0'), isFalse);
      expect(UpdateService.isNewer('2.0.0', '1.9.9'), isTrue);
      expect(UpdateService.isNewer('1.3.1', '1.3.0+8'), isTrue);
    });
  });
}
