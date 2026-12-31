import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

import 'package:pharmacy_native/app/force_update_screen.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/config_cache.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/update_service.dart';

/// v1.21.47 — آخر وضع إجباري + مسح الإعدادات/الكاش القديم.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  ApiClient client(Future<http.Response> Function(http.Request) handler) => ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev-1',
        tenantSlug: 'tt03',
        httpClient: MockClient(handler),
      );

  http.Response version(int code, {String version = '1.21.47'}) => http.Response(
        jsonEncode({
          'ok': true,
          'android': {
            'platform': 'android',
            'version': '$version+$code',
            'version_code': code,
            'url': 'https://example.test/download/android',
            'configured': true,
          },
          'windows': {
            'platform': 'windows',
            'version': '$version+$code',
            'version_code': code,
            'url': 'https://example.test/download/windows',
            'configured': true,
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  group('التحديث الإجباري', () {
    test('السيرفر أحدث → إجباري بلينك التنزيل', () async {
      UpdateService.currentCode = 4105;
      final info = await UpdateService(
        api: client((req) async => version(4106)),
        platform: 'android',
      ).required();
      expect(info, isNotNull);
      expect(info!.mandatory, isTrue);
      expect(info.build, 4106);
      expect(info.url, 'https://example.test/download/android');
    });

    test('نفس النسخة → مفيش إجباري', () async {
      UpdateService.currentCode = 4106;
      final info = await UpdateService(
        api: client((req) async => version(4106)),
        platform: 'android',
      ).required();
      expect(info, isNull);
    });

    test('مفيش نت → ما يقفلش التطبيق', () async {
      UpdateService.currentCode = 4105;
      final info = await UpdateService(
        api: client((req) async => http.Response('boom', 500)),
        platform: 'android',
      ).required();
      expect(info, isNull, reason: 'صيدلية من غير نت لازم تشتغل');
    });
  });

  group('مسح الكاش والإعدادات القديمة', () {
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    Future<void> seed() async {
      for (final key in [
        'settings_cache',
        'users_cache',
        'branch_stock_cache_v2',
        'sync_since_products@tt03',
        'sync_supported_products@tt03',
      ]) {
        await db.insert('app_meta', {'key': key, 'value': 'x', 'updated_at': 'now'});
      }
      // بيانات مستخدم حقيقية — ممنوع تتلمس.
      await db.insert('products', {'name': 'صنف', 'price_strip': 10, 'is_active': 1});
      await db.insert('sales', {'invoice_no': 'INV-1', 'status': 'completed', 'total': 10});
    }

    test('إصدار سيرفر أعلى → الكاش يتمسح والبيانات والجلسة تفضل', () async {
      await seed();
      final reset = await ConfigCache.resetIfNewVersion(4106, db: db);
      expect(reset, isTrue);
      final keys = (await db.query('app_meta')).map((r) => r['key']).toList();
      expect(keys, isNot(contains('settings_cache')));
      expect(keys, isNot(contains('users_cache')));
      expect(keys, isNot(contains('branch_stock_cache_v2')));
      expect(keys, contains('sync_since_products@tt03'), reason: 'مؤشر المزامنة ما يتمسحش');
      expect(keys, contains(ConfigCache.versionKey));
      expect((await db.query('products')).length, 1);
      expect((await db.query('sales')).length, 1);
    });

    test('نفس الإصدار → مفيش مسح تاني', () async {
      await seed();
      await ConfigCache.resetIfNewVersion(4106, db: db);
      await db.insert('app_meta', {'key': 'settings_cache', 'value': 'fresh', 'updated_at': 'now'});
      final again = await ConfigCache.resetIfNewVersion(4106, db: db);
      expect(again, isFalse);
      final rows = await db.query('app_meta', where: 'key = ?', whereArgs: ['settings_cache']);
      expect(rows.single['value'], 'fresh');
    });
  });

  testWidgets('شاشة التحديث الإجباري بتقفل التطبيق', (tester) async {
    var retried = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildPharmacyTheme(),
      home: ForceUpdateScreen(
        info: const UpdateInfo(version: '1.21.47', build: 4106, mandatory: true, url: 'https://x/y'),
        currentLabel: '1.21.44 (4103)',
        onRetry: () async => retried++,
        downloader: (_) async => 'اتفتح لينك التنزيل',
      ),
    ));
    expect(find.text('لازم تحديث التطبيق'), findsOneWidget);
    expect(find.textContaining('1.21.47'), findsWidgets);
    expect(find.text('نزّل التحديث'), findsOneWidget);

    await tester.tap(find.text('ثبّت التحديث وجرّب تاني'));
    await tester.pumpAndSettle();
    expect(retried, 1);

    await tester.tap(find.text('نزّل التحديث'));
    await tester.pumpAndSettle();
    expect(find.text('اتفتح لينك التنزيل'), findsOneWidget);
  });
}
