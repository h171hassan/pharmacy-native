import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/report_models.dart';
import 'package:pharmacy_native/data/report_repository.dart';
import 'package:pharmacy_native/data/stocktake_repository.dart';
import 'package:pharmacy_native/features/reports/reports_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

/// نفس شكل السيرفر الحقيقي: دفتر الأستاذ بيرجع **objects** مش أرقام.
Map<String, dynamic> _report({
  double grossLedger = 4012.5,
  double profitLedger = 1200,
  double expensesLedger = 3800,
  double? netLedger,
  bool includeProfit = true,
  double p = 356,
  double t = 28703,
}) =>
    {
      'ok': true,
      'summary': {'n': 3, 'total': 1223.9, 'cash': 1223.9},
      'profit': {'p': p, 'cogs': 838},
      'expenses': {'t': t},
      'profit_ledger': {
        'gross_profit': grossLedger,
        if (includeProfit) 'profit': profitLedger,
        if (netLedger != null) 'net_profit': netLedger,
        'rows': 12,
      },
      'expenses_ledger': {
        'total': expensesLedger,
        'rows': [
          {'account': 'مصروفات إيجار', 'amount': 200},
          {'account': 'كهرباء', 'amount': 100},
        ],
      },
      'top': [
        {'name': 'بانادول', 'qty': 6, 'revenue': 267, 'profit': 87},
      ],
      'byBatch': [],
      'dead': [],
      'expiry': [],
      'movements': [],
    };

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

  group('دفتر الأستاذ بييجي object مش رقم', () {
    test('profit_ledger object → المجمل من gross_profit، والمصروفات من total', () {
      final data = ReportData.fromJson(_report(netLedger: 3712.5));
      expect(data.profitLedger, 4012.5, reason: 'gross_profit = مجمل');
      expect(data.expensesLedger, 3800);
      expect(data.expensesLedgerRows, 2);
      expect(data.net, 3712.5, reason: 'net_profit هو الأولوية');
      // الأرقام القديمة لسه موجودة كاحتياطي
      expect(data.grossProfit, 356);
      expect(data.expenses, 28703);
    });

    test('من غير net_profit → الصافي = profit_ledger.profit (مش gross − expenses)', () {
      final data = ReportData.fromJson(_report());
      expect(data.net, 1200, reason: 'profit_ledger.profit صافي مباشر');
      // 4012.5 − 3800 = 212.5 — الطرح ده بيخصم تكلفة البضاعة مرتين، ممنوع.
      expect(data.net, isNot(212.5));
      expect(data.net, isNot(4012.5 - 3800));
    });

    test('من غير profit ولا net_profit → null («—») مش رقم محسوب', () {
      final data = ReportData.fromJson(_report(includeProfit: false));
      expect(data.net, isNull);
      expect(data.profitLedger, 4012.5, reason: 'المجمل لسه معروف');
    });

    test('شكل غريب (نص مش رقم) → null مش صفر', () {
      final data = ReportData.fromJson({
        'summary': {'n': 0, 'total': 0},
        'profit': {'p': 10, 'cogs': 5},
        'expenses': {'t': 4},
        'profit_ledger': {'gross_profit': 'مش رقم'},
        'expenses_ledger': {'total': null},
      });
      expect(data.profitLedger, isNull, reason: 'ممنوع صفر مخترع');
      expect(data.expensesLedger, isNull);
      expect(data.net, isNull);
    });
  });

  testWidgets('كروت التقارير بتعرض أرقام الأستاذ مش صفر', (tester) async {
    _bigScreen(tester);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/accounting/pnl') {
        return http.Response(jsonEncode({'ok': true, 'net_profit': 3712.5}), 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_report(netLedger: 3712.5)), 200,
          headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: ReportsScreen(
        role: 'manager',
        reports: ReportRepository(db: db, api: _client(mock)),
        stocktake: StocktakeRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);

    expect(find.text('4012.50 ج.م'), findsOneWidget, reason: 'مجمل الربح من الأستاذ');
    expect(find.text('إجمالي المصروفات (شامل تكلفة البضاعة)'), findsOneWidget);
    expect(find.text('3800.00 ج.م'), findsWidgets, reason: 'إجمالي مصروفات الأستاذ');
    expect(find.text('3712.50 ج.م'), findsOneWidget, reason: 'صافي الربح');
    // الكارت بيتعرض بالرقم الصح — لو كان بيقرا الأوبجكت غلط كان طلع 0.00.
    expect(find.text('4012.50 ج.م'), findsOneWidget);
    expect(find.text('3712.50 ج.م'), findsOneWidget);
  });

  testWidgets('فلتر فرع: branch_id بيتبعت للـP&L، ولو السيرفر تجاهله بيقول كل الفروع',
      (tester) async {
    _bigScreen(tester);
    final pnlUrls = <String>[];
    final mock = MockClient((req) async {
      if (req.url.path == '/api/accounting/pnl') {
        pnlUrls.add(req.url.toString());
        // السيرفر بيتجاهل branch_id: بيرجّع branch_id = null (كل الفروع).
        return http.Response(jsonEncode({'ok': true, 'net_profit': 3712.5, 'branch_id': null}), 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_report()), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: ReportsScreen(
        role: 'manager',
        branchId: 1003,
        branchName: 'الفرع الرئيسي',
        reports: ReportRepository(db: db, api: _client(mock)),
        stocktake: StocktakeRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);

    expect(pnlUrls.any((u) => u.contains('branch_id=1003')), isTrue,
        reason: 'الطلب لازم يبعت branch_id');
    expect(find.text('صافي الربح (كل الفروع)'), findsOneWidget,
        reason: 'السيرفر رجّع نفس رقم كل الفروع → لازم يتحذّر');
    expect(find.text('الرقم لكل الفروع — دفتر الأستاذ مش بيرجّع فلتر الفرع'), findsOneWidget);
  });

  testWidgets('فلتر فرع: لو السيرفر فلتر فعلًا، الكارت بيفضل «من الأستاذ» برقم الفرع',
      (tester) async {
    _bigScreen(tester);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/accounting/pnl') {
        final branch = req.url.queryParameters.containsKey('branch_id');
        return http.Response(
            jsonEncode({'ok': true, 'net_profit': branch ? 500.0 : 3712.5, 'branch_id': branch ? 1003 : null}),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_report()), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: ReportsScreen(
        role: 'manager',
        branchId: 1003,
        branchName: 'الفرع الرئيسي',
        reports: ReportRepository(db: db, api: _client(mock)),
        stocktake: StocktakeRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);

    expect(find.text('صافي الربح (من الأستاذ)'), findsOneWidget);
    expect(find.text('500.00 ج.م'), findsOneWidget, reason: 'رقم الفرع مش رقم كل الفروع');
    expect(find.text('صافي الربح (كل الفروع)'), findsNothing);
  });

  testWidgets('نطاق جديد: صافي النطاق القديم مابيفضلش معروض', (tester) async {
    _bigScreen(tester);
    var failReports = false;
    final mock = MockClient((req) async {
      if (req.url.path == '/api/accounting/pnl') {
        return http.Response(
            jsonEncode({'ok': true, 'net_profit': 3712.5, 'branch_id': 1003}), 200,
            headers: {'content-type': 'application/json'});
      }
      if (failReports) {
        return http.Response(jsonEncode({'ok': false, 'error': 'خادم مشغول'}), 500,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_report(netLedger: 3712.5)), 200,
          headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: ReportsScreen(
        role: 'manager',
        branchId: 1003,
        branchName: 'الفرع الرئيسي',
        reports: ReportRepository(db: db, api: _client(mock)),
        stocktake: StocktakeRepository(db: db, api: _client(mock)),
      ),
    ));
    await _settle(tester);
    expect(find.text('3712.50 ج.م'), findsOneWidget, reason: 'صافي النطاق الحالي');

    // نطاق تاني والسيرفر بيفشل → المفروض مايفضلش رقم الصافي القديم.
    failReports = true;
    await tester.tap(find.text('هذا الشهر'));
    await _settle(tester);

    expect(find.text('3712.50 ج.م'), findsNothing,
        reason: 'صافي نطاق قديم ممنوع يفضل معروض بعد فشل التحميل');
  });
}
