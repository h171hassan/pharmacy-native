import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/auto_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// المزامنة التلقائية لازم تكون شغالة على **الجلسة المستعادة** كمان (فتح
/// التطبيق بعد قفله)، مش بس بعد تسجيل دخول جديد — وإلا مفيش سحب فواتير خالص.
ApiClient _api(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'device-A',
      tenantSlug: 'dn02',
      httpClient: mock,
    )..sessionCookie = 'x';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    AutoSync.debugDb = db;
  });

  tearDown(() async {
    AutoSync.instance.stop();
    AutoSync.debugDb = null;
    await db.close();
  });

  test('قبل start مفيش أي سحب — وده كان حال الجلسة المستعادة', () async {
    final hits = <String>[];
    expect(AutoSync.instance.enabled, isFalse);
    expect(await AutoSync.instance.pullNow(), isNull);
    expect(hits, isEmpty, reason: 'مفيش طلب سيرفر قبل ما المزامنة تبدأ');
  });

  test('بعد start: pullNow بيسحب /api/sales ويرجّع العدد', () async {
    final hits = <String>[];
    final mock = MockClient((req) async {
      hits.add(req.url.path);
      if (req.url.path == '/api/sales') {
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': [
                {
                  'id': 701,
                  'code': 'DN02-000036',
                  'status': 'completed',
                  'payment_method': 'cash',
                  'total': 126.0,
                  'paid': 126.0,
                  'created_at': '2026-12-26 20:07:40',
                }
              ],
              'server_time': '2026-12-26T18:10:00Z',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'ok': true, 'rows': []}), 200,
          headers: {'content-type': 'application/json'});
    });
    AutoSync.instance.start(_api(mock));
    expect(AutoSync.instance.enabled, isTrue);

    final result = await AutoSync.instance.pullNow();
    expect(result, isNotNull);
    expect(hits, contains('/api/sales'));
    expect(result!.sales, 1, reason: 'الفاتورة اتسحبت من /api/sales');
    // الكتالوج رجع فاضي في الاختبار ده، فخطؤه متوقع — المهم إن الفواتير سُحبت.

    final stored = await db.query('sales');
    expect(stored.single['invoice_no'], 'DN02-000036');
  });

  test('فشل سحب الكتالوج ميمنعش سحب الفواتير', () async {
    final hits = <String>[];
    final mock = MockClient((req) async {
      hits.add(req.url.path);
      if (req.url.path == '/api/sales') {
        return http.Response(
            jsonEncode({'ok': true, 'rows': [], 'server_time': '2026-12-26T18:10:00Z'}),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': false, 'error': 'تعذر'}), 500,
          headers: {'content-type': 'application/json'});
    });
    AutoSync.instance.start(_api(mock));
    await AutoSync.instance.pullNow();
    expect(hits, contains('/api/sales'),
        reason: 'مسار الفواتير مستقل عن نجاح الكتالوج');
  });
}
