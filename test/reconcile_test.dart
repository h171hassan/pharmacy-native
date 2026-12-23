import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// المصالحة: بتضيف الناقص، بتصحح الأرقام، وبتسيب العمليات غير المرفوعة في الطابور.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  ApiClient client(List<Map<String, dynamic>> products) => ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/products') {
            return http.Response(jsonEncode({'ok': true, 'rows': products}), 200,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true, 'rows': []}), 200,
              headers: {'content-type': 'application/json'});
        }),
      );

  test('صنف ناقص → بيتضاف، ورصيد مختلف → بيتصحح', () async {
    final repo = ProductRepository(db: db);
    final existing = await repo.saveProduct(Product(name: 'موجود', priceStrip: 10));
    await db.update('products', {'server_id': 800, 'stock_strips': 3}, where: 'id = ?', whereArgs: [existing]);

    final report = await CatalogSync(
      api: client([
        {'id': 800, 'name': 'موجود', 'price_strip': 12, 'strips_per_box': 1, 'stock_strips': 40},
        {'id': 801, 'name': 'جديد', 'price_strip': 20, 'strips_per_box': 1, 'stock_strips': 5},
      ]),
      db: db,
    ).reconcile();

    expect(report.ok, isTrue);
    expect(report.added, 1);
    final rows = await db.query('products');
    expect(rows.length, 2);
    final updatedRow = rows.firstWhere((r) => (r['server_id'] as num) == 800);
    expect((updatedRow['price_strip'] as num).toDouble(), 12, reason: 'السعر من السيرفر');
    expect((updatedRow['stock_strips'] as num).toDouble(), 40, reason: 'الرصيد من السيرفر');
  });

  test('عملية غير مرفوعة بتفضل في الطابور بعد المصالحة', () async {
    await db.insert('outbox', {
      'entity': 'sale',
      'op': 'create',
      'local_id': 1,
      'payload': '{}',
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    final report = await CatalogSync(
      api: client([
        {'id': 900, 'name': 'صنف', 'price_strip': 5, 'strips_per_box': 1}
      ]),
      db: db,
    ).reconcile();
    expect(report.pending, 1);
    expect(report.pendingPreserved, isTrue);
    expect(await db.query('outbox'), hasLength(1));
  });

  test('صنف اتشال من السيرفر → بيتعلّم مش موجود (مش بيتمسح)', () async {
    final repo = ProductRepository(db: db);
    final stale = await repo.saveProduct(Product(name: 'قديم', priceStrip: 9));
    await db.update('products', {'server_id': 777}, where: 'id = ?', whereArgs: [stale]);

    final report = await CatalogSync(
      api: client([
        {'id': 901, 'name': 'حالي', 'price_strip': 5, 'strips_per_box': 1}
      ]),
      db: db,
    ).reconcile();

    expect(report.removed, 1);
    final row = (await db.query('products', where: 'id = ?', whereArgs: [stale])).first;
    expect(row['on_server'], 0);
    expect(await repo.serverState(stale), 'removed');
  });
}
