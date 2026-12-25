import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/delivery_repository.dart';
import 'package:pharmacy_native/features/delivery/rx_requests_screen.dart';

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

const _rxList = {
  'ok': true,
  'rows': [
    {
      'id': 21,
      'code': 'RX-0021',
      'customer_name': 'سلمى',
      'phone': '01000000001',
      'insurance_name': 'مصر للتأمين',
      'insurance_card': 'C-991',
      'status': 'pending',
      'created_at': '2026-12-25 21:10',
    },
  ],
};

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  group('مستودع الروشتات — نفس مسارات الموقع', () {
    test('GET /api/rx-requests بيرجع الروشتات بحقولها', () async {
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          expect(req.url.path, '/api/rx-requests');
          return http.Response(jsonEncode(_rxList), 200, headers: {'content-type': 'application/json'});
        })),
      );
      final rows = await repo.rxRequests();
      expect(rows.single.code, 'RX-0021');
      expect(rows.single.customerName, 'سلمى');
      expect(rows.single.insuranceName, 'مصر للتأمين');
      expect(rows.single.statusLabel, 'بانتظار المراجعة');
    });

    test('POST /api/rx-requests بيبعت نفس حقول الموقع', () async {
      late Map<String, dynamic> body;
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          expect(req.method, 'POST');
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true, 'code': 'RX-0022'}), 200,
              headers: {'content-type': 'application/json'});
        })),
      );
      final code = await repo.createRx(
        customerName: 'سلمى',
        phone: '01000000001',
        address: 'المعادي',
        branchId: 1,
        insuranceCard: 'C-991',
        note: 'واتساب',
      );
      expect(code, 'RX-0022');
      expect(body['customer_name'], 'سلمى');
      expect(body['phone'], '01000000001');
      expect(body['address'], 'المعادي');
      expect(body['branch_id'], 1);
      expect(body['insurance_card'], 'C-991');
      expect(body['note'], 'واتساب');
      // الصورة مش بتبعت لو فاضية
      expect(body.containsKey('image_data'), isFalse);
    });

    test('PUT تحويل الروشتة: action=convert بالبنود وملاحظة الصيدلي', () async {
      late Map<String, dynamic> body;
      late String path;
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          expect(req.method, 'PUT');
          path = req.url.path;
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true, 'order': {'code': 'DLV-0031'}}), 200,
              headers: {'content-type': 'application/json'});
        })),
      );
      final code = await repo.convertRx(
        id: 21,
        items: [(productId: 5, qtyStrips: 2), (productId: 6, qtyStrips: 1)],
        pharmacistNote: 'بديل متاح',
      );
      expect(path, '/api/rx-requests/21');
      expect(code, 'DLV-0031');
      expect(body['action'], 'convert');
      expect(body['pharmacist_note'], 'بديل متاح');
      expect(body['items'], [
        {'product_id': 5, 'qty_strips': 2},
        {'product_id': 6, 'qty_strips': 1},
      ]);
    });

    test('PUT رفض الروشتة: status=rejected مع الملاحظة', () async {
      late Map<String, dynamic> body;
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.rejectRx(id: 21, pharmacistNote: 'الصنف مش متاح');
      expect(body['status'], 'rejected');
      expect(body['pharmacist_note'], 'الصنف مش متاح');
    });

    test('رد السيرفر بالرفض بيوصل بنصه زي ما هو', () async {
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async => http.Response(
            jsonEncode({'ok': false, 'error': 'مش مسموح بالتحويل'}), 403,
            headers: {'content-type': 'application/json'}))),
      );
      await expectLater(
        repo.convertRx(id: 21, items: [(productId: 5, qtyStrips: 1)]),
        throwsA(predicate((e) => e.toString().contains('مش مسموح بالتحويل'))),
      );
    });
  });

  testWidgets('شاشة الروشتات بتعرض الكود والحالة والتأمين', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async =>
        http.Response(jsonEncode(_rxList), 200, headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(
      home: RxRequestsScreen(repository: DeliveryRepository(api: _client(mock))),
    ));
    await _settle(tester);

    expect(find.text('الروشتات'), findsOneWidget);
    expect(find.text('RX-0021'), findsOneWidget);
    expect(find.text('سلمى'), findsOneWidget);
    expect(find.text('بانتظار المراجعة'), findsOneWidget);
    expect(find.textContaining('مصر للتأمين'), findsOneWidget);
    expect(find.text('استلام روشتة جديدة'), findsOneWidget);
    expect(find.text('مراجعة الصيدلي'), findsOneWidget);
  });

  testWidgets('التحويل من غير بنود بيوقف برسالة ومابيبعتش للسيرفر', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var puts = 0;
    final mock = MockClient((req) async {
      if (req.method == 'PUT') puts++;
      if (req.url.path == '/api/rx-requests/21') {
        return http.Response(
            jsonEncode({
              'ok': true,
              'rx': {'code': 'RX-0021', 'customer_name': 'سلمى', 'phone': '01000000001', 'image_data': ''}
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_rxList), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: RxRequestsScreen(repository: DeliveryRepository(api: _client(mock))),
    ));
    await _settle(tester);

    await tester.tap(find.text('مراجعة الصيدلي'));
    await _settle(tester);
    expect(find.text('تحويل لطلب توصيل'), findsOneWidget);

    await tester.tap(find.text('اعتماد وتحويل لطلب'));
    await _settle(tester);
    expect(find.text('أضف صنف واحد على الأقل بكمية أكبر من صفر.'), findsOneWidget);
    expect(puts, 0, reason: 'مفيش طلب اتبعت من غير بنود');
  });
}
