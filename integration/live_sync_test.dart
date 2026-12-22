// اختبار تكامل حقيقي للأوفلاين-فرست على test-pharmacy:
// كتابة محلية → طابور مزامنة → السيرفر → التحقق من الاتجاهين.
//
//   flutter test integration/live_sync_test.dart --dart-define=...
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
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
    test('تكامل المزامنة (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  sqfliteFfiInit();
  late Database db;
  late ApiClient api;
  final suffix = Random().nextInt(999999).toString();

  setUpAll(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
  });

  tearDownAll(() async => db.close());

  test('1) سحب من السيرفر → الأصناف بقت محليًا', () async {
    final report = await CatalogSync(api: api, db: db).pullAll();
    expect(report.error, isNull);
    expect(report.products, greaterThan(0));
    final local = await ProductRepository(db: db).list();
    expect(local, isNotEmpty);
    // ignore: avoid_print
    print('PULL: ${report.products} صنف · ${report.batches} تشغيلة · محلي=${local.length}');
  });

  test('2) إضافة صنف من التطبيق (أوفلاين) → مزامنة → يظهر على السيرفر', () async {
    final repo = ProductRepository(db: db);
    final name = 'صنف مزامنة $suffix';
    final id = await repo.saveProduct(Product(name: name, barcode: 'SY$suffix', priceStrip: 15, unitsPerBox: 12));

    expect(await repo.pendingCount(), greaterThan(0), reason: 'لازم يبقى في الطابور قبل المزامنة');

    final report = await SyncEngine(api: api, db: db).push();
    expect(report.pushed, greaterThan(0), reason: 'السطر لازم يتزامن');
    expect(report.conflicts, 0);

    final saved = await repo.byId(id);
    expect(saved!.serverId, isNotNull, reason: 'server_id لازم يتخزن بعد المزامنة');

    final list = await api.raw('GET', '/api/products');
    final rows = (list['rows'] ?? list['products'] ?? const []) as List;
    final found = rows.whereType<Map>().firstWhere((r) => (r['name'] ?? '').toString() == name,
        orElse: () => <String, dynamic>{});
    expect(found['name'], name, reason: 'الصنف لازم يظهر على السيرفر');
    // ignore: avoid_print
    print('PUSH PRODUCT: local_id=$id server_id=${saved.serverId}');
  });

  test('3) إضافة من الموقع → تظهر في التطبيق بعد السحب', () async {
    final created = await api.raw('POST', '/api/products', body: {
      'name': 'صنف من الموقع $suffix',
      'barcode': 'WS$suffix',
      'price_strip': 8,
      'strips_per_box': 20,
      'active': 1,
    });
    expect(created['ok'], isTrue);

    final report = await CatalogSync(api: api, db: db).pullAll();
    expect(report.error, isNull);

    final local = await ProductRepository(db: db).list(query: 'صنف من الموقع $suffix');
    expect(local, isNotEmpty, reason: 'الصنف اللي اتعمل على الموقع لازم ينزل في التطبيق');
    expect(local.first.product.priceStrip, 8);
    // ignore: avoid_print
    print('PULL FROM SITE: ${local.first.product.name} · server_id=${local.first.product.serverId}');
  });

  test('4) فاتورة من التطبيق (أوفلاين) → مزامنة → تظهر في مبيعات الموقع', () async {
    final repo = ProductRepository(db: db);
    // صنف محلي بتشغيلة — البيع بيتخصم منه محليًا قبل المزامنة
    final productId = await repo.saveProduct(Product(name: 'صنف بيع $suffix', priceStrip: 20, unitsPerBox: 10));
    await repo.saveBatch(Batch(
      productId: productId,
      batchNo: 'SYNC-$suffix',
      expiryDate: '2027-12-01',
      qtyStrips: 20,
      costStrip: 12,
    ));

    final cart = Cart().add(CartLine(
        productId: productId, name: 'صنف بيع $suffix', unitPrice: 20, qty: 2));
    final sale = await SaleRepository(db: db).createSale(cart, paymentMethod: 'cash', paid: 50, userName: _email);
    expect(sale.ok, isTrue);
    expect(sale.total, 40);

    final batches = await repo.batchesFor(productId);
    expect(batches.first.qtyStrips, 18, reason: 'الخصم المحلي تم قبل المزامنة');

    final report = await SyncEngine(api: api, db: db).push();
    expect(report.pushed, greaterThan(0));
    expect(report.conflicts, 0);

    final outboxRows = await db.query('outbox');
    // ignore: avoid_print
    print('OUTBOX: ${outboxRows.map((r) => '${r['entity']}/${r['op']}/${r['status']}/${r['last_error']}').join(' | ')}');
    // ignore: avoid_print
    print('SYNC REPORT: pushed=${report.pushed} failed=${report.failed} conflicts=${report.conflicts} pending=${report.pending}');
    final saleRow = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
    final serverId = (saleRow['server_id'] as num?)?.toInt();
    expect(serverId, isNotNull, reason: 'الفاتورة لازم تاخد id من السيرفر');
    expect((saleRow['invoice_no'] ?? '').toString(), contains('TESTPHARMA'),
        reason: 'رقم الفاتورة الرسمي بدل المؤقت');

    final sales = await api.raw('GET', '/api/sales');
    final rows = (sales['rows'] ?? sales['sales'] ?? const []) as List;
    final found = rows.whereType<Map>().any((r) => (r['id'] as num?)?.toInt() == serverId);
    expect(found, isTrue, reason: 'الفاتورة لازم تظهر في مبيعات الموقع');
    // ignore: avoid_print
    print('PUSH SALE: local=${sale.saleId} server=$serverId code=${saleRow['invoice_no']} total=${sale.total}');
  });
}
