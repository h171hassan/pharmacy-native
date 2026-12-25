import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/marketing_repository.dart';
import 'package:pharmacy_native/features/marketing/offers_screen.dart';

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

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
  group('العروض والولاء — نفس مسارات الموقع', () {
    test('POST /api/offers بحقول الموقع', () async {
      late Map<String, dynamic> body;
      final repo = MarketingRepository(
        api: _client(MockClient((req) async {
          expect(req.method, 'POST');
          expect(req.url.path, '/api/offers');
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.createOffer(
        title: 'خصم الشتاء',
        description: 'على كل المضادات',
        discountPercent: 15,
        category: 'مضادات حيوية',
        endsAt: '2027-01-31',
      );
      expect(body['title'], 'خصم الشتاء');
      expect(body['description'], 'على كل المضادات');
      expect(body['discount_percent'], 15);
      expect(body['category'], 'مضادات حيوية');
      expect(body['ends_at'], '2027-01-31');
      expect(body['active'], 1);
    });

    test('POST /api/coupons بحقول الموقع', () async {
      late Map<String, dynamic> body;
      final repo = MarketingRepository(
        api: _client(MockClient((req) async {
          expect(req.url.path, '/api/coupons');
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.createCoupon(code: 'SAVE20', discountPercent: 20, minTotal: 100, maxUses: 50);
      expect(body['code'], 'SAVE20');
      expect(body['discount_percent'], 20);
      expect(body['min_total'], 100);
      expect(body['max_uses'], 50);
      expect(body.containsKey('discount_amount'), isFalse, reason: 'مش بنبعت صفر زيادة');
    });

    test('POST /api/loyalty/adjust بيبعت customer_id و points', () async {
      late Map<String, dynamic> body;
      final repo = MarketingRepository(
        api: _client(MockClient((req) async {
          expect(req.url.path, '/api/loyalty/adjust');
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.adjustLoyalty(customerId: 44, points: -30);
      expect(body['customer_id'], 44);
      expect(body['points'], -30);
    });
  });

  testWidgets('شاشة العروض بتعرض العروض والأكواد', (tester) async {
    tester.view.physicalSize = const Size(1000, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/offers') {
        return http.Response(
            jsonEncode({
              'rows': [
                {'title': 'خصم الشتاء', 'description': 'على كل المضادات', 'discount_percent': 15, 'category': ''}
              ]
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/coupons') {
        return http.Response(
            jsonEncode({
              'rows': [
                {'code': 'SAVE20', 'discount_percent': 20, 'used_count': 3, 'max_uses': 50}
              ]
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(MaterialApp(
      home: OffersScreen(repository: MarketingRepository(api: _client(mock))),
    ));
    await _settle(tester);

    expect(find.text('العروض والولاء'), findsOneWidget);
    expect(find.text('خصم الشتاء'), findsOneWidget);
    expect(find.text('كل الأصناف'), findsOneWidget);
    expect(find.text('SAVE20'), findsOneWidget);
    expect(find.text('استخدام 3 من 50'), findsOneWidget);
    expect(find.text('نقاط الولاء'), findsOneWidget);
  });
}
