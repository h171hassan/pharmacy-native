import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// طريقة استرداد المرتجع (كاش/كارت/محفظة/آجل) وتكرار البيع بنفس client_uuid.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  Future<void> seed({double strip = 100, int qty = 30}) async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(
        Product(name: 'صنف', priceStrip: strip, unitsPerBox: 3, unitsPerStrip: 10, unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: qty));
  }

  Future<InvoiceRow> soldInvoice({int qty = 2}) async {
    final sale = await SaleRepository(db: db).createSale(
      Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: qty)),
      paymentMethod: 'cash',
      paid: 100.0 * qty,
    );
    await db.update('sales', {'server_id': 5}, where: 'id = ?', whereArgs: [sale.saleId]);
    return (await ReturnRepository(db: db).invoices()).first;
  }

  group('طريقة استرداد المرتجع', () {
    test('الكاش هو الافتراضي وبيتخصم من الدرج', () async {
      await seed();
      final invoice = await soldInvoice();
      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(invoice.id);
      await returns.createReturn(invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'عيب');

      final row = (await db.query('returns')).first;
      expect(row['refund_method'], 'cash');
      expect(await ShiftRepository(db: db).cashRefundsSince('2000-01-01T00:00:00'), 100);
    });

    test('الكارت مش بيخصم من درج الكاش', () async {
      await seed();
      final invoice = await soldInvoice();
      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(invoice.id);
      await returns.createReturn(
          invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'عيب', refundMethod: 'card');

      expect((await db.query('returns')).first['refund_method'], 'card');
      expect(await ShiftRepository(db: db).cashRefundsSince('2000-01-01T00:00:00'), 0,
          reason: 'الكارت مش بيخرج نقدية من الدرج');
    });

    test('refund_method بيتبعت للسيرفر', () async {
      await seed();
      final invoice = await soldInvoice();
      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(invoice.id);
      await returns.createReturn(
          invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'عيب', refundMethod: 'wallet');

      final outbox = (await db.query('outbox', where: "entity = 'return'")).first;
      final payload = jsonDecode(outbox['payload'] as String) as Map<String, dynamic>;
      expect(payload['refund_method'], 'wallet');
    });

    test('رد السيرفر بيحدّث طريقة الاسترداد والمبلغ', () async {
      await seed();
      final invoice = await soldInvoice();
      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(invoice.id);
      await returns.createReturn(
          invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'عيب', refundMethod: 'card');

      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async => http.Response(
            jsonEncode({
              'ok': true,
              'id': 3206,
              'total': 15.92,
              'refund_method': 'card',
              'sale_id': 3095,
              'sale_code': 'TT03-000096'
            }),
            200,
            headers: {'content-type': 'application/json'})),
      );
      await SyncEngine(api: client, db: db).push();

      final row = (await db.query('returns')).first;
      expect(row['server_id'], 3206);
      expect((row['total'] as num).toDouble(), 15.92);
      expect(row['refund_method'], 'card');
    });
  });

  group('تكرار البيع', () {
    test('رد duplicate من غير paid/change بيتعالج كـ«اتسجل خلاص»', () async {
      await seed();
      final sale = await SaleRepository(db: db).createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'cash',
        paid: 200,
      );

      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async => http.Response(
            jsonEncode({'ok': true, 'id': 77, 'code': 'TT03-000123', 'duplicate': true}), 200,
            headers: {'content-type': 'application/json'})),
      );
      final report = await SyncEngine(api: client, db: db).push();
      expect(report.failed, 0);
      expect((await db.query('outbox')).first['status'], 'done');

      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect(row['server_id'], 77);
      expect(row['invoice_no'], 'TT03-000123');
      expect((row['total'] as num).toDouble(), 200, reason: 'مفيش أرقام في رد التكرار → بنحتفظ بالمحلي');
    });

    test('client_uuid بيتولد لكل فاتورة وبيكون مختلف', () async {
      await seed();
      final repo = SaleRepository(db: db);
      final first = await repo.createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
        paymentMethod: 'cash',
        paid: 100,
      );
      final second = await repo.createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
        paymentMethod: 'cash',
        paid: 100,
      );
      final payloads = await db.query('outbox', where: "entity = 'sale'");
      final uuids = payloads
          .map((r) => (jsonDecode(r['payload'] as String) as Map)['client_uuid'])
          .toSet();
      expect(uuids.length, 2);
      expect(uuids.every((u) => u != null && '$u'.length >= 16), isTrue);
      expect(first.saleId, isNot(second.saleId));
    });
  });
}
