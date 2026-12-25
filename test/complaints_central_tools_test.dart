import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/central_repository.dart';
import 'package:pharmacy_native/data/complaints_repository.dart';
import 'package:pharmacy_native/data/tools_repository.dart';
import 'package:pharmacy_native/features/central/central_branches_screen.dart';
import 'package:pharmacy_native/features/complaints/complaints_screen.dart';
import 'package:pharmacy_native/features/tools/tools_screen.dart';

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
  group('الشكاوى', () {
    test('POST /api/complaints بحقول الموقع', () async {
      late Map<String, dynamic> body;
      final repo = ComplaintsRepository(
        api: _client(MockClient((req) async {
          expect(req.url.path, '/api/complaints');
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.create(name: 'منى', phone: '01000000000', type: 'شكوى', message: 'استنيت كتير');
      expect(body, {'name': 'منى', 'phone': '01000000000', 'type': 'شكوى', 'message': 'استنيت كتير'});
    });

    test('PUT /api/complaints/:id بحالة resolved ورد', () async {
      late Map<String, dynamic> body;
      late String path;
      final repo = ComplaintsRepository(
        api: _client(MockClient((req) async {
          path = req.url.path;
          body = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.resolve(id: 9, reply: 'اعتذرنا واتعوض');
      expect(path, '/api/complaints/9');
      expect(body['status'], 'resolved');
      expect(body['reply'], 'اعتذرنا واتعوض');
    });

    testWidgets('الشاشة بتعرض الشكوى وحالتها والرد', (tester) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final mock = MockClient((req) async => http.Response(
          jsonEncode({
            'rows': [
              {
                'id': 9,
                'code': 'CMP-0009',
                'name': 'منى',
                'phone': '01000000000',
                'type': 'شكوى',
                'message': 'استنيت كتير',
                'status': 'resolved',
                'reply': 'اعتذرنا',
              }
            ]
          }),
          200,
          headers: {'content-type': 'application/json'}));
      await tester.pumpWidget(MaterialApp(
        home: ComplaintsScreen(repository: ComplaintsRepository(api: _client(mock))),
      ));
      await _settle(tester);
      expect(find.text('CMP-0009'), findsOneWidget);
      expect(find.text('منى'), findsOneWidget);
      expect(find.text('تم الحل'), findsOneWidget);
      expect(find.text('الرد: اعتذرنا'), findsOneWidget);
    });
  });

  group('الفروع المركزية', () {
    test('GET /api/branches/central?days=N', () async {
      late String url;
      final repo = CentralRepository(
        api: _client(MockClient((req) async {
          url = req.url.toString();
          return http.Response(jsonEncode({'rows': []}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      await repo.fetch(days: 7);
      expect(url, contains('/api/branches/central'));
      expect(url, contains('days=7'));
    });

    testWidgets('الشاشة بتعرض أرقام الفروع', (tester) async {
      tester.view.physicalSize = const Size(1000, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final mock = MockClient((req) async => http.Response(
          jsonEncode({
            'rows': [
              {
                'name': 'الفرع الرئيسي',
                'active': 1,
                'manager_name': 'هدى',
                'staff': 4,
                'sales_today': 1200.5,
                'sales_period': 31000,
                'invoices_period': 210,
                'expenses_period': 4500,
                'stock_value': 88000,
                'stock_qty': 12000,
                'expiry_alerts': 3,
                'open_shifts': 1,
                'open_orders': 2,
              }
            ]
          }),
          200,
          headers: {'content-type': 'application/json'}));
      await tester.pumpWidget(MaterialApp(
        home: CentralBranchesScreen(repository: CentralRepository(api: _client(mock))),
      ));
      await _settle(tester);
      expect(find.text('الفرع الرئيسي'), findsOneWidget);
      expect(find.text('1200.50'), findsOneWidget);
      expect(find.text('31000.00'), findsOneWidget);
      expect(find.textContaining('هدى'), findsWidgets);
    });
  });

  group('الأدوات', () {
    test('GET /api/search?q= بيبعت الاستعلام', () async {
      late String url;
      final repo = ToolsRepository(
        api: _client(MockClient((req) async {
          url = req.url.toString();
          return http.Response(jsonEncode({'products': [], 'customers': []}), 200,
              headers: {'content-type': 'application/json'});
        })),
      );
      await repo.search('بانادول');
      expect(url, contains('/api/search'));
      expect(Uri.decodeFull(url), contains('q=بانادول'));
    });

    test('POST /api/backups وبعدها restore بـconfirm=RESTORE', () async {
      final calls = <String>[];
      final repo = ToolsRepository(
        api: _client(MockClient((req) async {
          calls.add('${req.method} ${req.url.path}');
          if (req.method == 'POST' && req.url.path == '/api/backups') {
            return http.Response(jsonEncode({'id': 5}), 200, headers: {'content-type': 'application/json'});
          }
          if (req.url.path == '/api/backups/5/restore') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['confirm'], 'RESTORE');
            return http.Response(jsonEncode({'restored': 120}), 200,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      expect(await repo.createBackup(), 5);
      final res = await repo.restore(5);
      expect(res['restored'], 120);
      expect(calls, ['POST /api/backups', 'POST /api/backups/5/restore']);
    });

    test('POST /api/barcodes/generate و POST /api/warehouses', () async {
      final bodies = <String, Map<String, dynamic>>{};
      final repo = ToolsRepository(
        api: _client(MockClient((req) async {
          bodies[req.url.path] = jsonDecode(req.body) as Map<String, dynamic>;
          if (req.url.path == '/api/barcodes/generate') {
            return http.Response(jsonEncode({'generated': 12}), 200,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
        })),
      );
      expect(await repo.generateBarcodes(), 12);
      await repo.addWarehouse(name: 'مخزن ٢', branchId: 3);
      expect(bodies['/api/warehouses'], {'name': 'مخزن ٢', 'branch_id': 3});
    });

    testWidgets('شاشة الأدوات: بحث شامل بيعرض النتايج، والنسخ للمالك بس', (tester) async {
      tester.view.physicalSize = const Size(1000, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final mock = MockClient((req) async {
        if (req.url.path == '/api/search') {
          return http.Response(
              jsonEncode({
                'products': [
                  {'name': 'بانادول', 'price_strip': 12.5}
                ],
                'customers': [
                  {'name': 'منى', 'phone': '01000000000'}
                ],
                'sales': [],
                'orders': [],
                'suppliers': [],
              }),
              200,
              headers: {'content-type': 'application/json'});
        }
        if (req.url.path == '/api/backups') {
          return http.Response(
              jsonEncode({
                'rows': [
                  {'id': 5, 'label': 'backup-25-12', 'kind': 'daily', 'size': 204800, 'created_at': '2026-12-25'}
                ]
              }),
              200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
      });
      await tester.pumpWidget(MaterialApp(
        home: ToolsScreen(
          repository: ToolsRepository(api: _client(mock)),
          api: _client(mock),
          role: 'owner',
          branches: const [(id: 1, name: 'الفرع الرئيسي')],
        ),
      ));
      await _settle(tester);

      expect(find.text('الأدوات والمساعدة'), findsOneWidget);
      expect(find.text('نسخ احتياطي'), findsOneWidget);
      expect(find.text('backup-25-12'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'بانادول');
      await _settle(tester);
      expect(find.textContaining('بانادول'), findsWidgets);
      expect(find.textContaining('منى'), findsWidgets);
    });
  });
}
