import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/sync_cursor.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'tt03',
      httpClient: mock,
    )..sessionCookie = 'x';

Map<String, dynamic> _product(int id, String name, {double price = 12.5}) => {
      'id': id,
      'name': name,
      'price_strip': price,
      'stock_strips': 10,
      'active': 1,
    };

/// سيرفر وهمي بيدعم السحب التفاضلي: بيرجّع اللي اتغير بعد `since` بس،
/// ومعاه `server_time` و`deleted_ids`.
class _FakeServer {
  _FakeServer({required this.products});

  final List<Map<String, dynamic>> products;
  static const List<Map<String, dynamic>> customers = [];
  final List<String> productQueries = [];
  String serverTime = '2026-12-26T08:00:00Z';

  /// المنتجات اللي اتغيرت بعد كل وقت (بمفتاح serverTime).
  final Map<String, List<Map<String, dynamic>>> changes = {};
  final Map<String, List<int>> deletions = {};

  MockClient get client => MockClient((req) async {
        final path = req.url.path;
        Map<String, dynamic> body;
        if (path == '/api/bootstrap') {
          body = {'ok': true, 'tenant': {'slug': 'tt03'}};
        } else if (path == '/api/products') {
          final since = req.url.queryParameters['since'];
          productQueries.add(req.url.query.toString());
          final rows = since == null ? products : (changes[since] ?? const []);
          body = {
            'ok': true,
            'rows': rows,
            if (since != null) 'deleted_ids': deletions[since] ?? const <int>[],
            'server_time': serverTime,
          };
        } else if (path == '/api/batches') {
          body = {'ok': true, 'rows': <dynamic>[], 'server_time': serverTime};
        } else if (path == '/api/customers') {
          body = {'ok': true, 'rows': customers, 'server_time': serverTime};
        } else if (path == '/api/suppliers') {
          body = {'ok': true, 'rows': <dynamic>[], 'server_time': serverTime};
        } else {
          body = {'ok': true};
        }
        return http.Response(jsonEncode(body), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });
}

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  test('أول سحب كامل، والتاني تفاضلي باللي اتغير بس + المحذوف', () async {
    final server = _FakeServer(products: [
      for (var i = 1; i <= 120; i++) _product(i, 'صنف $i'),
    ]);
    final sync = CatalogSync(api: _client(server.client), db: db);

    // 1) أول سحب: مفيش مؤشر → طلب كامل.
    final first = await sync.pullAll();
    expect(first.error, isNull);
    expect(first.incremental, isFalse, reason: 'أول سحب بعد التثبيت كامل');
    expect(first.products, 120);
    expect(server.productQueries.first.contains('since='), isFalse);
    expect(await SyncCursor.since(db, 'products', tenant: 'tt03'), '2026-12-26T08:00:00Z');

    // 2) السيرفر بقى فيه تغيير واحد + حذف واحد.
    server.changes['2026-12-26T08:00:00Z'] = [_product(5, 'صنف ٥ (سعر جديد)', price: 20)];
    server.deletions['2026-12-26T08:00:00Z'] = [77];
    server.serverTime = '2026-12-26T08:30:00Z';

    final second = await sync.pullAll();
    expect(second.error, isNull);
    expect(second.incremental, isTrue);
    expect(second.products, 1, reason: 'صف واحد بس نزل — مش 120');
    expect(second.deleted, 1);
    expect(server.productQueries.last, contains('since=2026-12-26T08%3A00%3A00Z'));

    // التعديل وصل
    final p5 = await db.query('products', where: 'server_id = ?', whereArgs: [5]);
    expect(p5.single['price_strip'], 20);

    // المحذوف اتعلّم مش اتمسح
    final p77 = await db.query('products', where: 'server_id = ?', whereArgs: [77]);
    expect(p77.single['on_server'], 0);
    expect((await db.query('products')).length, 120, reason: 'مفيش صف اتمسح من المحلي');

    // المؤشر اتقدم
    expect(await SyncCursor.since(db, 'products', tenant: 'tt03'), '2026-12-26T08:30:00Z');
  });

  test('مفيش تغيير → صفر صفوف نزلت (بدل 120 كل ٣٠ ثانية)', () async {
    final server = _FakeServer(products: [
      for (var i = 1; i <= 120; i++) _product(i, 'صنف $i'),
    ]);
    final sync = CatalogSync(api: _client(server.client), db: db);
    await sync.pullAll();
    server.serverTime = '2026-12-26T09:00:00Z';

    final second = await sync.pullAll();
    expect(second.incremental, isTrue);
    expect(second.products, 0, reason: 'السحب التفاضلي بيرجّع اللي اتغير بس');
  });

  test('السيرفر اللي مابيدعمش since بيرجع للسحب الكامل من غير فقد بيانات', () async {
    // سيرفر قديم: بيرجّع الكل دايمًا ومفيش server_time.
    var fullRows = 3;
    final legacy = MockClient((req) async {
      if (req.url.path == '/api/bootstrap') {
        return http.Response(jsonEncode({'ok': true, 'tenant': {'slug': 'tt03'}}), 200,
            headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/products') {
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': [for (var i = 1; i <= fullRows; i++) _product(i, 'صنف $i')],
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true, 'rows': <dynamic>[]}), 200,
          headers: {'content-type': 'application/json'});
    });
    final sync = CatalogSync(api: _client(legacy), db: db);

    // نحط مؤشر من سيرفر قديم كان بيدعم — عشان نتأكد إنه بيتراجع بأمان.
    await SyncCursor.save(db, 'products', '2026-12-26T07:00:00Z', tenant: 'tt03');
    final report = await sync.pullAll();
    expect(report.error, isNull);
    expect(report.products, 3, reason: 'السحب الكامل لسه شغال');
    expect(await SyncCursor.isSupported(db, 'products', tenant: 'tt03'), isFalse);
    expect(await SyncCursor.since(db, 'products', tenant: 'tt03'), isNull,
        reason: 'بعد ما اتعلّم إنه مش بيدعم، مابنعبتش since تاني');
  });

  test('تعديل محلي مستني في الطابور مايتلغيش بالسحب التفاضلي', () async {
    final server = _FakeServer(products: [_product(5, 'صنف ٥')]);
    final sync = CatalogSync(api: _client(server.client), db: db);
    await sync.pullAll();

    final local = await db.query('products', where: 'server_id = ?', whereArgs: [5]);
    final localId = (local.single['id'] as num).toInt();
    await db.insert('outbox', {
      'entity': 'product',
      'local_id': localId,
      'op': 'update',
      'payload': '{}',
      'status': 'pending',
      'created_at': DateTime.now().toIso8601String(),
    });

    server.changes['2026-12-26T08:00:00Z'] = [_product(5, 'اسم من السيرفر', price: 99)];
    server.serverTime = '2026-12-26T10:00:00Z';
    await sync.pullAll();

    final after = await db.query('products', where: 'id = ?', whereArgs: [localId]);
    expect(after.single['name'], 'صنف ٥', reason: 'التعديل المحلي المستني محفوظ');
    final pending = await db.query('outbox', where: "status = 'pending'");
    expect(pending.length, 1, reason: 'الطابور زي ما هو');
  });

  test('مسح البيانات بيرجّع السحب الكامل', () async {
    final server = _FakeServer(products: [_product(1, 'صنف')]);
    final sync = CatalogSync(api: _client(server.client), db: db);
    await sync.pullAll();
    expect(await SyncCursor.since(db, 'products', tenant: 'tt03'), isNotNull);

    await SyncCursor.clearAll(db, tenant: 'tt03');
    expect(await SyncCursor.since(db, 'products', tenant: 'tt03'), isNull);

    server.productQueries.clear();
    await sync.pullAll();
    expect(server.productQueries.single.contains('since='), isFalse, reason: 'سحب كامل تاني');
  });

  test('مؤشر صيدلية تانية مايتستخدمش', () async {
    final server = _FakeServer(products: [_product(1, 'صنف')]);
    await SyncCursor.save(db, 'products', '2026-12-26T06:00:00Z', tenant: 'other');
    final sync = CatalogSync(api: _client(server.client), db: db);
    await sync.pullAll();
    expect(server.productQueries.single.contains('since='), isFalse,
        reason: 'مؤشر tt03 مش موجود → سحب كامل');
  });
}
