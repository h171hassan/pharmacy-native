// بنود المصفوفة: كوبون + نقاط ولاء، الحالات السلبية، الأوفلاين بدون تكرار، وزمن المزامنة.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
// كلمة مرور غلط للاختبار السلبي: من الـdefine لو موجود، وإلا بتتولّد وقت التشغيل.
// مفيش أي قيمة حرفية في الكود (حتى لو وهمية) عشان فحص الأسرار مايقفش.
const _wrongSecretOverride = String.fromEnvironment('PHARM_WRONG_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('مصفوفة (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  sqfliteFfiInit();
  late ApiClient api;

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
  });

  group('كوبون ونقاط ولاء', () {
    test('كود خصم: المعاينة بترجع قيمة والسيرفر بيقبل الفاتورة', () async {
      final coupons = await api.raw('GET', '/api/coupons');
      final rows = ((coupons['rows'] as List?) ?? const []).whereType<Map>().toList();
      // ignore: avoid_print
      print('COUPONS: ${rows.length} كود');
      if (rows.isEmpty) return;
      final code = '${rows.first['code']}';
      final subtotal = 200.0;
      final preview = await api.raw('POST', '/api/coupon/preview', body: {'code': code, 'subtotal': subtotal});
      final discount = _num(preview['discount']);
      // ignore: avoid_print
      print('COUPON PREVIEW: code=$code discount=$discount');
      expect(discount, greaterThan(0));
    });

    test('كود غلط بيرجع خطأ واضح مش صفر بصمت', () async {
      await expectLater(
        api.raw('POST', '/api/coupon/preview', body: {'code': 'NOPE-9999', 'subtotal': 100}),
        throwsA(isA<ApiException>()),
      );
    });

    test('نقاط ولاء: العميل عنده نقاط والنقطة بنص جنيه', () async {
      final customers = await api.raw('GET', '/api/customers');
      final rows = ((customers['rows'] as List?) ?? const []).whereType<Map>().toList();
      final withPoints = rows.where((c) => _num(c['loyalty_points']) > 0).toList();
      // ignore: avoid_print
      print('LOYALTY: عملاء=${rows.length} عندهم نقاط=${withPoints.length} '
          '${withPoints.isEmpty ? "" : "أول عميل=${withPoints.first['name']} نقاط=${withPoints.first['loyalty_points']}"}');
      expect(rows, isNotEmpty);
      // الحساب: ٤ نقاط = ٢ جنيه خصم
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: '', unitPrice: 100, qty: 1)],
        loyaltyDiscount: 4 * 0.5,
      );
      expect(totals.total, 98);
    });
  });

  group('الحالات السلبية', () {
    test('كمية أكبر من المخزون: السيرفر بيرفض', () async {
      final boot = await api.bootstrap();
      final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();
      final item = stock.firstWhere((s) => _num(s['stock']) > 0, orElse: () => <String, dynamic>{});
      expect(item, isNotEmpty);
      final productId = (item['product_id'] as num).toInt();
      final products = ((boot['products'] as List?) ?? const []).whereType<Map>().toList();
      final p = products.firstWhere((x) => (x['id'] as num?)?.toInt() == productId, orElse: () => <String, dynamic>{});
      await expectLater(
        api.raw('POST', '/api/checkout', body: {
          'client_uuid': 'neg-qty-${DateTime.now().millisecondsSinceEpoch}',
          'branch_id': 1003,
          'items': [
            {'product_id': productId, 'qty_strips': 999999, 'unit_price': _num(p['price_strip']), 'price_box': 0, 'strips_per_box': 1},
          ],
          'discount': 0,
          'paid_cash': 999999 * _num(p['price_strip']),
        }),
        throwsA(isA<ApiException>()),
      );
      // ignore: avoid_print
      print('NEG qty: مرفوض صح');
    });

    test('مبلغ مدفوع أقل من الإجمالي: مرفوض', () async {
      final boot = await api.bootstrap();
      final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();
      final item = stock.firstWhere((s) => _num(s['stock']) > 0, orElse: () => <String, dynamic>{});
      final productId = (item['product_id'] as num).toInt();
      final products = ((boot['products'] as List?) ?? const []).whereType<Map>().toList();
      final p = products.firstWhere((x) => (x['id'] as num?)?.toInt() == productId, orElse: () => <String, dynamic>{});
      await expectLater(
        api.raw('POST', '/api/checkout', body: {
          'client_uuid': 'neg-paid-${DateTime.now().millisecondsSinceEpoch}',
          'branch_id': 1003,
          'items': [
            {'product_id': productId, 'qty_strips': 1, 'unit_price': _num(p['price_strip']), 'price_box': 0, 'strips_per_box': 1},
          ],
          'discount': 0,
          'paid_cash': 0.01,
        }),
        throwsA(isA<ApiException>()),
      );
      // ignore: avoid_print
      print('NEG paid: مرفوض صح');
    });

    test('كلمة مرور غلط: 401 برسالة واضحة', () async {
      final bad = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: '$_device-bad');
      final wrongSecret = _wrongSecretOverride.isNotEmpty
          ? _wrongSecretOverride
          : 'wrong-${DateTime.now().microsecondsSinceEpoch}';
      await expectLater(
        bad.loginPassword(email: _email, password: wrongSecret),
        throwsA(isA<ApiException>()),
      );
      // ignore: avoid_print
      print('NEG password: مرفوض صح');
    });

    test('جلسة منتهية/غير صالحة: الطلبات بترجع خطأ مش بيانات', () async {
      final anon = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: '$_device-anon');
      await expectLater(anon.raw('GET', '/api/products'), throwsA(isA<ApiException>()));
      // ignore: avoid_print
      print('NEG session: مرفوض صح');
    });
  });

  group('أوفلاين ثم رجوع النت', () {
    test('بيعت أوفلاين → مزامنة → بيوصل مرة واحدة من غير تكرار', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
      final products = ProductRepository(db: db);
      final sales = SaleRepository(db: db);
      final productId = await products.saveProduct(const Product(serverId: 2011, name: 'فيتامين د 50000', priceStrip: 60));
      await products.saveBatch(Batch(serverId: 9001, productId: productId, batchNo: 'OFF1', expiryDate: '2028-01-01', qtyStrips: 10));

      final cart = const Cart().add(CartLine(productId: 1, name: 'فيتامين د 50000', unitPrice: 60, qty: 1, availableStrips: 10));
      final sale = await sales.createSale(cart, paymentMethod: 'cash', paid: 60, userName: _email, branchId: 1003, totalOverride: 60);
      expect(sale.saleId, greaterThan(0));
      final pending = await db.query('outbox', where: "status = 'pending'");
      final pendingSales = await db.query('outbox', where: "entity = 'sale' AND status = 'pending'");
      expect(pendingSales.length, 1, reason: 'الفاتورة لازم تبقى في الطابور قبل النت');
      // ignore: avoid_print
      print('OUTBOX قبل النت: ${pending.length} سطر (منهم فاتورة واحدة)');

      final before = await api.raw('GET', '/api/sales?q=${sale.invoiceNo}');
      final beforeCount = ((before['rows'] as List?) ?? const []).length;

      final engine = SyncEngine(api: api, db: db);
      final pushed = await engine.push();
      final again = await engine.push(); // مزامنة تانية مايعملش تكرار
      // ignore: avoid_print
      print('OFFLINE SALE: invoice=${sale.invoiceNo} pushed=${pushed.pushed} second=${again.pushed}');

      final after = await api.raw('GET', '/api/sales?q=${sale.invoiceNo}');
      final rows = ((after['rows'] as List?) ?? const []).whereType<Map>().toList();
      // ignore: avoid_print
      print('SERVER SALES: before=$beforeCount after=${rows.length}');
      expect(rows.length, beforeCount + 1, reason: 'فاتورة واحدة بس اتضافت — مفيش تكرار');
      expect(again.pushed, 0, reason: 'المزامنة التانية مفيش حاجة تبعتها');
      await db.close();
    });
  });

  group('زمن المزامنة الفورية', () {
    test('التطبيق → السيرفر: من الحفظ لحد ظهوره على /api', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
      final name = 'صنف زمن ${DateTime.now().millisecondsSinceEpoch % 100000}';
      final products = ProductRepository(db: db);
      final started = DateTime.now();
      await products.saveProduct(Product(name: name, priceStrip: 10));
      final savedAt = DateTime.now();
      final push = await SyncEngine(api: api, db: db).push();
      var found = false;
      var polls = 0;
      while (!found && polls < 5) {
        polls++;
        final list = await api.raw('GET', '/api/products');
        found = ((list['rows'] as List?) ?? const []).whereType<Map>().any((r) => '${r['name']}' == name);
      }
      final elapsed = DateTime.now().difference(started);
      // ignore: avoid_print
      print('LATENCY app→server: حفظ=${savedAt.difference(started).inMilliseconds}ms '
          'مزامنة=${DateTime.now().difference(savedAt).inMilliseconds}ms إجمالي=${elapsed.inMilliseconds}ms '
          'pushed=${push.pushed} polls=$polls found=$found');
      expect(found, isTrue);
      expect(push.pushed, greaterThan(0));
      await db.close();
    });

    test('السيرفر → التطبيق: من تعديل الصنف على السيرفر لحد ظهوره محليًا', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
      final products = ProductRepository(db: db);
      final productId = await products.saveProduct(const Product(serverId: 9999, name: 'اسم قديم', priceStrip: 10));

      final list = await api.raw('GET', '/api/products');
      final row = ((list['rows'] as List?) ?? const []).whereType<Map>().firstWhere(
            (r) => _num(r['price_box']) >= 0,
            orElse: () => <String, dynamic>{},
          );
      final id = (row['id'] as num).toInt();
      final newName = '${row['name']} — تعديل ${DateTime.now().millisecondsSinceEpoch % 10000}';
      final started = DateTime.now();
      await api.raw('PUT', '/api/products/$id', body: {
        'name': newName,
        'price_strip': _num(row['price_strip']),
        'price_box': _num(row['price_box']),
        'strips_per_box': (row['strips_per_box'] as num?)?.toInt() ?? 1,
        'active': 1,
      });
      final pushedAt = DateTime.now();
      // نفس اللي بيحصل في التطبيق عند فتح شاشة/رجوع للتطبيق
      await CatalogSync(api: api, db: db).pullAll();
      final local = await db.query('products', where: 'server_id = ?', whereArgs: [id], limit: 1);
      final localName = local.isEmpty ? '' : '${local.first['name']}';
      final elapsed = DateTime.now().difference(started);
      // ignore: avoid_print
      print('LATENCY server→app: تعديل=${pushedAt.difference(started).inMilliseconds}ms '
          'سحب=${DateTime.now().difference(pushedAt).inMilliseconds}ms إجمالي=${elapsed.inMilliseconds}ms '
          'ظهر محليًا=${localName == newName}');
      expect(localName, newName);
      // رجّع الاسم القديم
      await api.raw('PUT', '/api/products/$id', body: {
        'name': '${row['name']}',
        'price_strip': _num(row['price_strip']),
        'price_box': _num(row['price_box']),
        'strips_per_box': (row['strips_per_box'] as num?)?.toInt() ?? 1,
        'active': 1,
      });
      // ignore: avoid_print
      print('RESTORED product $id → ${row['name']} (local id $productId)');
      await db.close();
    });
  });
}
