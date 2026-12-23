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
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// تحصيل الآجل لما السيرفر يرفضه: مفيش «تم الدفع» وهمي على الجهاز.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  Future<int> seedCreditSale() async {
    final products = ProductRepository(db: db);
    final pid = await products.saveProduct(Product(name: 'صنف', priceStrip: 100));
    await products.saveBatch(
        Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 10));
    final customerId =
        await db.insert('customers', {'name': 'أحمد', 'phone': '0100', 'balance': 0});
    final sale = await SaleRepository(db: db).createSale(
      Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
      paymentMethod: 'credit',
      paid: 200,
      customerId: customerId,
      userName: 'حسن',
    );
    await db.update('sales', {'server_id': 55}, where: 'id = ?', whereArgs: [sale.saleId]);
    return sale.saleId;
  }

  test('السيرفر رفض التحصيل → المبلغ يرجع محليًا ورصيد العميل يرجع، والسبب بيتعرض', () async {
    final saleId = await seedCreditSale();
    final sales = SaleRepository(db: db);
    // رصيد العميل بعد البيع الآجل = 200.
    var customer = (await db.query('customers')).first;
    expect((customer['balance'] as num).toDouble(), 200);

    await sales.collectCredit(saleId, method: 'cash', userName: 'حسن');
    customer = (await db.query('customers')).first;
    expect((customer['balance'] as num).toDouble(), 0, reason: 'التحصيل قلل الرصيد محليًا');

    // الاختبار على سطر التحصيل بس — بنشيل سطور الأصناف/التشغيلات/الفاتورة
    // من الطابور عشان الطابور مايوقفش عليها.
    await db.delete('outbox', where: "entity <> 'sale_collect'");

    // السيرفر بيرفض التحصيل (المبلغ أكبر من الباقي الحقيقي بعد مرتجع مثلًا).
    final client = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((request) async {
        if (request.url.path.contains('/collect')) {
          return http.Response(
              jsonEncode({'ok': false, 'error': 'المبلغ أكبر من الباقي على الفاتورة'}), 422,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true}), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await SyncEngine(api: client, db: db).push();

    final state = await sales.collectState(saleId);
    expect(state.status, 'failed');
    expect(state.error, contains('أكبر من الباقي'));

    final sale = (await db.query('sales', where: 'id = ?', whereArgs: [saleId])).first;
    expect((sale['credit_collected'] as num).toDouble(), 0,
        reason: 'التحصيل المرفوض مايتسجلش على الفاتورة');
    customer = (await db.query('customers')).first;
    expect((customer['balance'] as num).toDouble(), 200,
        reason: 'رصيد العميل يرجع زي ما كان قبل التحصيل');
  });
}
