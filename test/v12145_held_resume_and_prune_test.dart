import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_cursor.dart';

/// v1.21.45 — فاتورتين من نفس الجذر:
/// 1) الفاتورة المعلّقة الجاية من السيرفر (اتعلّقت على جهاز تاني) مالهاش
///    cart_json، فكان «استكمال» بيفتح سلة فاضية والفاتورة ما بتتفتحش.
/// 2) الصنف اللي مش في الكتالوج الكامل كان بيتعلّم on_server=0 بس، فالصنف
///    يفضل ظاهر برصيده في الكاشير ويطلع «الصنف مش على السيرفر» عند البيع.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  group('استكمال فاتورة معلّقة جاية من السيرفر', () {
    /// فاتورة معلّقة زي ما `sales_sync._upsertSale` بيكتبها: من غير cart_json،
    /// بس بسطور في sale_items.
    Future<int> serverHeld() async {
      final pid = await db.insert('products', {
        'name': 'أدول 500',
        'price_strip': 10,
        'units_per_box': 20,
        'tablets_per_strip': 10,
        'is_active': 1,
        'on_server': 1,
        'server_id': 41,
      });
      final saleId = await db.insert('sales', {
        'server_id': 77,
        'invoice_no': 'DR-000077',
        'status': 'held',
        'subtotal': 430,
        'total': 430,
        'discount': 5,
        'user_name': 'كاشير',
        'created_at': '2026-12-30T18:00:00.000',
      });
      // ٣ شرائط + ٢ علب من نفس الصنف.
      await db.insert('sale_items', {
        'sale_id': saleId,
        'server_id': 900,
        'product_id': pid,
        'product_name': 'أدول 500',
        'qty_strips': 3,
        'unit': 'strip',
        'unit_factor': 1,
        'qty': 3,
        'price': 10,
        'discount': 0,
        'total': 30,
      });
      await db.insert('sale_items', {
        'sale_id': saleId,
        'server_id': 901,
        'product_id': pid,
        'product_name': 'أدول 500',
        'qty_strips': 40,
        'unit': 'box',
        'unit_factor': 20,
        'qty': 2,
        'price': 10,
        'discount': 0,
        'total': 400,
      });
      return saleId;
    }

    test('المعلّقة من غير cart_json كانت بتفتح سلة فاضية — دلوقتي بتتبني من سطورها', () async {
      final sales = SaleRepository(db: db);
      await serverHeld();
      final held = (await sales.heldSales()).single;

      // المسار القديم: cartFromHeld بيرجّع سلة فاضية (مفيش cart_json) —
      // ده اللي كان بيخلي «استكمال» ما بيفتحش حاجة.
      final old = sales.cartFromHeld(held);
      expect(old == null || old.isEmpty, isTrue,
          reason: 'المعلّقة الجاية من السيرفر مالهاش cart_json');

      final cart = await sales.cartForHeld(held);
      expect(cart, isNotNull);
      expect(cart!.lines.length, 2);

      final strip = cart.lines.firstWhere((l) => l.unit == SellUnit.strip);
      expect(strip.qty, 3);
      expect(strip.unitPrice, 10);
      expect(strip.total, 30);

      final box = cart.lines.firstWhere((l) => l.unit == SellUnit.box);
      expect(box.qty, 2);
      expect(box.unitPrice, 200, reason: 'سعر العلبة = سعر الشريط × ٢٠');
      expect(box.strips, 40);
      expect(box.total, 400);
      expect(box.name, 'أدول 500');
      expect(cart.total, 430, reason: 'إجمالي السيرفر نفسه — الخصم مايتحسبش مرتين');
    });

    test('المعلّقة المحلية (عندها cart_json) بتفضل زي ما هي', () async {
      final sales = SaleRepository(db: db);
      const line = CartLine(
        productId: 5,
        name: 'أموكسيسيلين',
        unitPrice: 5,
        qty: 10,
        unit: SellUnit.unit,
        unitsPerBox: 20,
        unitsPerStrip: 10,
        unitLabel: 'قرص',
      );
      final id = await sales.holdSale(const Cart().add(line));
      final held = (await sales.heldSales()).firstWhere((r) => (r['id'] as num).toInt() == id);
      final cart = await sales.cartForHeld(held);
      expect(cart!.lines.single.unit, SellUnit.unit);
      expect(cart.lines.single.qty, 10);
      expect(cart.lines.single.strips, 1);
    });

    test('بعد الحفظ المعلّقة بتتقفل والإلغاء بيتبعت للسيرفر', () async {
      final sales = SaleRepository(db: db);
      final saleId = await serverHeld();

      await sales.closeHeldAfterResume(saleId);

      final row = (await db.query('sales', where: 'id = ?', whereArgs: [saleId])).single;
      expect(row['status'], 'cancelled', reason: 'ما تفضلش معلّقة للأبد في القايمة');
      final out = await db.query('outbox', where: "entity = 'sale_cancel'");
      expect(out.length, 1);
      final payload = jsonDecode(out.single['payload'] as String) as Map;
      expect(payload['sale_id'], 77, reason: 'الإلغاء على السيرفر بالـ id بتاعه');
    });

    test('حذف معلّقة جاية من السيرفر بيبعت إلغاء للسيرفر (مش محلي بس)', () async {
      final sales = SaleRepository(db: db);
      final saleId = await serverHeld();

      await sales.cancelHeld(saleId);

      final row = (await db.query('sales', where: 'id = ?', whereArgs: [saleId])).single;
      expect(row['status'], 'cancelled');
      final out = await db.query('outbox', where: "entity = 'sale_cancel'");
      expect(out.length, 1, reason: 'من غير كده السحب بيرجّعها معلّقة تاني');
      expect((jsonDecode(out.single['payload'] as String) as Map)['sale_id'], 77);
    });

    test('معلّقة محلية (من غير server_id) بتتقفل من غير إلغاء على السيرفر', () async {
      final sales = SaleRepository(db: db);
      final id = await sales.holdSale(const Cart().add(CartLine(
        productId: 1,
        name: 'صنف',
        unitPrice: 10,
        qty: 1,
      )));
      await sales.closeHeldAfterResume(id);
      final row = (await db.query('sales', where: 'id = ?', whereArgs: [id])).single;
      expect(row['status'], 'cancelled');
      expect((await db.query('outbox', where: "entity = 'sale_cancel'")).length, 0);
    });
  });

  group('الصنف اللي مش في الكتالوج الكامل', () {
    test('السيرفر أكّد إن الصنف مش موجود → بيتشال محليًا ومؤشر السحب يتصفّر', () async {
      final repo = ProductRepository(db: db);
      final id = await repo.saveProduct(Product(name: 'صنف شبح', priceStrip: 10));
      await db.update('products', {'server_id': 9, 'is_active': 1, 'on_server': 1},
          where: 'id = ?', whereArgs: [id]);
      await SyncCursor.save(db, 'products', '2026-12-30T20:00:00Z', tenant: 'tt03');

      await repo.hideLocally(id);

      final row = (await db.query('products', where: 'id = ?', whereArgs: [id])).single;
      expect(row['is_active'], 0);
      expect(row['on_server'], 0);
      expect((await repo.list()).map((r) => r.product.id), isNot(contains(id)));
    });

    test('سحب كامل من غير الصنف → بيتعلّم غير مفعّل ويختفي من الكاشير', () async {
      final repo = ProductRepository(db: db);
      final gone = await repo.saveProduct(Product(name: 'صنف قديم', priceStrip: 10));
      await db.update('products', {'server_id': 2, 'is_active': 1, 'on_server': 1},
          where: 'id = ?', whereArgs: [gone]);
      await db.delete('outbox', where: "entity = 'product'");
      // مفيش cursor → سحب كامل، فالمقارنة بالكتالوج كله بتشتغل.
      final api = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev-1',
        tenantSlug: 'tt03',
        httpClient: MockClient((req) async {
          final body = req.url.path == '/api/products'
              ? {
                  'ok': true,
                  'rows': [
                    {'id': 1, 'name': 'صنف موجود', 'price_strip': 10, 'stock_strips': 3, 'active': 1}
                  ],
                  'deleted_ids': <int>[],
                  'server_time': '2026-12-30T20:30:00Z',
                }
              : {'ok': true, 'rows': <dynamic>[], 'server_time': '2026-12-30T20:30:00Z'};
          return http.Response(jsonEncode(body), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );

      await CatalogSync(api: api, db: db).pullAll();

      final row = (await db.query('products', where: 'id = ?', whereArgs: [gone])).single;
      expect(row['on_server'], 0);
      expect(row['is_active'], 0, reason: 'مايفضلش ظاهر برصيده ومستحيل يتباع');
      expect((await repo.list()).map((r) => r.product.id), isNot(contains(gone)));
      // السطر لسه موجود (تاريخ الفواتير) — مش اتمسح.
      expect(row['name'], 'صنف قديم');
    });
  });
}
