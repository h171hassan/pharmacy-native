import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/amount_reader.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/features/accounting/accounting_reports_view.dart';
import 'package:pharmacy_native/features/accounting/accounting_screen.dart';

/// شاشات المحاسبة: مفيش صفر مخترع، مفيش صف مخفي، وفي تحذير لو المدين ≠ الدائن.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AmountReader', () {
    test('قيمة ناقصة أو مش رقم بتترجع null وبتتسجل — مش صفر', () {
      final r = AmountReader();
      expect(r.read(null, 'الرصيد'), isNull);
      expect(r.read('', 'الرصيد'), isNull);
      expect(r.read('مش رقم', 'الرصيد'), isNull);
      expect(r.hasMissing, isTrue);
      expect(r.text(null, 'الرصيد'), '—');
      expect(r.warning, contains('الرصيد'));
    });

    test('الرقم بيتقرا حتى لو جاي نص بفواصل', () {
      final r = AmountReader();
      expect(r.read('1,234.50', 'مبلغ'), 1234.5);
      expect(r.read(12.345, 'مبلغ'), closeTo(12.345, 0.0001));
      expect(r.read('0', 'مبلغ'), 0);
      expect(r.hasMissing, isFalse);
      expect(r.warning, isNull);
    });

    test('الحقول المكررة بتتسجل مرة واحدة', () {
      final r = AmountReader();
      r.read(null, 'مدين');
      r.read(null, 'مدين');
      expect(r.missing.length, 1);
    });
  });

  /// شاشة الحسابات بمزوّد HTTP وهمي.
  Future<void> pumpAccounting(WidgetTester tester, Map<String, dynamic> payload) async {
    final client = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-device',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((request) async {
        return http.Response(jsonEncode(payload), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await tester.binding.setSurfaceSize(const Size(600, 1000));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: AccountingScreen(api: client, role: 'owner'),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
  }

  testWidgets('ميزان المراجعة: كل حساب ليه رصيد بيظهر، وتحذير لو المدين ≠ الدائن', (tester) async {
    await pumpAccounting(tester, {
      'accounts': [
        {'code': '1010', 'name': 'نقدية', 'type': 'asset', 'balance': 500},
        {'code': '4010', 'name': 'مبيعات', 'type': 'revenue', 'balance': -500},
      ],
      'trial': [
        // حساب رصيده بس (مدين ودائن صفر) — لازم يظهر.
        {'code': '1010', 'name': 'نقدية', 'type': 'asset', 'debit': 0, 'credit': 0, 'balance': 500},
        {'code': '4010', 'name': 'مبيعات', 'type': 'revenue', 'debit': 0, 'credit': 450, 'balance': -450},
        {'code': '5010', 'name': 'تكلفة مبيعات', 'type': 'expense', 'debit': 100, 'credit': 0, 'balance': 100},
      ],
      'entries': [],
    });

    expect(find.textContaining('نقدية'), findsWidgets, reason: 'صف برصيد بس لازم يظهر');
    expect(find.textContaining('المدين مش مساوي للدائن'), findsWidgets);
    // المدين 100 والدائن 450 → فرق 350.
    expect(find.textContaining('350.00'), findsWidgets);
    expect(find.textContaining('الدفاتر متوازنة'), findsNothing);
  });

  testWidgets('ميزان متوازن: رسالة توازن ومفيش تحذير', (tester) async {
    await pumpAccounting(tester, {
      'accounts': [
        {'code': '1010', 'name': 'نقدية', 'type': 'asset', 'balance': 100},
      ],
      'trial': [
        {'code': '1010', 'name': 'نقدية', 'type': 'asset', 'debit': 100, 'credit': 0, 'balance': 100},
        {'code': '4010', 'name': 'مبيعات', 'type': 'revenue', 'debit': 0, 'credit': 100, 'balance': -100},
      ],
      'entries': [],
    });
    expect(find.textContaining('الدفاتر متوازنة'), findsWidgets);
    expect(find.textContaining('المدين مش مساوي للدائن'), findsNothing);
  });

  testWidgets('ميزان بأرقام مش مفهومة: بيظهر «—» وتحذير بالحقول بدل صفر', (tester) async {
    await pumpAccounting(tester, {
      'accounts': [
        {'code': '1010', 'name': 'نقدية', 'type': 'asset', 'balance': 'غير معروف'},
      ],
      'trial': [
        {'code': '1010', 'name': 'نقدية', 'type': 'asset', 'debit': 'x', 'credit': null, 'balance': '—'},
      ],
      'entries': [],
    });
    expect(find.textContaining('حقول ناقصة أو غير مفهومة'), findsWidgets);
    expect(find.textContaining('—'), findsWidgets);
  });

  test('مفيش قايمة حسابات مكتوبة في الكود (مفيش أرصدة صفر مخترعة)', () {
    final src = File('lib/features/accounting/accounting_screen.dart').readAsStringSync();
    expect(src.contains('_seedAccounts'), isFalse,
        reason: 'دليل الحسابات لازم ييجي من السيرفر بس');
    expect(src.contains("name: tr('رأس مال')"), isFalse);
    expect(src.contains('مفيش حسابات مسجلة على السيرفر لسه.'), isTrue,
        reason: 'لازم تظهر رسالة واضحة بدل قايمة مخترعة');
  });

  testWidgets('زرار بحث دفتر الأستاذ بيبحث بالكود المكتوب فعلًا', (tester) async {
    final uris = <Uri>[];
    final client = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-device',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((request) async {
        uris.add(request.url);
        if (request.url.path.endsWith('/api/accounting')) {
          // مفيش دليل حسابات → الشاشة بترجع لخانة الكود اليدوية.
          return http.Response(jsonEncode({'accounts': [], 'trial': [], 'entries': []}), 200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(
            jsonEncode({
              'rows': [
                {'entry_date': '2026-12-22', 'description': 'بيع', 'debit': 100, 'credit': 0},
              ],
              'balance': 100,
            }),
            200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await tester.binding.setSurfaceSize(const Size(600, 1000));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: Scaffold(body: AccountingReportsView(api: client)),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    // تاب دفتر الأستاذ.
    await tester.tap(find.text('دفتر أستاذ حساب'));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    // يكتب الكود ويضغط العدسة — من غير Enter.
    await tester.enterText(find.byType(TextField), '1010');
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    final ledger = uris.where((u) => u.path.endsWith('/api/accounting/ledger')).toList();
    expect(ledger, isNotEmpty, reason: 'لازم يبعت طلب أستاذ');
    expect(ledger.last.queryParameters['account_code'], '1010',
        reason: 'الطلب لازم ياخد الكود المكتوب في الخانة');
  });
}
