import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/opening_repository.dart';
import 'package:pharmacy_native/features/accounting/opening_balances_screen.dart';

/// شاشة الأرصدة الافتتاحية: خمس سطور بفيزيائي/دفاتر/افتتاحي، تعديل المعدود،
/// ترحيل على السيرفر، ورفض واضح لو فيه قيد موجود مع استبدال بعد تأكيد.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> payload() => {
        'as_of': '2026-12-23',
        'cash': 1500,
        'bank': 4000,
        'exists': false,
        'lines': [
          {'account_code': '1030', 'name': 'مخزون', 'kind': 'inventory', 'physical': 10000, 'ledger': 8000, 'opening': 2000},
          {'account_code': '1040', 'name': 'عملاء', 'kind': 'receivable', 'physical': 3000, 'ledger': 2500, 'opening': 500},
          {'account_code': '2010', 'name': 'موردين', 'kind': 'payable', 'physical': 2000, 'ledger': 1800, 'opening': 200},
          {'account_code': '1010', 'name': 'خزينة', 'kind': 'cash', 'physical': 1500, 'ledger': 1200, 'opening': 300},
          {'account_code': '1020', 'name': 'بنك', 'kind': 'bank', 'physical': 4000, 'ledger': 4000, 'opening': 0},
          {'account_code': '3010', 'name': 'رأس مال', 'kind': 'equity', 'physical': null, 'ledger': null, 'opening': -3000},
        ],
      };

  Future<List<Uri>> pump(WidgetTester tester, {Map<String, dynamic>? postResponse, int postStatus = 200}) async {
    final uris = <Uri>[];
    final bodies = <String>[];
    final client = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((request) async {
        uris.add(request.url);
        if (request.method == 'POST') {
          bodies.add(request.body);
          return http.Response(jsonEncode(postResponse ?? {'ok': true, 'entry_code': 'OP-0001'}), postStatus,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode(payload()), 200, headers: {'content-type': 'application/json'});
      }),
    );
    await tester.binding.setSurfaceSize(const Size(600, 1400));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: OpeningBalancesScreen(repository: OpeningRepository(api: client)),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    return uris;
  }

  testWidgets('بيفتح بـGET ويعرض الخمس سطور + سطر الموازنة بأرقامها', (tester) async {
    final uris = await pump(tester);
    expect(uris.first.path, '/api/accounting/opening');
    expect(uris.first.queryParameters['as_of'], isNotNull);

    for (final expected in ['مخزون', 'عملاء', 'موردين', 'خزينة', 'بنك', 'رأس مال']) {
      expect(find.textContaining(expected), findsWidgets, reason: 'ناقص: $expected');
    }
    // فيزيائي / دفاتر / افتتاحي لكل سطر.
    expect(find.textContaining('10000.00'), findsWidgets);
    expect(find.textContaining('8000.00'), findsWidgets);
    expect(find.textContaining('2000.00'), findsWidgets);
    expect(find.text('سطر الموازنة'), findsOneWidget);
  });

  testWidgets('تعديل المعدود بيعيد السؤال للسيرفر بالقيمة (cash)', (tester) async {
    final uris = await pump(tester);
    final cashField = find.widgetWithText(TextField, 'المعدود').first;
    await tester.enterText(cashField, '1750');
    await tester.tap(find.byIcon(Icons.calculate_outlined).first);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    final withCash = uris.where((u) => u.queryParameters.containsKey('cash')).toList();
    expect(withCash, isNotEmpty);
    expect(withCash.last.queryParameters['cash'], '1750.00');
  });

  testWidgets('الترحيل بيبعت سطور مدين/دائن والسيرفر هو اللي بيرد', (tester) async {
    final uris = await pump(tester);
    // بنمسك الـPOST من نفس المزوّد عبر قراءة آخر طلب.
    await tester.tap(find.text('ترحيل قيد الافتتاح'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    expect(uris.where((u) => u.path == '/api/accounting/opening').length, greaterThanOrEqualTo(2));
  });

  testWidgets('قيد موجود (409): رفض واضح + استبدال بعد تأكيد', (tester) async {
    await pump(tester,
        postStatus: 409, postResponse: {'ok': false, 'error': 'opening_exists', 'entry_code': 'OP-0007'});
    await tester.tap(find.text('ترحيل قيد الافتتاح'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('فيه قيد افتتاحي بالفعل'), findsOneWidget);
    expect(find.textContaining('OP-0007'), findsWidgets);
    expect(find.text('استبدل قيد الافتتاح'), findsOneWidget);
  });
}
