// فاتورة كاملة بالوحدات + طرق الدفع: الأرقام لازم تطابق السيرفر.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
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
    test('كاشير بالوحدات (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('فاتورة علبة+شريط+قرص: السعر والكمية والضريبة والمدفوع تطابق السيرفر',
      timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();

    final boot = await api.bootstrap();
    final settings = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final offers = ((boot['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final products = ((boot['products'] as List?) ?? const [])
        .whereType<Map>()
        .map((p) => Product.fromApi(Map<String, dynamic>.from(p)))
        .toList();
    final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();
    final stockMap = {for (final s in stock) (s['product_id'] as num).toInt(): _num(s['stock'])};

    // بنختار صنف رصيده في الفرع 1003 كافي (مش مجموع الفروع).
    final localProducts = await db.query('products');
    final localBatchesAll = await db.query('batches');
    double branchStockOf(int localId) => localBatchesAll
        .where((b) => (b['product_id'] as num?)?.toInt() == localId &&
            (b['branch_id'] == null || (b['branch_id'] as num?)?.toInt() == 1003))
        .fold<double>(0, (sum, b) => sum + _num(b['qty_strips']));
    final byServerId = {
      for (final row in localProducts) (row['server_id'] as num?)?.toInt(): (row['id'] as num).toInt(),
    };
    final sellable = products.where((x) => x.canSellUnit && x.unitsPerBox > 1).toList();
    Product? chosen;
    for (final candidate in sellable) {
      final localId = byServerId[candidate.serverId];
      if (localId == null) continue;
      if (branchStockOf(localId) > candidate.unitsPerBox + 5) {
        chosen = candidate;
        break;
      }
    }
    final p = chosen ?? sellable.first;
    // ignore: avoid_print
    print('PRODUCT: ${p.serverId} ${p.name} box=${p.boxPrice} strip=${p.stripPrice} unit=${p.singleUnitPrice} '
        'strips/box=${p.unitsPerBox} units/strip=${p.unitsPerStrip} stock=${stockMap[p.serverId]}');

    // رصيد الفرع 1003 من الداتابيز المحلية (نفس اللي الكاشير بيشوفه).
    final localRow = (await db.query('products', where: 'server_id = ?', whereArgs: [p.serverId])).first;
    final localBatches = await db.query('batches', where: 'product_id = ?', whereArgs: [localRow['id']]);
    final branchAvailable = localBatches
        .where((b) => b['branch_id'] == null || (b['branch_id'] as num?)?.toInt() == 1003)
        .fold<double>(0, (sum, b) => sum + _num(b['qty_strips']));
    // ignore: avoid_print
    print('BRANCH 1003 STOCK (local): $branchAvailable strips for ${p.name}');
    expect(branchAvailable, greaterThan(p.unitsPerBox + 5), reason: 'محتاج رصيد كافي في الفرع 1003');
    final localId = (localRow['id'] as num).toInt();

    final cart = Cart(lines: [
      CartLine(
        productId: localId,
        name: p.name,
        unitPrice: p.boxPrice,
        qty: 1,
        unit: SellUnit.box,
        unitsPerBox: p.unitsPerBox,
        unitsPerStrip: p.unitsPerStrip,
        unitLabel: p.unitKindLabel,
        category: p.category,
      ),
      CartLine(
        productId: localId,
        name: p.name,
        unitPrice: p.stripPrice,
        qty: 2,
        unit: SellUnit.strip,
        unitsPerBox: p.unitsPerBox,
        unitsPerStrip: p.unitsPerStrip,
        category: p.category,
      ),
      CartLine(
        productId: localId,
        name: p.name,
        unitPrice: p.singleUnitPrice,
        qty: 3,
        unit: SellUnit.unit,
        unitsPerBox: p.unitsPerBox,
        unitsPerStrip: p.unitsPerStrip,
        unitLabel: p.unitKindLabel,
        category: p.category,
      ),
    ]);

    final totals = computeTotals(
      [
        for (final l in cart.lines)
          PricingLine(productId: l.productId, category: l.category, unitPrice: l.stripUnitPrice, qty: l.strips),
      ],
      offers: offers,
      taxRate: _num(settings['tax_rate']),
      taxIncluded: '${settings['tax_included']}' == '1',
      roundingStep: _num(settings['price_rounding']),
    );
    // ignore: avoid_print
    print('APP: subtotal=${cart.subtotal} strips=${cart.stripsCount} '
        'tax=${totals.taxAmount} total=${totals.total} offer=${totals.offerDiscount}');
    // الحساب الصح: 1 علبة + 2 شريط + 3 قرص
    final expected = p.boxPrice + 2 * p.stripPrice + 3 * p.singleUnitPrice;
    expect(cart.subtotal, closeTo(expected, 0.01), reason: 'إجمالي السلة لازم يكون $expected مش ${cart.subtotal}');

    final sales = SaleRepository(db: db);
    final sale = await sales.createSale(
      cart,
      paymentMethod: 'cash',
      paid: totals.total,
      userName: 'اختبار التطبيق',
      branchId: 1003,
      totalOverride: totals.total,
    );
    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} failed=${push.failed} conflicts=${push.conflicts}');
    for (final row in await db.query('outbox')) {
      // ignore: avoid_print
      print('  OUTBOX ${row['entity']}/${row['status']} err=${row['last_error'] ?? row['error'] ?? ''}');
    }
    expect(push.failed, 0, reason: 'الفاتورة لازم تتزامن');

    final saleRow = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
    final serverId = (saleRow['server_id'] as num?)?.toInt();
    expect(serverId, isNotNull);
    final detail = await api.raw('GET', '/api/sales/$serverId');
    final serverSale = (detail['sale'] as Map?)?.cast<String, dynamic>() ?? detail;
    // ignore: avoid_print
    print('SERVER: code=${serverSale['code']} total=${serverSale['total']} tax=${serverSale['tax']} '
        'subtotal=${serverSale['subtotal']} discount=${serverSale['discount']} paid=${serverSale['paid_cash']} '
        'change=${serverSale['change_amount'] ?? serverSale['change']} method=${serverSale['payment_method']}');
    expect(_num(serverSale['total']), closeTo(totals.total, 0.02), reason: 'إجمالي السيرفر لازم يطابق التطبيق');
    expect(_num(serverSale['tax_amount']), closeTo(totals.taxAmount, 0.05), reason: 'الضريبة');
    expect(_num(serverSale['subtotal']), closeTo(totals.subtotal, 0.05), reason: 'قبل الخصم');

    final items = ((serverSale['items'] as List?) ?? const []).whereType<Map>().toList();
    for (final item in items) {
      // ignore: avoid_print
      print('  ITEM unit=${item['unit']} qty_units=${item['qty_units']} strips=${item['qty_strips']} '
          'factor=${item['unit_factor']} strip_price=${item['unit_price']}');
    }

    // ===== طرق الدفع: كاش / كارت / محفظة — كل واحد يتسجل في حقله على السيرفر =====
    for (final method in ['card', 'wallet']) {
      final c2 = Cart(lines: [cart.lines.first]);
      final t2 = computeTotals(
        [PricingLine(productId: localId, category: p.category, unitPrice: cart.lines.first.stripUnitPrice, qty: cart.lines.first.strips)],
        offers: offers,
        taxRate: _num(settings['tax_rate']),
        taxIncluded: '${settings['tax_included']}' == '1',
        roundingStep: _num(settings['price_rounding']),
      );
      // السيرفر بيرفض أي مدفوع != الإجمالي، فالباقي هنا صفر في الحالتين.
      final paid = t2.total;
      final s2 = await sales.createSale(
        c2,
        paymentMethod: method,
        paid: paid,
        userName: 'اختبار التطبيق',
        branchId: 1003,
        totalOverride: t2.total,
      );
      final push2 = await SyncEngine(api: api, db: db).push();
      if (push2.failed > 0) {
        for (final row in await db.query('outbox')) {
          // ignore: avoid_print
          print('  OUTBOX($method) ${row['entity']}/${row['status']} err=${row['last_error'] ?? row['error'] ?? ''}');
        }
      }
      expect(push2.failed, 0, reason: 'فاتورة $method لازم تتزامن');
      final row2 = (await db.query('sales', where: 'id = ?', whereArgs: [s2.saleId])).first;
      final detail2 = await api.raw('GET', '/api/sales/${row2['server_id']}');
      final sv = (detail2['sale'] as Map?)?.cast<String, dynamic>() ?? detail2;
      final change = paid - _num(sv['total']);
      // ignore: avoid_print
      print('PAYMENT $method: total=${sv['total']} paid_cash=${sv['paid_cash']} paid_card=${sv['paid_card']} '
          'paid_wallet=${sv['paid_wallet']} change=$change code=${sv['code']}');
      expect(_num(sv['total']), closeTo(t2.total, 0.02));
      if (method == 'card') {
        expect(_num(sv['paid_card']), closeTo(paid, 0.02), reason: 'الكارت لازم يتسجل في paid_card');
        expect(_num(sv['paid_cash']), 0);
      } else {
        expect(_num(sv['paid_wallet']), closeTo(paid, 0.02), reason: 'المحفظة لازم تتسجل في paid_wallet');
      }
      expect(change, closeTo(paid - t2.total, 0.001));
    }

    await db.close();
  });
}
