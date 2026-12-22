import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_models.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// مراجعة المسارات المالية الحرجة: بيع/مرتجع/خصم/تقريب/آجل + المزامنة.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  Future<int> seedProduct({double strip = 100, int perBox = 3, int qty = 30}) async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(
        Product(name: 'صنف', priceStrip: strip, unitsPerBox: perBox, unitsPerStrip: 10, unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: qty));
    return id;
  }

  group('البيع: التراجع والتحقق', () {
    test('نقص المخزون بيرجّع كل حاجة (مخزون، فاتورة، رقم فاتورة)', () async {
      final id = await seedProduct(qty: 3);
      final repo = SaleRepository(db: db);
      await expectLater(
        repo.createSale(
          const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 5)),
          paymentMethod: 'cash',
          paid: 500,
        ),
        throwsA(isA<SaleException>()),
      );
      final batches = await db.query('batches', where: 'product_id = ?', whereArgs: [id]);
      expect((batches.first['qty_strips'] as num).toDouble(), 3, reason: 'مفيش خصم نصفي');
      expect(await db.query('sales'), isEmpty);
      expect(await db.query('sale_items'), isEmpty);
      expect(await db.query('outbox', where: "entity = 'sale'"), isEmpty);

      // ورقم الفاتورة ما اتاكلش: أول فاتورة ناجحة = 000001
      final ok = await repo.createSale(
        const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'cash',
        paid: 200,
      );
      expect(ok.invoiceNo, 'PH-000001');
    });

    test('رسالة النقص فيها المتاح والمطلوب بالأرقام', () async {
      await seedProduct(qty: 3);
      try {
        await SaleRepository(db: db).createSale(
          const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 5)),
          paymentMethod: 'cash',
          paid: 500,
        );
        fail('لازم ترفض');
      } on SaleException catch (e) {
        expect(e.message, contains('المتاح 3 شريط'));
        expect(e.message, contains('وانت طالب 5'));
      }
    });

    test('نفس الفاتورة مرتين = رقمين مختلفين ومفيش تصادم', () async {
      await seedProduct(qty: 30);
      final repo = SaleRepository(db: db);
      final a = await repo.createSale(
          const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
          paymentMethod: 'cash',
          paid: 100);
      final b = await repo.createSale(
          const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
          paymentMethod: 'cash',
          paid: 100);
      expect(a.invoiceNo, isNot(b.invoiceNo));
      expect(b.invoiceNo, 'PH-000002');
    });
  });

  group('الدفع المقسّم والآجل', () {
    test('أجزاء الدفع بتتخزن مجموعها = الإجمالي', () async {
      await seedProduct(qty: 30);
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 1)],
        taxRate: 14,
        taxIncluded: true,
        roundingStep: 0.25,
      );
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
        paymentMethod: 'split',
        paid: 100,
        totals: totals,
        paidParts: {'cash': 30, 'card': 40, 'wallet': 30},
      );
      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      final sum = (row['paid_cash'] as num).toDouble() +
          (row['paid_card'] as num).toDouble() +
          (row['paid_wallet'] as num).toDouble() +
          (row['paid_credit'] as num).toDouble();
      expect(sum, (row['total'] as num).toDouble());
      expect((await ShiftRepository(db: db).cashSalesSince('2000-01-01T00:00:00')), 30);
    });

    test('فاتورة آجل اترفضت من السيرفر بترجّع رصيد العميل', () async {
      await seedProduct(qty: 30);
      final customerId = await PartyRepository(db: db)
          .saveCustomer(const Customer(name: 'عميل', phone: '0100'));
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'credit',
        paid: 0,
        customerId: customerId,
      );
      var rows = await db.query('customers', where: 'id = ?', whereArgs: [customerId]);
      expect((rows.first['balance'] as num).toDouble(), 200);

      // السيرفر بيرفض ب٤٠٠ دائم → الصف بيتعلم failed والرصيد يترجع
      var nextId = 900;
      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async {
          // الأصناف والتشغيلات بتنجح، والكاش أوت بس اللي بيرفض.
          if (req.url.path == '/api/checkout') {
            return http.Response(
                jsonEncode({'ok': false, 'error': 'العميل تعدى حد الائتمان'}), 400,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true, 'id': nextId++}), 200,
              headers: {'content-type': 'application/json'});
        }),
      );
      final report = await SyncEngine(api: client, db: db).push();
      expect(report.failed, greaterThanOrEqualTo(1));
      final outbox = await db.query('outbox', where: "entity = 'sale'");
      expect(outbox.first['status'], 'failed');
      expect(outbox.first['last_error'], contains('حد الائتمان'));
      rows = await db.query('customers', where: 'id = ?', whereArgs: [customerId]);
      expect((rows.first['balance'] as num).toDouble(), 0, reason: 'الرصيد رجع بعد الرفض');
      expect(sale.total, 200);
    });
  });

  group('المرتجع', () {
    test('مرتجعين جزئيين مش بيتعدوا المتبقي', () async {
      await seedProduct(qty: 30);
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 4)),
        paymentMethod: 'cash',
        paid: 400,
      );
      await db.update('sales', {'server_id': 5}, where: 'id = ?', whereArgs: [sale.saleId]);
      final returns = ReturnRepository(db: db);
      final invoice = (await returns.invoices()).first;

      var lines = await returns.returnableLines(sale.saleId);
      await returns.createReturn(invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'أ');
      lines = await returns.returnableLines(sale.saleId);
      expect(lines.first.remaining, 3);
      await returns.createReturn(invoice: invoice, plan: ReturnMath.plan({1: 3}, lines), reason: 'ب');
      lines = await returns.returnableLines(sale.saleId);
      expect(lines.first.remaining, 0);
      expect(ReturnMath.plan({1: 1}, lines).ok, isFalse);

      final refunds = await ShiftRepository(db: db).cashRefundsSince('2000-01-01T00:00:00');
      expect(refunds, 400);
    });
  });

  group('المرتجع المرفوض', () {
    test('مرتجع اترفض من السيرفر بيرجّع الكمية للمخزون زي ما كانت', () async {
      await seedProduct(qty: 10);
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'cash',
        paid: 200,
      );
      await db.update('sales', {'server_id': 5}, where: 'id = ?', whereArgs: [sale.saleId]);
      final returns = ReturnRepository(db: db);
      final invoice = (await returns.invoices()).first;
      final lines = await returns.returnableLines(sale.saleId);
      await returns.createReturn(invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'تجربة');

      var batch = (await db.query('batches')).first;
      expect((batch['qty_strips'] as num).toDouble(), 9, reason: '١٠ − ٢ + ١');

      // السيرفر بيرفض المرتجع ب٤٠٠ دائم
      var nextId = 800;
      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/return') {
            return http.Response(
                jsonEncode({'ok': false, 'error': 'الكمية أكبر من المتبقي'}), 400,
                headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': true, 'id': nextId++}), 200,
              headers: {'content-type': 'application/json'});
        }),
      );
      await SyncEngine(api: client, db: db).push();
      batch = (await db.query('batches')).first;
      expect((batch['qty_strips'] as num).toDouble(), 8, reason: 'المرتجع اترفض → الكمية رجعت');
      expect(await db.query('returns'), isEmpty);
      expect(await db.query('return_items'), isEmpty);
    });
  });

  group('الخصم والتقريب', () {
    test('الخصم الكلي = مجموع أنواع الخصم، والتقريب مرة واحدة', () {
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: 'أ', unitPrice: 100, qty: 2)],
        offers: const [Offer(title: 'عرض', discountPercent: 10, category: 'أ')],
        manualDiscount: 10,
        couponDiscount: 5,
        loyaltyDiscount: 2.5,
        taxRate: 14,
        taxIncluded: true,
        roundingStep: 0.25,
      );
      expect(totals.subtotal, 200);
      expect(totals.offerDiscount, 20);
      expect(totals.discountApplied, 37.5);
      expect(totals.total, 162.5);
      expect(totals.roundingAmount, 0);
    });

    test('الضريبة المضافة بتتحسب على الصافي بعد الخصم', () {
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 3)],
        manualDiscount: 50,
        taxRate: 14,
      );
      expect(totals.total, 285);
      expect(totals.taxAmount, 35);
    });
  });
}
