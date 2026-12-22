import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/stock_math.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  Future<int> seedProduct({String name = 'أوجمنتين', int batchQty = 10, String expiry = '2027-06-01'}) async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: name, priceStrip: 25, priceBox: 250, unitsPerBox: 10));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B1', expiryDate: expiry, qtyStrips: batchQty, costStrip: 18));
    return id;
  }

  test('حفظ صنف بيكتب في outbox في نفس العملية', () async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'صنف جديد', priceStrip: 10));
    expect(id, greaterThan(0));

    final outbox = await db.query('outbox');
    expect(outbox.length, 1);
    expect(outbox.first['entity'], 'product');
    expect(outbox.first['op'], 'create');
    final payload = jsonDecode(outbox.first['payload'] as String) as Map;
    expect(payload['name'], 'صنف جديد');
    expect(payload['strips_per_box'], 1);
  });

  test('قائمة الأصناف بترجع الرصيد وحالة المخزون', () async {
    await seedProduct(batchQty: 7);
    final rows = await ProductRepository(db: db).list();
    expect(rows.length, 1);
    expect(rows.first.sellable, 7);
    expect(rows.first.state, StockState.available);
  });

  test('الفلتر بيفصل المتوفر عن الناقص', () async {
    final repo = ProductRepository(db: db);
    final a = await repo.saveProduct(Product(name: 'متوفر'));
    await repo.saveBatch(Batch(productId: a, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 5));
    await repo.saveProduct(Product(name: 'ناقص'));

    final available = await repo.list(filter: ProductFilter.available);
    final out = await repo.list(filter: ProductFilter.out);
    expect(available.map((r) => r.product.name), contains('متوفر'));
    expect(out.map((r) => r.product.name), contains('ناقص'));
  });

  test('البيع بيخصم من التشغيلات بترتيب FEFO ويسجل في outbox', () async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'دواء', priceStrip: 10, unitsPerBox: 10));
    await repo.saveBatch(Batch(productId: id, batchNo: 'OLD', expiryDate: '2027-01-01', qtyStrips: 5));
    await repo.saveBatch(Batch(productId: id, batchNo: 'NEW', expiryDate: '2028-01-01', qtyStrips: 10));

    final cart = const Cart().add(CartLine(productId: 1, name: 'دواء', unitPrice: 10, qty: 8));
    final sale = await SaleRepository(db: db).createSale(cart, paymentMethod: 'cash', paid: 100);

    expect(sale.ok, isTrue);
    expect(sale.total, 80);
    final batches = await repo.batchesFor(id);
    final old = batches.firstWhere((b) => b.batchNo == 'OLD');
    final fresh = batches.firstWhere((b) => b.batchNo == 'NEW');
    expect(old.qtyStrips, 0, reason: 'الأقرب انتهاءً بيتخصم الأول');
    expect(fresh.qtyStrips, 7);

    final outbox = await db.query('outbox', where: "entity = 'sale'");
    expect(outbox.length, 1);
    final payload = jsonDecode(outbox.first['payload'] as String) as Map;
    expect(payload['client_uuid'], isNotNull);
    expect((payload['items'] as List).length, 1);

    // الصنف الواحد سطر واحد في الفاتورة حتى لو اتقسم على تشغيلتين،
    // والكمية والإجمالي بيتكتبوا مرة واحدة.
    final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [sale.saleId]);
    expect(items.length, 1);
    expect((items.first['qty_strips'] as num).toDouble(), 8);
    expect((items.first['total'] as num).toDouble(), 80);
  });

  test('الفاتورة سطر واحد للصنف الواحد لو اتقسم على تشغيلتين', () async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'أموكسيسيل', priceStrip: 78, unitsPerBox: 12));
    await repo.saveBatch(Batch(productId: id, batchNo: 'A', expiryDate: '2027-01-01', qtyStrips: 8));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B', expiryDate: '2028-01-01', qtyStrips: 10));

    final cart = const Cart().add(CartLine(productId: 1, name: 'أموكسيسيل', unitPrice: 78, qty: 12));
    final sale = await SaleRepository(db: db).createSale(cart, paymentMethod: 'cash', paid: 936);

    final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [sale.saleId]);
    expect(items.length, 1, reason: 'سطر واحد للصنف مهما اشتغل من تشغيلات');
    expect((items.first['qty_strips'] as num).toDouble(), 12);
    expect((items.first['total'] as num).toDouble(), 936);

    final batches = await repo.batchesFor(id);
    expect(batches.firstWhere((b) => b.batchNo == 'A').qtyStrips, 0);
    expect(batches.firstWhere((b) => b.batchNo == 'B').qtyStrips, 6);
  });

  test('رقم الفاتورة بكود الصيدلية وتسلسل محلي من ٦ أرقام', () async {
    await db.insert('app_meta', {'key': 'pharmacy_code', 'value': 'TEST'});
    await seedProduct(batchQty: 20);
    final repo = SaleRepository(db: db);
    final first = await repo.createSale(
        const Cart().add(CartLine(productId: 1, name: 'أوجمنتين', unitPrice: 25, qty: 1)),
        paymentMethod: 'cash',
        paid: 25);
    final second = await repo.createSale(
        const Cart().add(CartLine(productId: 1, name: 'أوجمنتين', unitPrice: 25, qty: 1)),
        paymentMethod: 'cash',
        paid: 25);
    expect(first.invoiceNo, 'TEST-000001');
    expect(second.invoiceNo, 'TEST-000002');
  });

  test('من غير كود صيدلية الفاتورة بتاخد البادئة الاحتياطية', () async {
    await seedProduct(batchQty: 5);
    final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'أوجمنتين', unitPrice: 25, qty: 1)),
        paymentMethod: 'cash',
        paid: 25);
    expect(sale.invoiceNo, 'PH-000001');
  });

  test('باركود الصنف الجديد بيتولّد ببادئة كود الصيدلية', () async {
    await db.insert('app_meta', {'key': 'pharmacy_code', 'value': 'TEST'});
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'صنف من غير باركود'));
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id]);
    expect((rows.first['barcode'] ?? '').toString(), 'TEST-000001');

    // باركود اللي المستخدم كتبه بيفضل زي ما هو.
    final manual = await repo.saveProduct(Product(name: 'باركود يدوي', barcode: '6221001'));
    final manualRows = await db.query('products', where: 'id = ?', whereArgs: [manual]);
    expect((manualRows.first['barcode'] ?? '').toString(), '6221001');
  });

  test('حالة الفاتورة: مستنية، بعدين متزامنة، والرفض بيتقرا بسبب', () async {
    await seedProduct(batchQty: 5);
    final repo = SaleRepository(db: db);
    final sale = await repo.createSale(
        const Cart().add(CartLine(productId: 1, name: 'أوجمنتين', unitPrice: 25, qty: 1)),
        paymentMethod: 'cash',
        paid: 25);

    var state = await repo.syncState(sale.saleId);
    expect(state.status, SaleSyncStatus.queued);

    await db.update('outbox', {'status': 'done'}, where: "entity = 'sale'");
    state = await repo.syncState(sale.saleId);
    expect(state.status, SaleSyncStatus.synced);

    await db.update('outbox', {'status': 'conflict', 'last_error': 'الإجمالي غلط'},
        where: "entity = 'sale'");
    state = await repo.syncState(sale.saleId);
    expect(state.status, SaleSyncStatus.rejected);
    expect(state.error, 'الإجمالي غلط');
  });

  test('البيع بيفشل بالكامل لو المخزون ناقص', () async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'قليل', priceStrip: 10));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 2));

    final cart = const Cart().add(CartLine(productId: 1, name: 'قليل', unitPrice: 10, qty: 5));
    await expectLater(
      SaleRepository(db: db).createSale(cart, paymentMethod: 'cash', paid: 50),
      throwsA(isA<SaleException>()),
    );
    final batches = await repo.batchesFor(id);
    expect(batches.first.qtyStrips, 2, reason: 'مفيش خصم نصفي');
    expect((await db.query('sales')).length, 0);
  });

  test('المرتجع بيرجّع الكمية للتشغيلة ويسجل في الطابور', () async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'مرتجع', priceStrip: 10));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 10));

    final cart = const Cart().add(CartLine(productId: 1, name: 'مرتجع', unitPrice: 10, qty: 4));
    final sale = await SaleRepository(db: db).createSale(cart, paymentMethod: 'cash', paid: 40);
    expect(sale.ok, isTrue);

    // نحاكي إن الفاتورة اتزامنت (السيرفر رجّع id).
    await db.update('sales', {'server_id': 999}, where: 'id = ?', whereArgs: [sale.saleId]);

    final returns = ReturnRepository(db: db);
    final invoice = (await returns.invoices()).first;
    expect(invoice.canReturn, isTrue);

    final lines = await returns.returnableLines(sale.saleId);
    expect(lines.first.remaining, 4);

    final plan = ReturnMath.plan({1: 3}, lines);
    expect(plan.ok, isTrue);
    final done = await returns.createReturn(invoice: invoice, plan: plan, reason: 'علبة مفتوحة');
    expect(done.strips, 3);
    expect(done.total, 30);

    final batches = await repo.batchesFor(id);
    expect(batches.first.qtyStrips, 9, reason: '6 باقية + 3 مرتجع');

    final outbox = await db.query('outbox', where: "entity = 'return'");
    expect(outbox.length, 1);
  });

  test('المرتجع ممنوع قبل مزامنة الفاتورة', () async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(name: 'x', priceStrip: 10));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 5));
    final cart = const Cart().add(CartLine(productId: 1, name: 'x', unitPrice: 10, qty: 1));
    final sale = await SaleRepository(db: db).createSale(cart, paymentMethod: 'cash', paid: 10);

    final returns = ReturnRepository(db: db);
    final invoice = (await returns.invoices()).first;
    expect(invoice.canReturn, isFalse);
    final plan = ReturnMath.plan({1: 1}, await returns.returnableLines(sale.saleId));
    await expectLater(
      returns.createReturn(invoice: invoice, plan: plan),
      throwsA(isA<StateError>()),
    );
  });

  test('السحب من السيرفر بيضيف أصناف جديدة ومش بيمسح تعديل محلي مستني', () async {
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((req) async {
        if (req.url.path.endsWith('/api/bootstrap')) {
          return http.Response(
            jsonEncode({
              'ok': true,
              'products': [
                {'id': 5001, 'name': 'صنف من الموقع', 'barcode': '5001', 'price_strip': 12.5, 'strips_per_box': 20, 'min_stock': 3, 'active': 1},
                {'id': 5002, 'name': 'صنف متزامن', 'barcode': '5002', 'price_strip': 7, 'active': 1},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'ok': true, 'rows': []}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

    final report = await CatalogSync(api: api, db: db).pullAll();
    expect(report.products, 2);
    final repo = ProductRepository(db: db);
    final rows = await repo.list();
    expect(rows.map((r) => r.product.name), containsAll(['صنف من الموقع', 'صنف متزامن']));
    final pulled = rows.firstWhere((r) => r.product.name == 'صنف من الموقع');
    expect(pulled.product.priceStrip, 12.5);
    expect(pulled.product.unitsPerBox, 20);
    expect(pulled.product.serverId, 5001);

    // تعديل محلي مستني على صنف متزامن → السحب مش بيكتب فوقه
    final local = rows.firstWhere((r) => r.product.name == 'صنف متزامن').product;
    await repo.saveProduct(local.copyWith(name: 'اسم محلي'));
    await CatalogSync(api: api, db: db).pullAll();
    final after = await repo.byId(local.id!);
    expect(after!.name, 'اسم محلي', reason: 'التعديل المحلي المستني مش بيتكتبش فوقه');
  });
}
