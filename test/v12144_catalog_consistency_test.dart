import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/sync_cursor.dart';

/// v1.21.44 — اتساق كتالوج الأصناف بين السيرفر والجهاز:
/// الصنف اللي السيرفر شايفه محذوف/متوقف مايفضلش ظاهر في الكاشير كأنه قابل
/// للبيع (كان بيظهر ومستحيل يتبصرف)، ولما يرجع مفعّل يرجع يظهر تاني.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  ApiClient client(Future<http.Response> Function(http.Request) handler) => ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev-1',
        tenantSlug: 'tt03',
        httpClient: MockClient(handler),
      );

  Future<int> seed(String name, int serverId) async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: name, priceStrip: 10));
    await db.update('products', {'server_id': serverId, 'is_active': 1, 'on_server': 1},
        where: 'id = ?', whereArgs: [id]);
    // الصنف اترفع خلاص: مفيش سطر معلّق في الطابور (السطر المعلّق بيمنع السحب
    // إنه يكتب فوق الصنف — سلوك مقصود).
    await db.delete('outbox', where: "entity = 'product'");
    return id;
  }

  http.Response ok(Map<String, dynamic> body) => http.Response(jsonEncode(body), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});

  test('صنف السيرفر شايفه محذوف → بيتعلّم غير مفعّل ويختفي من الكاشير', () async {
    final keep = await seed('صنف موجود', 1);
    final gone = await seed('صنف قديم', 2);
    await SyncCursor.save(db, 'products', '2026-12-30T20:00:00Z', tenant: 'tt03');

    final api = client((req) async {
      if (req.url.path == '/api/bootstrap') {
        return ok({'ok': true, 'tenant': {'slug': 'tt03'}});
      }
      if (req.url.path == '/api/products') {
        // سحب تفاضلي: السيرفر بيقول إن الصنف ٢ اتشال.
        return ok({
          'ok': true,
          'rows': <dynamic>[],
          'deleted_ids': [2],
          'server_time': '2026-12-30T20:10:00Z',
        });
      }
      return ok({'ok': true, 'rows': <dynamic>[], 'server_time': '2026-12-30T20:10:00Z'});
    });

    await CatalogSync(api: api, db: db).pullAll();

    final repo = ProductRepository(db: db);
    expect(await repo.serverState(gone), 'removed');
    final goneRow = (await db.query('products', where: 'id = ?', whereArgs: [gone])).first;
    expect(goneRow['is_active'], 0, reason: 'مايفضلش ظاهر في الكاشير ومستحيل يتباع');
    final listed = await repo.list();
    expect(listed.map((r) => r.product.id), contains(keep));
    expect(listed.map((r) => r.product.id), isNot(contains(gone)));
  });

  test('السيرفر رجّع الصنف مفعّل → يرجع يظهر تلقائيًا', () async {
    final gone = await seed('صنف قديم', 2);
    await db.update('products', {'on_server': 0, 'is_active': 0},
        where: 'id = ?', whereArgs: [gone]);
    await SyncCursor.save(db, 'products', '2026-12-30T20:00:00Z', tenant: 'tt03');

    final api = client((req) async {
      if (req.url.path == '/api/bootstrap') {
        return ok({'ok': true, 'tenant': {'slug': 'tt03'}});
      }
      if (req.url.path == '/api/products') {
        return ok({
          'ok': true,
          'rows': [
            {'id': 2, 'name': 'صنف قديم', 'price_strip': 10, 'stock_strips': 3, 'active': 1}
          ],
          'deleted_ids': <int>[],
          'server_time': '2026-12-30T20:20:00Z',
        });
      }
      return ok({'ok': true, 'rows': <dynamic>[], 'server_time': '2026-12-30T20:20:00Z'});
    });

    await CatalogSync(api: api, db: db).pullAll();

    final repo = ProductRepository(db: db);
    expect(await repo.serverState(gone), 'on');
    final row = (await db.query('products', where: 'id = ?', whereArgs: [gone])).first;
    expect(row['is_active'], 1, reason: 'رجع مفعّل على السيرفر فيرجع يظهر');
    expect((await repo.list()).map((r) => r.product.id), contains(gone));
  });
}
