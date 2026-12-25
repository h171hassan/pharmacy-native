import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/delivery_repository.dart';
import 'package:pharmacy_native/features/delivery/online_orders_screen.dart';
import 'package:pharmacy_native/screens/home_screen.dart';

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

const _ordersJson = {
  'ok': true,
  'rows': [
    {
      'id': 7,
      'code': 'DLV-0007',
      'customer_name': 'منى',
      'phone': '01000000000',
      'address': 'شارع ١',
      'branch_name': 'الفرع الرئيسي',
      'total': 143.5,
      'status': 'new',
      'agent_id': 3,
      'agent_name': 'محمد',
      'source': 'rx',
    },
    {
      'id': 8,
      'code': 'DLV-0008',
      'customer_name': 'أحمد',
      'phone': '01111111111',
      'address': '',
      'branch_name': 'فرع ٢',
      'total': 60,
      'status': 'delivered',
      'agent_id': null,
      'agent_name': '',
      'source': 'internal',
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
  group('مستودع الطلبات — نفس مسارات الموقع', () {
    test('GET /api/online-orders بيرجع الطلبات بحقولها', () async {
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          expect(req.url.path, '/api/online-orders');
          expect(req.method, 'GET');
          return http.Response(jsonEncode(_ordersJson), 200, headers: {'content-type': 'application/json'});
        })),
      );
      final rows = await repo.orders();
      expect(rows.length, 2);
      expect(rows.first.code, 'DLV-0007');
      expect(rows.first.customerName, 'منى');
      expect(rows.first.total, 143.5);
      expect(rows.first.statusLabel, 'جديد');
      expect(rows.first.agentName, 'محمد');
      expect(rows.first.source, 'rx');
      expect(rows.last.agentId, isNull);
      expect(rows.last.statusLabel, 'تم التسليم');
    });

    test('POST /api/online-orders بيبعت نفس حقول الموقع (بنود product_id/qty_strips)', () async {
      late Map<String, dynamic> body;
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, '/api/online-orders');
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true, 'code': 'DLV-0009', 'total': 96.25}), 200,
              headers: {'content-type': 'application/json'});
        })),
      );
      final created = await repo.createOrder(
        customerName: 'هدى',
        phone: '01234567890',
        address: 'الجيزة',
        branchId: 2,
        deliveryFee: 30,
        agentId: 4,
        couponCode: 'SAVE10',
        note: 'اتصل قبل التسليم',
        items: [(productId: 11, qtyStrips: 2), (productId: 12, qtyStrips: 1)],
      );
      expect(created.code, 'DLV-0009');
      expect(created.total, 96.25);
      expect(body['customer_name'], 'هدى');
      expect(body['phone'], '01234567890');
      expect(body['address'], 'الجيزة');
      expect(body['branch_id'], 2);
      expect(body['delivery_fee'], 30);
      expect(body['agent_id'], 4);
      expect(body['coupon_code'], 'SAVE10');
      expect(body['note'], 'اتصل قبل التسليم');
      expect(body['items'], [
        {'product_id': 11, 'qty_strips': 2},
        {'product_id': 12, 'qty_strips': 1},
      ]);
    });

    test('PUT /api/online-orders/:id بيبعت status و agent_id', () async {
      late Map<String, dynamic> body;
      late String path;
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          path = req.url.path;
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.setOrderStatus(id: 7, status: 'out_for_delivery', agentId: 3);
      expect(path, '/api/online-orders/7');
      expect(body['status'], 'out_for_delivery');
      expect(body['agent_id'], 3);
    });

    test('GET /api/delivery_agents بيرجع المناديب', () async {
      final repo = DeliveryRepository(
        api: _client(MockClient((req) async {
          expect(req.url.path, '/api/delivery_agents');
          return http.Response(
              jsonEncode({
                'rows': [
                  {'id': 3, 'name': 'محمد'},
                  {'id': 4, 'name': 'سيد'},
                ]
              }),
              200,
              headers: {'content-type': 'application/json'});
        })),
      );
      final agents = await repo.agents();
      expect(agents.map((a) => a.name), ['محمد', 'سيد']);
    });
  });

  testWidgets('شاشة الطلبات بتعرض الطلبات والحالة والمندوب', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/delivery_agents') {
        return http.Response(jsonEncode({'rows': [{'id': 3, 'name': 'محمد'}]}), 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_ordersJson), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: OnlineOrdersScreen(repository: DeliveryRepository(api: _client(mock))),
    ));
    await _settle(tester);

    expect(find.text('طلبات أونلاين والتوصيل'), findsOneWidget);
    expect(find.text('DLV-0007'), findsOneWidget);
    expect(find.text('منى'), findsOneWidget);
    expect(find.text('جديد'), findsWidgets);
    expect(find.text('روشتة'), findsOneWidget, reason: 'الطلب الجاي من روشتة بيتعلّم');
    expect(find.text('143.50 ج.م'), findsOneWidget);
    expect(find.text('طلب توصيل جديد'), findsOneWidget);
  });

  testWidgets('تغيير الحالة من الكارت بيبعت PUT بالحالة الجديدة', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final puts = <Map<String, dynamic>>[];
    final mock = MockClient((req) async {
      if (req.method == 'PUT') {
        puts.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/delivery_agents') {
        return http.Response(jsonEncode({'rows': []}), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode(_ordersJson), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: OnlineOrdersScreen(repository: DeliveryRepository(api: _client(mock))),
    ));
    await _settle(tester);

    // الزرار بيعرض الحالة الحالية «جديد» ويفتح قايمة الحالات.
    await tester.tap(find.text('جديد').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('خرج للتوصيل').last);
    await _settle(tester);

    expect(puts, isNotEmpty);
    expect(puts.first['status'], 'out_for_delivery');
  });

  test('صلاحيات الأقسام زي الموقع: الروشتات لصيدلي وطالع، أونلاين للكل', () {
    final cashier = HomeScreen.moduleTitlesFor('cashier');
    expect(cashier, contains('طلبات أونلاين والتوصيل'));
    expect(cashier, isNot(contains('الروشتات')), reason: 'TABMIN.rx = 2 في الموقع');

    for (final role in ['pharmacist', 'manager', 'owner']) {
      final titles = HomeScreen.moduleTitlesFor(role);
      expect(titles, contains('الروشتات'), reason: '$role لازم يشوف الروشتات');
      expect(titles, contains('طلبات أونلاين والتوصيل'));
    }
  });
}
