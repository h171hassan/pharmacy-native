import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_models.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  group('قواعد الآجل', () {
    test('المتاح = الحد − الرصيد', () {
      const c = Customer(name: 'أ', creditLimit: 500, balance: 120);
      expect(CreditMath.availableCredit(c), 380);
    });

    test('المتاح مش بيبقى سالب', () {
      const c = Customer(name: 'أ', creditLimit: 100, balance: 250);
      expect(CreditMath.availableCredit(c), 0);
    });

    test('التحقق من قدرة العميل على الآجل', () {
      const c = Customer(name: 'أ', creditLimit: 200, balance: 50);
      expect(CreditMath.canCharge(c, 150), isTrue);
      expect(CreditMath.canCharge(c, 151), isFalse);
    });

    test('الرصيد بعد التحصيل', () {
      expect(CreditMath.balanceAfterPayment(300, 100), 200);
      expect(CreditMath.balanceAfterPayment(100, 150), -50); // رصيد له
    });

    test('مبلغ السداد لازم يكون موجب', () {
      expect(CreditMath.validatePayment(0), isNotNull);
      expect(CreditMath.validatePayment(-5), isNotNull);
      expect(CreditMath.validatePayment(10), isNull);
    });
  });

  group('مسارات المزامنة', () {
    test('عميل/مورد/تحصيل/سداد', () {
      expect(SyncEngine.buildRequest('customer', 'create', {}).path, '/api/customers');
      expect(SyncEngine.buildRequest('customer', 'update', {'id': 5}).path, '/api/customers/5');
      expect(SyncEngine.buildRequest('supplier', 'create', {}).path, '/api/suppliers');
      expect(SyncEngine.buildRequest('supplier', 'update', {'id': 6}).path, '/api/suppliers/6');
      expect(SyncEngine.buildRequest('customer_payment', 'create', {}).path, '/api/customer-payment');
      expect(SyncEngine.buildRequest('supplier_payment', 'create', {}).path, '/api/supplier-payment');
    });
  });

  group('قاعدة البيانات', () {
    sqfliteFfiInit();
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('حفظ عميل بيكتب في الطابور', () async {
      final repo = PartyRepository(db: db);
      final id = await repo.saveCustomer(const Customer(name: 'عميل جديد', creditLimit: 300));
      expect(id, greaterThan(0));
      final outbox = await db.query('outbox', where: "entity = 'customer'");
      expect(outbox.length, 1);
      final list = await repo.customers();
      expect(list.first.name, 'عميل جديد');
      expect(list.first.creditLimit, 300);
    });

    test('التحصيل بيقلل الرصيد ويسجل مزامنة', () async {
      final repo = PartyRepository(db: db);
      final id = await repo.saveCustomer(const Customer(name: 'مدين', creditLimit: 500, balance: 200));
      final newBalance = await repo.payCustomer(id, 120);
      expect(newBalance, 80);
      final row = (await db.query('customers', where: 'id = ?', whereArgs: [id])).first;
      expect((row['balance'] as num).toDouble(), 80);
      final outbox = await db.query('outbox', where: "entity = 'customer_payment'");
      expect(outbox.length, 1);
    });

    test('سداد المورد بيقلل الرصيد', () async {
      final repo = PartyRepository(db: db);
      final id = await repo.saveSupplier(const Supplier(name: 'مورد', balance: 1000));
      final newBalance = await repo.paySupplier(id, 400);
      expect(newBalance, 600);
      final totals = await repo.totals();
      expect(totals.payable, 600);
    });

    test('مبلغ سداد غلط بيترفض من غير أي تغيير', () async {
      final repo = PartyRepository(db: db);
      final id = await repo.saveSupplier(const Supplier(name: 'مورد', balance: 100));
      await expectLater(repo.paySupplier(id, 0), throwsA(isA<StateError>()));
      final row = (await db.query('suppliers', where: 'id = ?', whereArgs: [id])).first;
      expect((row['balance'] as num).toDouble(), 100);
    });
  });
}
