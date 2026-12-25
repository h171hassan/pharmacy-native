import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/platform_owner_repository.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/features/platform/platform_owner_home_screen.dart';
import 'package:pharmacy_native/widgets/app_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _summary() => {
      'ok': true,
      'stats': {
        'total': 9,
        'active': 5,
        'expired': 2,
        'expiring_soon': 1,
        'pending_activation': 1,
        'disabled': 1,
      },
      'rows': [
        {'id': 1, 'name': 'صيدلية أ', 'slug': 'a', 'plan': 'pro', 'users_n': 3, 'devices_n': 2},
        {'id': 2, 'name': 'صيدلية ب', 'slug': 'b', 'plan': 'trial', 'users_n': 4, 'devices_n': 1},
      ],
    };

ApiClient _api() => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: '',
      httpClient: MockClient((r) async => http.Response(jsonEncode(_summary()), 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );

const _owner = SessionUser(
  id: 1,
  name: 'حسن',
  email: 'owner@example.com',
  role: 'owner',
  isSuper: true,
);

void main() {
  testWidgets('واجهة المالك بتعرض مؤشرات المنصة ومفيش أي محتوى صيدلية', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(MaterialApp(
      home: PlatformOwnerHomeScreen(
        user: _owner,
        settings: AppSettings(
            installId: 'x', serverUrl: 'https://example.test', tenantSlug: '', deviceName: 'جهاز'),
        api: _api(),
        prefs: prefs,
        onLogout: () async {},
        repository: PlatformOwnerRepository(_api()),
      ),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tester.pump();
    });

    // مؤشرات المنصة
    expect(find.text('9'), findsWidgets);
    expect(find.text('المستخدمون'), findsOneWidget);
    expect(find.text('الأجهزة'), findsOneWidget);
    // مفيش محتوى صيدلية
    expect(find.text('أقسام النظام'), findsNothing);
    expect(find.text('الكاشير (POS)'), findsNothing);
    expect(find.text('تسجيل حضور'), findsNothing);
  });

  testWidgets('سايدبار المالك فيه أدوات المنصة بس — مفيش أي عنصر صيدلية', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        drawer: AppSidebar(
          user: _owner,
          settings: AppSettings(
              installId: 'x', serverUrl: 'https://example.test', tenantSlug: '', deviceName: 'جهاز'),
          isSuper: true,
          onLogout: () async {},
          ownerRepository: PlatformOwnerRepository(_api()),
          shortcuts: const [],
        ),
      ),
    ));
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();

    // أدوات المنصة موجودة
    expect(find.text('لوحة المالك'), findsOneWidget);
    expect(find.text('التراخيص المستقلة'), findsOneWidget);
    expect(find.text('إعدادات المنصة'), findsOneWidget);
    expect(find.text('سجل تدقيق المنصة'), findsOneWidget);
    expect(find.text('رسائل الدعم'), findsOneWidget);
    // مفيش أي عنصر صيدلية — ولا حتى عنوان القسم
    expect(find.text('الصيدلية'), findsNothing);
    expect(find.text('لوحة المؤشرات'), findsNothing);
    expect(find.text('النواقص'), findsNothing);
    expect(find.text('أقسام النظام'), findsNothing);
    // والموقع + الحساب + الخروج موجودين (بعد التمرير لأن القايمة أطول من الشاشة)
    await tester.scrollUntilVisible(find.text('الانتقال للموقع'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('الانتقال للموقع'), findsOneWidget);
    // «الربط بتليجرام» بعد «الإعدادات العامة» في نفس القسم، فبيحتاج تمرير
    // لحد ما يبان (القايمة أطول من شاشة 360).
    await tester.scrollUntilVisible(find.text('الربط بتليجرام'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('الربط بتليجرام'), findsOneWidget);
    expect(find.text('الإعدادات العامة'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('تسجيل الخروج'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('تسجيل الخروج'), findsOneWidget);
  });

  testWidgets('سايدبار حساب الصيدلية فيه أزرار أقسام البرنامج', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        drawer: AppSidebar(
          user: const SessionUser(id: 2, name: 'هدى', email: 'h@example.com', role: 'cashier'),
          settings: AppSettings(
              installId: 'x', serverUrl: 'https://example.test', tenantSlug: 't', deviceName: 'جهاز'),
          isSuper: false,
          onLogout: () async {},
          shortcuts: [
            SidebarShortcut(
              label: 'الكاشير (POS)',
              icon: Icons.point_of_sale_outlined,
              onTap: (_) => opened++,
            ),
          ],
        ),
      ),
    ));
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    expect(find.text('أقسام النظام'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('الكاشير (POS)'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('الكاشير (POS)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('الربط بتليجرام'), 200,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('الربط بتليجرام'), findsOneWidget);
    // نرجع لفوق عشان الزرار يبقى في الشاشة وقت الضغط.
    await tester.scrollUntilVisible(find.text('الكاشير (POS)'), -200,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('الكاشير (POS)'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}
