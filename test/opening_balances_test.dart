import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/opening_repository.dart';
import 'package:pharmacy_native/features/accounting/opening_balances_screen.dart';

/// الأرصدة الافتتاحية بالعقد الجديد: التطبيق بيبعت `cash` و`bank` بس،
/// والسيرفر بيرجّع `proposed` و`detail` و`no_cost_items` و`posted`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, dynamic> payload({bool posted = false}) => {
        'ok': true,
        'as_of': '2026-12-23',
        if (posted) 'posted': {'id': 4154, 'code': 'JE-13-XXXX-795', 'entry_date': '2026-12-23'},
        'proposed': [
          {'account_code': '1010', 'name': 'النقدية والخزنة', 'debit': 1060, 'credit': 0},
          {'account_code': '1020', 'name': 'البنك والمحافظ', 'debit': 500, 'credit': 0},
          {'account_code': '3010', 'name': 'أرصدة افتتاحية / رأس المال', 'debit': 0, 'credit': 1560},
        ],
        'no_cost_items': [
          {'id': 2079, 'name': 'صنف بلا تكلفة', 'qty': 30, 'value': 0},
        ],
        'detail': {
          'inventory': {'stock_cost': 385, 'ledger': 385, 'opening': 0},
          'receivables': {'customers': 0, 'ledger': 0, 'opening': 0},
          'payables': {'suppliers': 0, 'ledger': 0, 'opening': 0},
          'cash': {'counted': 1000, 'ledger': -60, 'opening': 1060},
          'bank': {'counted': 500, 'ledger': 0, 'opening': 500},
        },
        'equity': 1560,
        'totals': {'debit': 1560, 'credit': 1560},
      };

  /// بيمسك كل طلب (GET/POST) ويرجّع ردود مبرمجة.
  Future<({List<http.Request> requests})> pump(
    WidgetTester tester, {
    Map<String, dynamic>? postResponse,
    int postStatus = 200,
    bool posted = false,
  }) async {
    final requests = <http.Request>[];
    final client = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.method == 'POST') {
          return http.Response(
              jsonEncode(postResponse ?? {'ok': true, 'id': 4154, 'entry_code': 'JE-13-NEW-001'}),
              postStatus,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode(payload(posted: posted)), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await tester.binding.setSurfaceSize(const Size(700, 1600));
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
    return (requests: requests);
  }

  testWidgets('الشاشة فيها خانتين بس (نقدية وبنك) وتعرض المقترح من السيرفر', (tester) async {
    final r = await pump(tester);
    expect(r.requests.first.method, 'GET');
    expect(r.requests.first.url.path, '/api/accounting/opening');
    expect(r.requests.first.url.queryParameters['as_of'], isNotNull);

    expect(find.widgetWithText(TextField, 'النقدية في الدرج'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'رصيد البنك والمحافظ'), findsOneWidget);

    // المقترح زي ما رجع من السيرفر.
    expect(find.textContaining('1010'), findsWidgets);
    expect(find.textContaining('3010'), findsWidgets);
    expect(find.text('1560.00'), findsWidgets);
    // التفاصيل والأصناف بلا تكلفة.
    expect(find.textContaining('صنف بلا تكلفة'), findsWidgets);
    expect(find.text('1060.00'), findsWidgets);
  });

  testWidgets('«احسب المقترح» بيبعت cash وbank في GET', (tester) async {
    final r = await pump(tester);
    await tester.enterText(find.widgetWithText(TextField, 'النقدية في الدرج'), '1000');
    await tester.enterText(find.widgetWithText(TextField, 'رصيد البنك والمحافظ'), '500');
    await tester.tap(find.text('احسب المقترح بالأرقام دي'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();

    final withMoney =
        r.requests.where((q) => q.url.queryParameters.containsKey('cash')).toList();
    expect(withMoney, isNotEmpty);
    expect(withMoney.last.url.queryParameters['cash'], '1000.00');
    expect(withMoney.last.url.queryParameters['bank'], '500.00');
  });

  testWidgets('الترحيل بيبعت cash وbank بس — مفيش lines ولا حساب محلي', (tester) async {
    final r = await pump(tester);
    await tester.enterText(find.widgetWithText(TextField, 'النقدية في الدرج'), '1000');
    await tester.enterText(find.widgetWithText(TextField, 'رصيد البنك والمحافظ'), '500');
    await tester.tap(find.text('ترحيل قيد الافتتاح'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();

    final posts = r.requests.where((q) => q.method == 'POST').toList();
    expect(posts, hasLength(1));
    final body = jsonDecode(posts.single.body) as Map<String, dynamic>;
    expect(body.keys.toSet(), {'as_of', 'cash', 'bank'});
    expect(body['cash'], 1000.0);
    expect(body['bank'], 500.0);
    expect(body['as_of'], isA<String>());
    expect(find.textContaining('JE-13-NEW-001'), findsWidgets);
  });

  testWidgets('من غير مبالغ: مفيش POST خالص ورسالة واضحة', (tester) async {
    final r = await pump(tester);
    await tester.tap(find.text('ترحيل قيد الافتتاح'));
    await tester.pump();
    expect(r.requests.where((q) => q.method == 'POST'), isEmpty);
    expect(find.textContaining('أدخل النقدية أو رصيد البنك'), findsWidgets);
  });

  testWidgets('409 opening_exists: بيوري القيد الموجود، والاستبدال بيبعت replace:true', (tester) async {
    final r = await pump(
      tester,
      postStatus: 409,
      postResponse: {
        'ok': false,
        'error': 'الأرصدة الافتتاحية اتسجلت بالفعل (JE-13-OLD-777)',
        'code': 'opening_exists',
        'entry_id': 4154,
        'entry_code': 'JE-13-OLD-777',
      },
    );
    await tester.enterText(find.widgetWithText(TextField, 'النقدية في الدرج'), '1000');
    await tester.enterText(find.widgetWithText(TextField, 'رصيد البنك والمحافظ'), '500');
    await tester.tap(find.text('ترحيل قيد الافتتاح'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('فيه قيد افتتاحي بالفعل'), findsOneWidget);
    expect(find.textContaining('JE-13-OLD-777'), findsWidgets);

    await tester.tap(find.text('استبدل قيد الافتتاح'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();

    final posts = r.requests.where((q) => q.method == 'POST').toList();
    expect(posts.length, 2);
    final second = jsonDecode(posts.last.body) as Map<String, dynamic>;
    expect(second['replace'], isTrue);
    expect(second['cash'], 1000.0);
    expect(second['bank'], 500.0);
  });

  testWidgets('403 (دور أقل من manager): رسالة السيرفر + تنبيه الدور، مفيش ديالوج استبدال',
      (tester) async {
    await pump(tester,
        postStatus: 403, postResponse: {'ok': false, 'error': 'لا توجد صلاحية'});
    await tester.enterText(find.widgetWithText(TextField, 'النقدية في الدرج'), '1000');
    await tester.tap(find.text('ترحيل قيد الافتتاح'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();

    expect(find.textContaining('لا توجد صلاحية'), findsWidgets);
    expect(find.textContaining('محتاج دور مدير أو أعلى'), findsWidgets);
    expect(find.text('فيه قيد افتتاحي بالفعل'), findsNothing);
  });

  group('المستودع', () {
    test('POST بيبعت cash/bank بس، و409 بيرجع exists مع كود القيد', () async {
      final bodies = <Map<String, dynamic>>[];
      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        tenantSlug: 'test-pharmacy',
        httpClient: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response(
              jsonEncode({'ok': false, 'error': 'مسجل', 'code': 'opening_exists', 'entry_code': 'JE-9'}),
              409,
              headers: {'content-type': 'application/json'});
        }),
      );
      final repo = OpeningRepository(api: client);
      final result = await repo.post(asOf: '2026-12-23', cash: 1060.5, bank: 500);
      expect(result.ok, isFalse);
      expect(result.exists, isTrue);
      expect(result.entryCode, 'JE-9');
      expect(bodies.single.keys.toSet(), {'as_of', 'cash', 'bank'});
      expect(bodies.single['cash'], 1060.5);
    });

    test('GET بيقرا proposed وdetail وno_cost_items وposted', () async {
      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        tenantSlug: 'test-pharmacy',
        httpClient: MockClient((request) async => http.Response(
            jsonEncode(payload(posted: true)), 200,
            headers: {'content-type': 'application/json'})),
      );
      final data = await OpeningRepository(api: client).fetch(asOf: '2026-12-23');
      expect(data.proposed, hasLength(3));
      expect(data.proposed.first.code, '1010');
      expect(data.proposed.first.debit, 1060);
      expect(data.totalDebit, 1560);
      expect(data.totalCredit, 1560);
      expect(data.details.map((d) => d.key), containsAll(['inventory', 'cash', 'bank']));
      expect(data.noCostItems.single.name, 'صنف بلا تكلفة');
      expect(data.posted?.code, 'JE-13-XXXX-795');
      expect(data.hasPosted, isTrue);
    });
  });
}
