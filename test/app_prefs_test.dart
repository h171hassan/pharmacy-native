import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/alerts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('إعدادات التطبيق', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('القيم الافتراضية: حسب النظام، عربي، أخضر، إشعارات مقفولة', () async {
      final prefs = await AppPrefs.load();
      expect(prefs.themeMode, ThemeMode.system);
      expect(prefs.languageId, 'ar');
      expect(prefs.direction, TextDirection.rtl);
      expect(prefs.palette.id, 'green');
      expect(prefs.notificationsEnabled, isFalse);
    });

    test('الوضع واللغة والثيم بيتحفظوا ويفضلوا بعد إعادة التحميل', () async {
      final prefs = await AppPrefs.load();
      await prefs.setThemeModeId('dark');
      await prefs.setLanguage('en');
      await prefs.setPalette('blue');
      await prefs.setNotifications(true);

      final reloaded = await AppPrefs.load();
      expect(reloaded.themeMode, ThemeMode.dark);
      expect(reloaded.languageId, 'en');
      expect(reloaded.direction, TextDirection.ltr);
      expect(reloaded.palette.id, 'blue');
      expect(reloaded.palette.primary, PharmPalette.byId('blue').primary);
      expect(reloaded.notificationsEnabled, isTrue);
    });

    test('الثيم بيتبني فاتح وغامق بلون الثيم المختار', () {
      final light = buildPharmacyTheme(palette: PharmPalette.byId('purple'));
      final dark = buildPharmacyTheme(palette: PharmPalette.byId('purple'), brightness: Brightness.dark);
      expect(light.brightness, Brightness.light);
      expect(dark.brightness, Brightness.dark);
      expect(light.colorScheme.primary, PharmPalette.byId('purple').primary);
      // في الغامق بنفتّح لون الثيم عشان النص عليه يبان.
      expect(dark.colorScheme.primary, Color.lerp(PharmPalette.byId('purple').primary, Colors.white, 0.45));
      // التبويب المفتوح ليه خلفية مختلفة عن غير المفتوح
      expect(light.tabBarTheme.indicator, isNotNull);
      expect(light.tabBarTheme.labelColor, isNot(light.tabBarTheme.unselectedLabelColor));
    });

    test('أربع ثيمات لونية متاحة بأسماء عربية وإنجليزية', () {
      expect(PharmPalette.all.length, 4);
      for (final palette in PharmPalette.all) {
        expect(palette.nameAr, isNotEmpty);
        expect(palette.nameEn, isNotEmpty);
        expect(PharmPalette.byId(palette.id).id, palette.id);
      }
      expect(PharmPalette.byId('unknown').id, 'green');
    });
  });

  group('التنبيهات', () {
    test('نواقص وصلاحيات قريبة وفرق عهدة وفشل مزامنة', () {
      final alerts = computeAlerts(
        AlertInput(
          lowStock: [(id: 1, name: 'بانادول', stock: 0, minStock: 5), (id: 2, name: 'كتافلام', stock: 20, minStock: 5)],
          nearExpiry: [
            (id: 3, name: 'أموكسيل', batch: 'AM1', expiry: '2026-12-30', daysLeft: 5),
            (id: 4, name: 'بعيد', batch: 'X1', expiry: '2028-01-01', daysLeft: 400),
          ],
          shiftDifference: (cashier: 'حسن', difference: -12.5),
          syncFailures: 2,
        ),
        today: DateTime(2026, 12, 22),
      );
      final kinds = alerts.map((a) => a.kind).toSet();
      expect(kinds, containsAll([AlertKind.lowStock, AlertKind.nearExpiry, AlertKind.shiftDifference, AlertKind.syncFailed]));
      // كتافلام فوق حد الطلب والصلاحية البعيدة مش تنبيهات
      expect(alerts.where((a) => a.title.contains('كتافلام')), isEmpty);
      expect(alerts.where((a) => a.title.contains('بعيد')), isEmpty);
      expect(alerts.firstWhere((a) => a.kind == AlertKind.lowStock).severity, 2); // مخزون صفر
    });

    test('المفاتيح فيها اليوم عشان التنبيه مايتكررش في نفس اليوم', () {
      final a1 = computeAlerts(AlertInput(lowStock: [(id: 1, name: 'صنف', stock: 1, minStock: 5)]), today: DateTime(2026, 12, 22));
      final a2 = computeAlerts(AlertInput(lowStock: [(id: 1, name: 'صنف', stock: 1, minStock: 5)]), today: DateTime(2026, 12, 23));
      expect(a1.first.key, isNot(a2.first.key));
      expect(a1.first.key, contains('2026-12-22'));
    });

    test('مفيش تنبيهات لما كل حاجة تمام', () {
      final alerts = computeAlerts(AlertInput(lowStock: [(id: 1, name: 'صنف', stock: 50, minStock: 5)]), today: DateTime(2026, 12, 22));
      expect(alerts, isEmpty);
    });
  });
}
