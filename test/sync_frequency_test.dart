import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/auto_sync.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'tt03',
      httpClient: mock,
    )..sessionCookie = 'x';

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  test('السحب الدوري بقى ١٠ دقايق بدل ٣٠ ثانية', () {
    expect(AutoSync.periodicEvery, const Duration(minutes: 10));
    expect(AutoSync.quickPullGap, const Duration(seconds: 20),
        reason: 'حد أدنى بين السحبين الفوريين عشان فتح الشاشات مايبقاش طلبات');
  });

  test('١٠ سحبات ورا بعض: الأول كامل والباقي صفر صف', () async {
    var catalogRows = 120;
    var delivered = 0;
    var sinceSeen = 0;
    var fullSeen = 0;
    var time = DateTime.utc(2026, 12, 26, 8);
    final mock = MockClient((req) async {
      if (req.url.path == '/api/bootstrap') {
        return http.Response(jsonEncode({'ok': true, 'tenant': {'slug': 'tt03'}}), 200,
            headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/products') {
        final since = req.url.queryParameters['since'];
        if (since == null) {
          fullSeen++;
          delivered += catalogRows;
          return http.Response(
              jsonEncode({
                'ok': true,
                'rows': [
                  for (var i = 1; i <= catalogRows; i++)
                    {'id': i, 'name': 'صنف $i', 'price_strip': 10.0, 'stock_strips': 5},
                ],
                'server_time': time.toIso8601String(),
              }),
              200,
              headers: {'content-type': 'application/json'});
        }
        sinceSeen++;
        return http.Response(
            jsonEncode({'ok': true, 'rows': <dynamic>[], 'deleted_ids': <int>[], 'server_time': time.toIso8601String()}),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true, 'rows': <dynamic>[], 'server_time': time.toIso8601String()}),
          200,
          headers: {'content-type': 'application/json'});
    });
    final sync = CatalogSync(api: _client(mock), db: db);

    for (var i = 0; i < 10; i++) {
      time = time.add(const Duration(seconds: 30));
      final report = await sync.pullAll();
      expect(report.error, isNull, reason: 'السحب التفاضلي الفاضي مش خطأ');
    }

    expect(fullSeen, 1, reason: 'سحب كامل واحد بس (أول واحد)');
    expect(sinceSeen, 9, reason: 'الباقي تفاضلي');
    expect(delivered, catalogRows,
        reason: 'إجمالي الصفوف المنزلة = 120 مرة واحدة، مش 120×10 = 1200');
  });
}
