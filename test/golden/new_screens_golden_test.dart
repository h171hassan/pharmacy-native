// لقطات الشاشات الجديدة (روشتات/أونلاين/عروض/شكاوى/فروع مركزية/أدوات) على 360.
//
// التشغيل: flutter test test/golden/new_screens_golden_test.dart --update-goldens
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/central_repository.dart';
import 'package:pharmacy_native/data/complaints_repository.dart';
import 'package:pharmacy_native/data/delivery_repository.dart';
import 'package:pharmacy_native/data/marketing_repository.dart';
import 'package:pharmacy_native/data/tools_repository.dart';
import 'package:pharmacy_native/features/central/central_branches_screen.dart';
import 'package:pharmacy_native/features/complaints/complaints_screen.dart';
import 'package:pharmacy_native/features/delivery/online_orders_screen.dart';
import 'package:pharmacy_native/features/delivery/rx_requests_screen.dart';
import 'package:pharmacy_native/features/marketing/offers_screen.dart';
import 'package:pharmacy_native/features/tools/tools_screen.dart';

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  final icons = '$home/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  for (final entry in {
    'Tajawal': ['assets/fonts/Tajawal-Regular.ttf', 'assets/fonts/Tajawal-Bold.ttf'],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }
}

Widget _wrap(Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(palette: PharmPalette.all.first, brightness: Brightness.light),
      builder: (context, widget) => Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(360, 900)),
          child: widget ?? const SizedBox.shrink(),
        ),
      ),
      home: child,
    );

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'golden',
      tenantSlug: 'golden',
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  setUp(() {
    // شاشة 360 زي الموبايلات الصغيرة.
  });

  testWidgets('طلبات أونلاين — 360', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/delivery_agents') {
        return http.Response(jsonEncode({'rows': [{'id': 3, 'name': 'محمد'}]}), 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(
          jsonEncode({
            'rows': [
              {
                'id': 7,
                'code': 'DLV-0007',
                'customer_name': 'منى عبد الله',
                'phone': '01000000000',
                'address': 'شارع ٩، المعادي',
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
                'customer_name': 'أحمد سيد',
                'phone': '01111111111',
                'address': '',
                'branch_name': 'فرع ٢',
                'total': 60,
                'status': 'out_for_delivery',
                'agent_id': null,
                'agent_name': '',
                'source': 'internal',
              },
            ]
          }),
          200,
          headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(_wrap(OnlineOrdersScreen(repository: DeliveryRepository(api: _client(mock)))));
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/online_orders_360.png'));
  });

  testWidgets('الروشتات — 360', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'rows': [
            {
              'id': 21,
              'code': 'RX-0021',
              'customer_name': 'سلمى حسن',
              'phone': '01000000001',
              'insurance_name': 'مصر للتأمين',
              'insurance_card': 'C-991',
              'status': 'pending',
              'created_at': '2026-12-25 21:10',
            },
            {
              'id': 22,
              'code': 'RX-0022',
              'customer_name': 'كريم فؤاد',
              'phone': '01222222222',
              'insurance_name': '',
              'insurance_card': '',
              'status': 'converted',
              'created_at': '2026-12-24 18:02',
            },
          ]
        }),
        200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(_wrap(RxRequestsScreen(repository: DeliveryRepository(api: _client(mock)))));
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/rx_requests_360.png'));
  });

  testWidgets('العروض والولاء — 360', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/offers') {
        return http.Response(
            jsonEncode({
              'rows': [
                {'title': 'خصم الشتاء', 'description': 'على كل المضادات الحيوية', 'discount_percent': 15, 'category': ''},
                {'title': 'عرض الفيتامينات', 'description': '', 'discount_percent': 10, 'category': 'فيتامينات'},
              ]
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/coupons') {
        return http.Response(
            jsonEncode({
              'rows': [
                {'code': 'SAVE20', 'discount_percent': 20, 'used_count': 3, 'max_uses': 50},
                {'code': 'WELCOME', 'discount_percent': 0, 'discount_amount': 25, 'used_count': 1, 'max_uses': null},
              ]
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(_wrap(OffersScreen(repository: MarketingRepository(api: _client(mock)))));
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/offers_360.png'));
  });

  testWidgets('الشكاوى — 360', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'rows': [
            {
              'id': 9,
              'code': 'CMP-0009',
              'name': 'منى عبد الله',
              'phone': '01000000000',
              'type': 'شكوى',
              'message': 'استنيت كتير على الطلب',
              'status': 'new',
              'reply': '',
            },
            {
              'id': 10,
              'code': 'CMP-0010',
              'name': 'أحمد سيد',
              'phone': '01111111111',
              'type': 'اقتراح',
              'message': 'لو ينفع توصيل أسرع',
              'status': 'resolved',
              'reply': 'شكرًا، هنحسّن الخدمة',
            },
          ]
        }),
        200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(_wrap(ComplaintsScreen(repository: ComplaintsRepository(api: _client(mock)))));
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/complaints_360.png'));
  });

  testWidgets('الفروع المركزية — 360', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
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
            },
            {
              'name': 'فرع المعادي',
              'active': 0,
              'manager_name': '',
              'staff': 2,
              'sales_today': 0,
              'sales_period': 5400,
              'invoices_period': 38,
              'expenses_period': 900,
              'stock_value': 21000,
              'stock_qty': 3000,
              'expiry_alerts': 0,
              'open_shifts': 0,
              'open_orders': 0,
            },
          ]
        }),
        200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(_wrap(CentralBranchesScreen(repository: CentralRepository(api: _client(mock)))));
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/central_360.png'));
  });

  testWidgets('الأدوات — 360', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/backups') {
        return http.Response(
            jsonEncode({
              'rows': [
                {'id': 5, 'label': 'backup-25-12', 'kind': 'daily', 'size': 204800, 'created_at': '2026-12-25 03:00'}
              ]
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    await tester.pumpWidget(_wrap(ToolsScreen(
      repository: ToolsRepository(api: _client(mock)),
      api: _client(mock),
      role: 'owner',
      branches: const [(id: 1, name: 'الفرع الرئيسي')],
    )));
    await _settle(tester);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/tools_360.png'));
  });
}
