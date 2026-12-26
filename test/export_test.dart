import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/export_service.dart';
import 'package:pharmacy_native/data/tools_repository.dart';
import 'package:pharmacy_native/features/tools/tools_screen.dart';

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'session-abc';

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (var i = 0; i < 15; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('تنزيل الملفات من السيرفر بجلسة التطبيق', () {
    test('getFile بيبعت كوكي الجلسة ويرجّع البايتس واسم الملف', () async {
      final mock = MockClient((req) async {
        expect(req.url.path, '/api/export/products.csv');
        expect(req.headers['cookie'], 'pharm_session=session-abc',
            reason: 'رابط المتصفح مش معاه الجلسة — التنزيل لازم يبعت الكوكي');
        expect(req.headers['x-device-id'], 'test-desk-1');
        return http.Response.bytes(
          utf8.encode('name,barcode\nبانادول,123\n'),
          200,
          headers: {
            'content-type': 'text/csv; charset=utf-8',
            'content-disposition': 'attachment; filename="products.csv"',
          },
        );
      });
      final file = await _client(mock).getFile('/api/export/products.csv');
      expect(utf8.decode(file.bytes), contains('بانادول'));
      expect(file.filename, 'products.csv');
      expect(file.contentType, startsWith('text/csv'));
    });

    test('اسم الملف من الرابط لو مفيش content-disposition', () async {
      final mock = MockClient((req) async => http.Response.bytes([1, 2, 3], 200,
          headers: {'content-type': 'application/json'}));
      final file = await _client(mock).getFile('/api/export/backup.json');
      expect(file.filename, 'backup.json');
      expect(file.bytes.length, 3);
    });

    test('رفض السيرفر بيرجع بنصه (401 من غير جلسة)', () async {
      final mock = MockClient((req) async => http.Response(
          jsonEncode({'ok': false, 'error': 'login_required'}), 401,
          headers: {'content-type': 'application/json'}));
      await expectLater(
        _client(mock).getFile('/api/export/products.csv'),
        throwsA(predicate((e) => e is ApiException && e.message == 'login_required' && e.status == 401)),
      );
    });
  });

  group('ExportService بيحفظ الملف على الجهاز', () {
    test('بينزل ويكتب الملف فعلاً ويرجّع مساره وحجمه', () async {
      final mock = MockClient((req) async => http.Response.bytes(
            utf8.encode('a,b\n1,2\n'),
            200,
            headers: {'content-type': 'text/csv', 'content-disposition': 'attachment; filename="items.csv"'},
          ));
      final dir = await Directory.systemTemp.createTemp('export_test');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final service = ExportService(api: _client(mock), directory: () async => dir);
      final saved = await service.download('/api/export/products.csv');
      expect(saved.name, 'items.csv');
      expect(saved.bytes, utf8.encode('a,b\n1,2\n').length);
      final file = File(saved.path);
      expect(file.existsSync(), isTrue, reason: 'الملف لازم يكون مكتوب على الجهاز');
      expect(file.readAsStringSync(), contains('1,2'));
      expect(p.basename(saved.path), 'items.csv');
      await file.delete();
    });

    test('اسم ملف فيه مسار أو حروف غريبة بيتظبط', () async {
      final mock = MockClient((req) async => http.Response.bytes([9], 200, headers: {
            'content-disposition': 'attachment; filename="../../etc/pass wd.csv"',
          }));
      final dir = await Directory.systemTemp.createTemp('export_test2');
      addTearDown(() async {
        if (dir.existsSync()) await dir.delete(recursive: true);
      });
      final service = ExportService(api: _client(mock), directory: () async => dir);
      final saved = await service.download('/api/export/products.csv');
      expect(saved.name, isNot(contains('/')));
      expect(saved.name, isNot(contains(' ')));
      expect(saved.name, endsWith('.csv'));
      await File(saved.path).delete();
    });
  });

  testWidgets('زرار التصدير بينزّل الملف ويقول «تم حفظ الملف»', (tester) async {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/backups') {
        return http.Response(jsonEncode({'rows': []}), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final api = _client(mock);
    String? requested;
    // مفيش IO حقيقي جوه testWidgets (بيعلق في الزمن الوهمي) — المسار وهمي
    // والتنزيل الفعلي متغطي في اختبارات ExportService فوق.
    await tester.pumpWidget(MaterialApp(
      home: ToolsScreen(
        repository: ToolsRepository(api: api),
        api: api,
        role: 'owner',
        // التنزيل نفسه متغطي في اختبارات ExportService (IO حقيقي) — هنا
        // بنتحقق من الشاشة: إنها طلبت الملف الصح وعرضت «تم حفظ الملف».
        exportFile: (endpoint) async {
          requested = endpoint;
          return (path: '/fake/downloads/items.csv', name: 'items.csv', bytes: 8);
        },
      ),
    ));
    await _settle(tester);

    expect(find.text('تصدير'), findsOneWidget);
    await tester.tap(find.text('تصدير الأصناف CSV'));
    await _settle(tester);

    expect(requested, '/api/export/products.csv', reason: 'الشاشة طلبت مسار التصدير الصح');
    expect(find.textContaining('تم حفظ الملف'), findsOneWidget);
    expect(find.textContaining('items.csv'), findsWidgets);
    expect(find.textContaining('/fake/downloads/items.csv'), findsOneWidget,
        reason: 'المسار بيتعرض للمستخدم');
    expect(find.text('مشاركة'), findsOneWidget, reason: 'زرار مشاركة ظاهر بعد الحفظ');
  });

  testWidgets('زرار نسخة JSON للمالك بس', (tester) async {
    tester.view.physicalSize = const Size(1000, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/backups') {
        return http.Response(jsonEncode({'rows': []}), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final api = _client(mock);
    await tester.pumpWidget(MaterialApp(
      home: ToolsScreen(repository: ToolsRepository(api: api), api: api, role: 'owner'),
    ));
    await _settle(tester);
    expect(find.text('نسخة احتياطية كاملة JSON'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: ToolsScreen(repository: ToolsRepository(api: api), api: api, role: 'cashier'),
    ));
    await _settle(tester);
    expect(find.text('نسخة احتياطية كاملة JSON'), findsNothing,
        reason: 'نسخة JSON للمالك بس زي الموقع');
    expect(find.text('تصدير الأصناف CSV'), findsOneWidget, reason: 'CSV لكل الأدوار زي الموقع');
  });
}
