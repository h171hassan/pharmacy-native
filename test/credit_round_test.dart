import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// جولة الائتمان: تجاوز بموافقة مدير، وتحصيل فاتورة آجل («تم الدفع»).
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  Future<int> saleWithCredit({double credit = 120, double collected = 0}) async {
    final customerId = await db.insert('customers', {
      'name': 'حسن',
      'phone': '0100',
      'balance': credit,
      'credit_limit': 100,
    });
    return db.insert('sales', {
      'invoice_no': 'TT03-000010',
      'status': 'completed',
      'payment_method': 'credit',
      'total': 200,
      'paid': 80,
      'paid_credit': credit,
      'credit_collected': collected,
      'customer_id': customerId,
      'created_at': DateTime(2026, 12, 23).toIso8601String(),
    });
  }

  test('تحصيل فاتورة آجل بيقل رصيد العميل ويحوّل الطلب لمسار التحصيل', () async {
    final saleId = await saleWithCredit();
    final repo = SaleRepository(db: db);
    final balance = await repo.collectCredit(saleId, method: 'cash', userName: 'حسن');
    expect(balance, 0);

    final sale = (await db.query('sales', where: 'id = ?', whereArgs: [saleId])).first;
    expect((sale['credit_collected'] as num).toDouble(), 120);
    expect(sale['credit_collected_at'], isNotNull);

    final outbox = await db.query('outbox', where: "entity = 'sale_collect'");
    expect(outbox.length, 1);
    final payload = jsonDecode(outbox.first['payload'] as String) as Map<String, dynamic>;
    expect(payload['amount'], 120);
    expect(payload['method'], 'cash');
  });

  test('تحصيل فاتورة متحصلة بالفعل بيترفض', () async {
    final saleId = await saleWithCredit(credit: 50, collected: 50);
    await expectLater(SaleRepository(db: db).collectCredit(saleId), throwsA(isA<StateError>()));
  });

  test('مسار التحصيل في الطابور = POST /api/sales/:id/collect', () {
    final req = SyncEngine.buildRequest('sale_collect', 'create', {'sale_id': 77, 'amount': 10});
    expect(req.method, 'POST');
    expect(req.path, '/api/sales/77/collect');
  });

  test('فاتورة من غير مزامنة مايتعملش لها تحصيل', () {
    expect(
      () => SyncEngine.buildRequest('sale_collect', 'create', {'amount': 10}),
      throwsA(isA<Exception>()),
    );
  });
}
