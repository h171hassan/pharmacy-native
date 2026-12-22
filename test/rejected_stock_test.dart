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
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// فاتورة مرفوضة = مش بيع، ورصيد السيرفر لازم يوصل للكاش، ونموذج الفاتورة كامل.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  Future<int> seedProduct({double strip = 100, int perBox = 3, int qty = 10}) async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(
        Product(name: 'صنف', priceStrip: strip, unitsPerBox: perBox, unitsPerStrip: 10, unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: qty));
    return id;
  }

  group('فاتورة مرفوضة', () {
    test('بتخرج من الوردية والتقارير والدرج، والكمية بترجع للمخزون', () async {
      await seedProduct(qty: 10);
      final sale = await SaleRepository(db: db).createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'cash',
        paid: 200,
      );
      // قبل الرفض: البيع محسوب.
      expect(await ShiftRepository(db: db).cashSalesSince('2000-01-01T00:00:00'), 200);
      expect((await db.query('batches')).first['qty_strips'], 8);

      await SaleRepository(db: db).markRejected(sale.saleId, reason: 'صنف غير موجود');

      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect(row['status'], 'rejected');
      expect(await ShiftRepository(db: db).cashSalesSince('2000-01-01T00:00:00'), 0,
          reason: 'الفاتورة المرفوضة مش بيع');
      expect((await db.query('batches')).first['qty_strips'], 10, reason: 'الكمية رجعت');
      expect(await SaleRepository(db: db).todaySales(), isEmpty);
      final outbox = (await db.query('outbox', where: "entity = 'sale'")).first;
      expect(outbox['status'], 'failed');
      expect(outbox['last_error'], 'صنف غير موجود');
    });

    test('«احذف البند» بيشيل الفاتورة المرفوضة من الجهاز', () async {
      await seedProduct();
      final sale = await SaleRepository(db: db).createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
        paymentMethod: 'cash',
        paid: 100,
      );
      await SaleRepository(db: db).markRejected(sale.saleId);
      await SaleRepository(db: db).deleteRejected(sale.saleId);
      expect(await db.query('sales'), isEmpty);
      expect(await db.query('sale_items'), isEmpty);
      expect(await db.query('outbox', where: "entity = 'sale'"), isEmpty);
    });

    test('«حاول تاني» بعد ما السيرفر بقى يقبل → الفاتورة ترجع محسوبة', () async {
      await seedProduct(qty: 10);
      final repo = SaleRepository(db: db);
      final sale = await repo.createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
        paymentMethod: 'cash',
        paid: 100,
      );
      await repo.markRejected(sale.saleId, reason: 'صنف غير موجود');
      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async => http.Response(
            jsonEncode({'ok': true, 'id': 12, 'code': 'TT03-000200', 'total': 100}), 200,
            headers: {'content-type': 'application/json'})),
      );
      final ok = await repo.retryRejected(sale.saleId, api: client);
      expect(ok, isTrue);
      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect(row['status'], 'completed');
      expect(row['invoice_no'], 'TT03-000200');
      expect(await ShiftRepository(db: db).cashSalesSince('2000-01-01T00:00:00'), 100);
      // الخصم اتعمل مرة واحدة: ١٠ − ١ = ٩ (الرفض رجّعها ١٠، والإعادة خصمتها تاني).
      expect((await db.query('batches')).first['qty_strips'], 9);
    });
  });

  group('رصيد السيرفر في الكاش', () {
    test('السحب بيكتب stock_strips/stock_boxes والكاشير بيقرا منهم', () async {
      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/products') {
            return http.Response(
                jsonEncode({
                  'ok': true,
                  'rows': [
                    {
                      'id': 9001,
                      'name': 'صنف من السيرفر',
                      'price_strip': 1.65,
                      'price_box': 47.75,
                      'units_per_box': 3,
                      'stock_strips': 25,
                      'stock_boxes': 8.33,
                      'stock_all_strips': 25,
                    }
                  ],
                }),
                200,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true}), 200,
              headers: {'content-type': 'application/json'});
        }),
      );
      await CatalogSync(api: client, db: db).pullAll();

      final row = (await db.query('products')).first;
      expect((row['stock_strips'] as num).toDouble(), 25);
      expect((row['stock_boxes'] as num).toDouble(), 8.33);

      final repo = ProductRepository(db: db);
      final list = await repo.list();
      expect(list.first.sellable, 25, reason: 'مفيش تشغيلات محلية → بنقرا رصيد السيرفر');
    });

    test('الصنف اللي اتشال من الكتالوج بيتعلّم إنه مش على السيرفر', () async {
      final repo = ProductRepository(db: db);
      final staleId = await repo.saveProduct(Product(name: 'اختبار تكامل التطبيق', priceStrip: 12.5));
      await db.update('products', {'server_id': 777}, where: 'id = ?', whereArgs: [staleId]);

      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/products') {
            return http.Response(
                jsonEncode({
                  'ok': true,
                  'rows': [
                    {'id': 9001, 'name': 'صنف جديد', 'price_strip': 2, 'units_per_box': 1}
                  ],
                }),
                200,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true}), 200,
              headers: {'content-type': 'application/json'});
        }),
      );
      await CatalogSync(api: client, db: db).pullAll();

      expect(await repo.serverState(staleId), 'removed');
      final fresh = (await db.query('products', where: 'server_id = ?', whereArgs: [9001])).first;
      expect(await repo.serverState((fresh['id'] as num).toInt()), 'on');
    });
  });

  group('رصيد السيرفر والتحقق من المتاح', () {
    test('صنف على السيرفر 25 شريط بدون تشغيلات محلية → البيع ينجح', () async {
      final repo = ProductRepository(db: db);
      final id = await repo.saveProduct(Product(name: 'صنف سيرفر', priceStrip: 10, unitsPerBox: 3));
      await db.update('products', {'stock_strips': 25, 'stock_boxes': 8.33, 'server_id': 900},
          where: 'id = ?', whereArgs: [id]);

      final sale = await SaleRepository(db: db).createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف سيرفر', unitPrice: 10, qty: 3)),
        paymentMethod: 'cash',
        paid: 30,
      );
      expect(sale.ok, isTrue, reason: 'مفيش تشغيلات محلية لكن السيرفر عنده 25 شريط');
      expect(sale.saleId, greaterThan(0));
    });

    test('رسالة النقص بتعرض نفس رقم الكارت + اسم الوحدة', () async {
      final repo = ProductRepository(db: db);
      final id = await repo.saveProduct(
          Product(name: 'صنف سيرفر', priceStrip: 10, unitsPerBox: 3, unitsPerStrip: 10, unitKind: 'tablet'));
      await db.update('products', {'stock_strips': 4, 'server_id': 901}, where: 'id = ?', whereArgs: [id]);

      // الطلب: ٢ علبة = ٦ شرائط، المتاح على السيرفر ٤ شرائط.
      try {
        await SaleRepository(db: db).createSale(
          Cart().add(const CartLine(
              productId: 1,
              name: 'صنف سيرفر',
              unitPrice: 30,
              qty: 2,
              unit: SellUnit.box,
              unitsPerBox: 3,
              unitsPerStrip: 10,
              unitLabel: 'قرص')),
          paymentMethod: 'cash',
          paid: 60,
        );
        fail('لازم ترفض: المتاح ٤ شرائط والطلب ٦');
      } on SaleException catch (e) {
        final message = e.message;
        expect(message.contains('1 علبة + 1 شريط'), isTrue,
            reason: 'نفس شكل رقم الكارت (٤ شرائط = ١ علبة + ١ شريط): $message');
        expect(message.contains('2 علبة'), isTrue, reason: 'الطلب بالوحدة: $message');
      }
    });
  });

  group('نموذج الفاتورة', () {
    test('الترويسة والبنود والضريبة والتقريب والدفع المقسّم', () {
      final data = ReceiptData(
        pharmacyName: 'صيدلية النور',
        pharmacyCode: 'TT03',
        branchName: 'فرع المعادي',
        phone: '0100 123 4567',
        invoiceNo: 'TT03-000123',
        dateTime: DateTime(2026, 12, 23, 22, 15),
        cashierName: 'حسن',
        customerName: 'أحمد محمود',
        paymentMethod: 'split',
        lines: const [
          ReceiptLine(name: 'بانادول', qty: 2, unitPrice: 16.5, total: 33, unitLabel: 'شريط'),
        ],
        discount: 12.25,
        taxAmount: 4.66,
        taxIncluded: true,
        rounding: 0.05,
        total: 135.45,
        paid: 140,
        change: 4.55,
        paidParts: const {'cash': 100, 'card': 40},
      );
      final text = formatText(data, width: 42);
      for (final expected in [
        'صيدلية النور',
        'TT03',
        'فرع المعادي',
        '0100 123 4567',
        'TT03-000123',
        '2026-12-23 22:15',
        'حسن',
        'أحمد محمود',
        '2 شريط × بانادول',
        '16.50',
        '33.00',
        '12.25',
        'الضريبة (داخل السعر)',
        '4.66',
        '0.05',
        '135.45',
        '140.00',
        '4.55',
        '100.00',
        '40.00',
      ]) {
        expect(text.contains(expected), isTrue, reason: 'الفاتورة لازم تحتوي «$expected»');
      }
    });
  });
}
