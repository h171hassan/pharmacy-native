import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/features/settings/general_settings_screen.dart';
import 'package:pharmacy_native/widgets/app_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('الإعدادات العامة فيها الأربعة: التطبيق + الإشعارات + الطباعة + الباركود', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(
      home: GeneralSettingsScreen(
        prefs: prefs,
        settings: AppSettings(
            installId: 'x', serverUrl: 'https://example.test', tenantSlug: 't', deviceName: 'جهاز'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('الإعدادات العامة'), findsOneWidget);
    expect(find.text('اللون واللغة والوضع'), findsOneWidget);
    expect(find.text('إشعارات النظام'), findsOneWidget);
    expect(find.text('إعدادات الطباعة'), findsOneWidget);
    expect(find.text('إعدادات الباركود'), findsOneWidget);
  });

  testWidgets('مفتاح الإشعارات بيحفظ الحالة في الإعدادات', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPrefs.load();
    expect(prefs.notificationsEnabled, isFalse);

    await tester.pumpWidget(MaterialApp(
      home: GeneralSettingsScreen(
        prefs: prefs,
        settings: AppSettings(
            installId: 'x', serverUrl: 'https://example.test', tenantSlug: 't', deviceName: 'جهاز'),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(prefs.notificationsEnabled, isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(prefs.notificationsEnabled, isFalse);
  });

  testWidgets('السايدبار فيه «الإعدادات العامة» لكل حساب', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        drawer: AppSidebar(
          user: const SessionUser(id: 2, name: 'هدى', email: 'h@example.com', role: 'cashier'),
          settings: AppSettings(
              installId: 'x', serverUrl: 'https://example.test', tenantSlug: 't', deviceName: 'جهاز'),
          isSuper: false,
          onLogout: () async {},
          prefs: prefs,
        ),
      ),
    ));
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('الإعدادات العامة'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('الإعدادات العامة'), findsOneWidget);
  });
}
