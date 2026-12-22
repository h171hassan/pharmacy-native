// مرتجع حقيقي على فاتورة وحدات: بيع قرص → مرتجع ٣ أقراص → السيرفر يرجع الشرائط للمخزون.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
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

double _num(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('مرتجع وحدات (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('بيع ٣ أقراص ثم مرتجع ٢ قرص: المخزون يرجع ٠.٢ شريط',
      timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final pull = await CatalogSync(api: api, db: db).pullAll();
    expect(pull.error, isNull);

    // صنف أقراص برصيد كافي
    final boot = await api.bootstrap();
    final products = ((boot['products'] as List?) ?? const []).whereType<Map>()
        .map((p) => Product.fromApi(Map<String, dynamic>.from(p)))
        .where((p) => p.canSellUnit && p.unitsPerStrip > 0)
        .toList();
    final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();
    final stockMap = {for (final s in stock) (s['product_id'] as num).toInt(): _num(s['stock'])};
    final p = products.firstWhere((x) => (stockMap[x.serverId] ?? 0) >= 5, orElse: () => products.first);
    // ignore: avoid_print
    print('RETURN UNIT PRODUCT: ${p.serverId} ${p.name} units/strip=${p.unitsPerStrip} strip=${p.stripPrice} unit=${p.singleUnitPrice}');

    final local = await db.query('products', where: 'server_id = ?', whereArgs: [p.serverId]);
    expect(local, isNotEmpty, reason: 'الصنف لازم يكون متسحب محليًا');
    final localId = (local.first['id'] as num).toInt();

    final cart = Cart(lines: [
      CartLine(
        productId: localId,
        name: p.name,
        unitPrice: p.singleUnitPrice,
        qty: 3,
        unit: SellUnit.unit,
        unitsPerBox: p.unitsPerBox,
        unitsPerStrip: p.unitsPerStrip,
        unitLabel: p.unitKindLabel,
        availableStrips: (stockMap[p.serverId] ?? 0).round(),
      ),
    ]);
    final saleRepo = SaleRepository(db: db);
    final sale = await saleRepo.createSale(
      cart,
      paymentMethod: 'cash',
      paid: (cart.total / 0.25).round() * 0.25,
      userName: 'اختبار التطبيق',
      branchId: 1003,
      // السيرفر بيقرّب الإجمالي لأقرب ٠.٢٥ (إعداد price_rounding) — بنعمل نفس التقريب.
      totalOverride: (cart.total / 0.25).round() * 0.25,
    );
    // ignore: avoid_print
    print('SALE LOCAL: id=${sale.saleId} no=${sale.invoiceNo} total=${sale.total} strips=${cart.stripsCount}');

    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} conflicts=${push.conflicts} failed=${push.failed}');
    final outbox = await db.query('outbox');
    for (final row in outbox) {
      // ignore: avoid_print
      print('  OUTBOX ${row['entity']}/${row['status']} err=${row['last_error'] ?? row['error'] ?? ''} payload=${(row['payload'] ?? '').toString()}');
    }
    final saleRow = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
    final serverSaleId = (saleRow['server_id'] as num?)?.toInt();
    // ignore: avoid_print
    print('SALE SERVER: id=$serverSaleId code=${saleRow['invoice_no']}');
    expect(serverSaleId, isNotNull, reason: 'الفاتورة لازم تتزامن');

    Future<double> stockOf() async {
      final res = await api.raw('GET', '/api/batches');
      return ((res['rows'] as List?) ?? const [])
          .whereType<Map>()
          .where((b) => (b['product_id'] as num?)?.toInt() == p.serverId)
          .fold<double>(0, (sum, b) => sum + _num(b['qty_strips']));
    }

    final afterSale = await stockOf();

    // مرتجع ٢ قرص
    final returns = ReturnRepository(db: db, api: api);
    final lines = await returns.returnableLines(sale.saleId);
    expect(lines, isNotEmpty);
    // ignore: avoid_print
    print('RETURNABLE: ${lines.first.productName} sold=${lines.first.soldStrips} unit=${lines.first.unit} factor=${lines.first.unitFactor} display=${lines.first.display}');

    final plan = ReturnMath.plan({localId: 2 * (1 / p.unitsPerStrip)}, lines);
    expect(plan.ok, isTrue, reason: plan.errors.join(', '));
    final invoice = InvoiceRow(row: (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first);
    final done = await returns.createReturn(invoice: invoice, plan: plan, reason: 'اختبار مرتجع بالقرص', userName: 'اختبار التطبيق');
    // ignore: avoid_print
    print('RETURN LOCAL: id=${done.returnId} total=${done.total} strips=${done.strips}');

    final push2 = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH RETURN: pushed=${push2.pushed} conflicts=${push2.conflicts} failed=${push2.failed}');
    for (final row in await db.query('outbox')) {
      // ignore: avoid_print
      print('  OUTBOX ${row['entity']}/${row['status']} err=${row['last_error'] ?? row['error'] ?? ''} payload=${(row['payload'] ?? '').toString()}');
    }

    final afterReturn = await stockOf();
    // ignore: avoid_print
    print('STOCK: afterSale=$afterSale afterReturn=$afterReturn diff=${afterReturn - afterSale}');
    expect((afterReturn - afterSale - 0.2).abs() < 0.001, isTrue,
        reason: '٢ قرص لازم يرجعوا ٠.٢ شريط');

    await db.close();
  });
}
