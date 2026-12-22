// أمر شراء: بيتسجل محليًا، بيتزامن، وبيظهر على السيرفر بالأصناف والإجمالي الصح.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/purchase_order_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('أمر شراء (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('أمر شراء بيتزامن ويظهر على السيرفر بالإجمالي الصح',
      timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();

    final suppliers = await PartyRepository(db: db).suppliers();
    expect(suppliers, isNotEmpty);
    final supplier = suppliers.first;

    final local = await db.query('products', where: 'server_id IS NOT NULL', limit: 2, orderBy: 'name');
    final products = local.map(Product.fromDb).toList();
    final p = products.first;

    final repo = PurchaseOrderRepository(api: api, db: db);
    final orderId = await repo.create(
      supplierId: supplier.serverId ?? 0,
      supplierName: supplier.name,
      items: [
        PurchaseOrderLine(
          productId: p.serverId!,
          productName: p.name,
          qtyBoxes: 2,
          bonusBoxes: 1,
          costBox: 100,
          batchNo: 'B-PO-TEST',
          expiryDate: '2027-12-31',
        ),
      ],
      note: 'أمر اختبار التطبيق',
    );
    expect(orderId, greaterThan(0));

    final before = await repo.list(refresh: false);
    // ignore: avoid_print
    print('LOCAL ORDER: code="${before.first.code}" pending=${before.first.pending} total=${before.first.total}');
    expect(before.first.pending, isTrue);

    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} failed=${push.failed} pending=${push.pending}');
    if (push.failed > 0) {
      for (final row in await db.query('outbox', where: "status <> 'done'")) {
        // ignore: avoid_print
        print('  LEFT ${row['entity']}/${row['status']} err=${row['last_error'] ?? ''}');
      }
    }
    expect(push.failed, 0);

    final after = await repo.list(refresh: false);
    // ignore: avoid_print
    print('SYNCED ORDER: code="${after.first.code}" serverId=${after.first.serverId}');
    expect(after.first.code, isNotEmpty);
    expect(after.first.pending, isFalse);

    final res = await api.raw('GET', '/api/purchase-orders');
    final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
    final server = rows.where((r) => '${r['code']}' == after.first.code).toList();
    expect(server.length, 1, reason: 'الأمر لازم يكون على السيرفر مرة واحدة');
    // ignore: avoid_print
    print('SERVER ORDER: ${server.first['code']} total=${server.first['total']} supplier=${server.first['supplier_name']}');
    expect(double.tryParse('${server.first['total']}') ?? 0, closeTo(200, 0.01));

    await db.close();
  });
}
