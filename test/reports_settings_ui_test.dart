import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/report_repository.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:pharmacy_native/data/stocktake_repository.dart';
import 'package:pharmacy_native/features/reports/reports_screen.dart';
import 'package:pharmacy_native/features/settings/settings_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

const _reportJson = {
  'ok': true,
  'summary': {'n': 12, 'total': 1223.9, 'discount': 35.1, 'cash': 622.3, 'card': 203.1, 'credit': 122, 'insurance': 210},
  'profit': {'p': 356, 'cogs': 838},
  'expenses': {'t': 28703},
  'top': [
    {'name': 'بانادول إكسترا 24 قرص', 'qty': 6, 'revenue': 267, 'profit': 87},
    {'name': 'لانتوس سولوستار', 'qty': 1, 'revenue': 210, 'profit': 40},
  ],
  'byBatch': [
    {'name': 'بانادول', 'batch_no': 'PN2501', 'expiry_date': '2027-06-30', 'qty': 6, 'profit': 87},
  ],
  'dead': [
    {'name': 'صنف راكد', 'stock': 20, 'last_sale': null},
  ],
  'expiry': [
    {'product_name': 'سيبروفلوكساسين', 'batch_no': 'CI2506', 'expiry_date': '2026-11-30', 'qty_strips': 12},
  ],
  'movements': [
    {'product_name': 'بانادول', 'type': 'sale', 'qty_strips': 2, 'note': '', 'created_at': '2026-12-22 10:00'},
  ],
};

const _settingsJson = {
  'ok': true,
  'settings': {
    'pharmacy_name': 'Test: صيدلية اختبار',
    'tax_rate': '0',
    'cashier_pin_enabled': 1,
    'receipt_footer': 'شكرًا لزيارتكم',
    'max_discount_percent_cashier': '5',
  },
  'users': [
    {'id': 1006, 'name': 'Test', 'email': 'test@gmail.com', 'role': 'owner', 'active': 1, 'has_pin': 0},
    {'id': 1007, 'name': 'مستخدم تطوير', 'email': 'dev@test-pharmacy.com', 'role': 'manager', 'active': 1, 'has_pin': 1},
  ],
  'branches': [
    {'id': 1003, 'name': 'الفرع الرئيسي'},
  ],
  'warehouses': [
    {'id': 1, 'name': 'المخزن الرئيسي', 'branch_name': 'الفرع الرئيسي', 'active': 1},
  ],
};


/// قاعدة البيانات والشبكة شغالين بـI/O حقيقي، فبنصبر عليهم بـrunAsync
/// وبعدين بنعمل pump بدل pumpAndSettle (الـspinner بيلف على طول).
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 25; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// شاشة كبيرة عشان كل عناصر القوائم تتبني (ListView بيبني اللي على الشاشة بس).
void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  testWidgets('شاشة التقارير بتعرض أرقام التقرير والتصنيف', (tester) async {
    _bigScreen(tester);
    final mock = MockClient((req) async => http.Response(jsonEncode(_reportJson), 200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(
      home: ReportsScreen(
        role: 'manager',
        reports: ReportRepository(db: db, api: _client(mock)),
        stocktake: StocktakeRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);

    expect(find.text('التقارير والجرد'), findsOneWidget);
    expect(find.text('المبيعات'), findsOneWidget);
    // الرقم بيظهر مرتين: في كارت المبيعات وفي سطر «الإجمالي المدفوع» بالضريبة.
    expect(find.text('1223.90 ج.م'), findsWidgets);
    expect(find.text('الضريبة والتقريب'), findsOneWidget);
    expect(find.text('12 فاتورة'), findsOneWidget);
    expect(find.text('مجمل الربح'), findsOneWidget);
    expect(find.text('الأصناف وتصنيف ABC'), findsOneWidget);
    expect(find.text('بانادول إكسترا 24 قرص'), findsOneWidget);
    expect(find.text('A'), findsWidgets);
    // تبويب الجرد موجود وفاضي لحد ما نبدأ
    expect(find.text('الجرد'), findsOneWidget);
  });

  testWidgets('تبويب الجرد بيبدأ جلسة ويعرض البنود', (tester) async {
    _bigScreen(tester);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/reports') {
        return http.Response(jsonEncode(_reportJson), 200, headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/stocktake/start') {
        return http.Response(jsonEncode({'ok': true, 'id': 9}), 200, headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/stocktake/items') {
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': [
                {'id': 30, 'product_name': 'أتورفاستاتين', 'batch_no': 'AT2509', 'expiry_date': '2027-04-30', 'system_qty': 47},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': false}), 404);
    });
    await tester.pumpWidget(MaterialApp(
      home: ReportsScreen(
        role: 'manager',
        reports: ReportRepository(db: db, api: _client(mock)),
        stocktake: StocktakeRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);

    await tester.tap(find.text('الجرد'));
    await _settle(tester);
    expect(find.text('جرد المخزون'), findsOneWidget);

    await tester.ensureVisible(find.text('بدء جرد جديد'));
    await tester.pump();
    await tester.tap(find.text('بدء جرد جديد'), warnIfMissed: true);
    await _settle(tester);
    await _settle(tester);
    // ignore: avoid_print
    print('TEXTS: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').where((t) => t.isNotEmpty).join(' | ')}');
    expect(find.text('أتورفاستاتين'), findsOneWidget);
    expect(find.text('النظام 47 شريط'), findsOneWidget);
    expect(find.text('اعتماد الجرد'), findsOneWidget);
  });

  testWidgets('شاشة الإعدادات بتحمّل الحقول وتوريّ الفريق', (tester) async {
    _bigScreen(tester);
    final mock = MockClient((req) async => http.Response(jsonEncode(_settingsJson), 200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(
      home: SettingsScreen(
        role: 'manager',
        userName: 'مستخدم تطوير',
        repository: SettingsRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);

    expect(find.text('بيانات الصيدلية'), findsOneWidget);
    expect(find.text('الضرائب والفواتير'), findsOneWidget);
    expect(find.text('صلاحيات الأدوار (من الإعدادات)'), findsOneWidget);
    expect(find.text('Test: صيدلية اختبار'), findsOneWidget);

    await tester.tap(find.text('الفريق'));
    await _settle(tester);
    expect(find.text('2 عضو في الفريق'), findsOneWidget);
    expect(find.text('مستخدم تطوير'), findsOneWidget);
    expect(find.text('مالك'), findsOneWidget);
    expect(find.text('PIN مضبوط'), findsOneWidget);
  });

  testWidgets('الكاشير بيشوف رسالة إن الإعدادات للمدير فقط', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SettingsScreen(role: 'cashier', userName: 'كاشير'),
    ));
    await _settle(tester);
    expect(find.text('الإعدادات والفريق للمدير أو المالك فقط.'), findsOneWidget);
  });
}
