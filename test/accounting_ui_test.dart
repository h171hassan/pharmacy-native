import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/features/accounting/accounting_screen.dart';

ApiClient _client(MockClient mock) =>
    ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', httpClient: mock);

Map<String, dynamic> _empty() => {'ok': true, 'accounts': [], 'trial': [], 'entries': []};

/// سيرفر فيه حسابات مسجلة — القيود محتاجة حسابات حقيقية من السيرفر.
Map<String, dynamic> _withAccounts() => {
      'ok': true,
      'accounts': [
        {'code': '1100', 'name': 'نقدية', 'type': 'asset', 'balance': 0},
        {'code': '3100', 'name': 'رأس المال', 'type': 'equity', 'balance': 0},
      ],
      'trial': [],
      'entries': [],
    };

void main() {
  testWidgets('دليل الحسابات: السيرفر فاضي → رسالة واضحة، مفيش حسابات مخترعة بأرصدة صفر',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    final mock = MockClient((req) async => http.Response(jsonEncode(_empty()), 200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('دليل الحسابات'));
    await tester.pumpAndSettle();
    // مفيش قايمة مكتوبة في الكود: رسالة إن مفيش حسابات على السيرفر + زرار الإضافة.
    expect(find.textContaining('مفيش حسابات مسجلة على السيرفر'), findsWidgets);
    expect(find.text('1010 · نقدية'), findsNothing);
    expect(find.text('2010 · موردين'), findsNothing);
    expect(find.text('إضافة حساب'), findsOneWidget);
  });

  testWidgets('إضافة حساب: بيتبعت POST لـ /api/accounting/accounts', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    final calls = <String>[];
    Map<String, dynamic>? sentBody;
    final mock = MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      if (req.method == 'POST') sentBody = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode(_empty()), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دليل الحسابات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة حساب'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'الكود'), '1400');
    await tester.enterText(find.widgetWithText(TextField, 'الاسم'), 'أصول ثابتة');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(calls, contains('POST /api/accounting/accounts'));
    expect(sentBody?['code'], '1400');
    expect(sentBody?['name'], 'أصول ثابتة');
    expect(sentBody?['type'], 'asset');
  });

  testWidgets('إضافة حساب: السيرفر رفض المسار → رسالة بالسبب مش شاشة فاضية', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    final mock = MockClient((req) async {
      if (req.method == 'POST') {
        return http.Response(jsonEncode({'ok': false, 'error': 'المسار غير موجود'}), 404,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_empty()), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دليل الحسابات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة حساب'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'الكود'), '1400');
    await tester.enterText(find.widgetWithText(TextField, 'الاسم'), 'أصول ثابتة');
    await tester.tap(find.text('حفظ'));
    // أي كتابة بترجع 404 بتتعاد مرة بعد ثانية (D1 read-after-write)،
    // فالخطأ بيظهر بعد كده.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('مش قادر أضيف الحساب'), findsOneWidget);
  });

  testWidgets('إضافة حساب: كود أو اسم فاضي → منع الإرسال', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    var posts = 0;
    final mock = MockClient((req) async {
      if (req.method == 'POST') posts++;
      return http.Response(jsonEncode(_empty()), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دليل الحسابات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إضافة حساب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    expect(posts, 0);
    expect(find.text('الكود والاسم مطلوبين'), findsOneWidget);
  });

  testWidgets('دفتر اليومية: فاضي → empty state وزرار قيد جديد', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    final mock = MockClient((req) async => http.Response(jsonEncode(_empty()), 200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دفتر اليومية'));
    await tester.pumpAndSettle();
    expect(find.text('مفيش قيود في الفترة دي'), findsOneWidget);
    expect(find.text('قيد جديد'), findsOneWidget);
  });

  testWidgets('قيد جديد: بيتبعت سطرين متوازنين لـ /api/accounting/entries', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    Map<String, dynamic>? body;
    final mock = MockClient((req) async {
      if (req.method == 'POST') body = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(jsonEncode(_withAccounts()), 200,
          headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دفتر اليومية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قيد جديد'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'البيان'), 'إيداع خزينة');
    await tester.enterText(find.widgetWithText(TextField, 'الحساب المدين'), '1100');
    await tester.enterText(find.widgetWithText(TextField, 'الحساب الدائن'), '3100');
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '250');
    await tester.tap(find.text('حفظ القيد'));
    await tester.pumpAndSettle();

    final lines = (body?['lines'] as List).cast<Map>();
    expect(lines.length, 2);
    final debit = lines.fold<double>(0, (a, l) => a + ((l['debit'] as num?)?.toDouble() ?? 0));
    final credit = lines.fold<double>(0, (a, l) => a + ((l['credit'] as num?)?.toDouble() ?? 0));
    expect(debit, 250);
    expect(lines.first['account_code'], '1100');
    expect(lines.last['account_code'], '3100');
    expect((body?['entry_date'] as String).length, 10);
    expect(credit, 250);
  });

  testWidgets('قيد جديد: مبلغ فاضي → مفيش إرسال ورسالة توضيح', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1500));
    var posts = 0;
    final mock = MockClient((req) async {
      if (req.method == 'POST') posts++;
      return http.Response(jsonEncode(_withAccounts()), 200,
          headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(home: AccountingScreen(api: _client(mock), role: 'owner')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('دفتر اليومية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قيد جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'الحساب المدين'), '1100');
    await tester.enterText(find.widgetWithText(TextField, 'الحساب الدائن'), '3100');
    await tester.tap(find.text('حفظ القيد'));
    await tester.pumpAndSettle();

    expect(posts, 0);
    expect(find.text('الحساب المدين والدائن والمبلغ مطلوبين'), findsOneWidget);
  });
}
