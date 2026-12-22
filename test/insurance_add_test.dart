import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/insurance_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  group('مسارات المزامنة للإضافات', () {
    test('شركة تأمين ودواء مزمن وقيد مراقبة', () {
      expect(SyncEngine.buildRequest('insurance_company', 'create', {}).path, '/api/insurance_companies');
      expect(SyncEngine.buildRequest('chronic_med', 'create', {}).path, '/api/chronic_meds');
      expect(SyncEngine.buildRequest('controlled', 'create', {}).path, '/api/controlled');
    });
  });

  group('إضافات التأمين — أوفلاين-فرست', () {
    sqfliteFfiInit();
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('شركة تأمين: صف محلي + سطر في الطابور', () async {
      final repo = InsuranceRepository(db: db);
      final id = await repo.addCompany(name: 'مصر للتأمين', phone: '022222', coveragePercent: 80);
      expect(id, greaterThan(0));
      final companies = await repo.companies();
      expect(companies.single.name, 'مصر للتأمين');
      final outbox = await db.query('outbox', where: "entity = 'insurance_company'");
      expect(outbox.length, 1);
      expect(outbox.first['payload'] as String, contains('coverage_percent'));
    });

    test('دواء مزمن: بيتسجل بالعميل والدواء والتكرار', () async {
      final repo = InsuranceRepository(db: db);
      await repo.addChronicMed(
        customerId: 2304,
        customerName: 'عميل اختبار',
        productId: 2001,
        productName: 'بانادول',
        dose: 'قرص يوميًا',
        refillDays: 30,
        nextRefill: '2027-01-21',
      );
      final meds = await repo.chronicMeds();
      expect(meds.single.customerName, 'عميل اختبار');
      expect(meds.single.refillDays, 30);
      final outbox = await db.query('outbox', where: "entity = 'chronic_med'");
      final payload = outbox.first['payload'] as String;
      expect(payload, contains('"customer_id":2304'));
      expect(payload, contains('"product_id":2001'));
    });

    test('قيد مراقبة: النوع والكمية والمريض', () async {
      final repo = InsuranceRepository(db: db);
      await repo.addControlledEntry(
        productId: 2006,
        productName: 'سيبروفلوكساسين',
        type: 'receive',
        qtyStrips: 5,
        patientName: 'مريض اختبار',
        doctorName: 'د. اختبار',
        rxNo: 'RX-1',
        note: 'بند اختبار',
      );
      final log = await repo.controlledLog();
      expect(log.single.type, 'receive');
      expect(log.single.qtyStrips, 5);
      final outbox = await db.query('outbox', where: "entity = 'controlled'");
      expect(outbox.first['payload'] as String, contains('"product_id":2006'));
    });

    test('التحقق بيرفض الناقص', () async {
      final repo = InsuranceRepository(db: db);
      await expectLater(repo.addCompany(name: '  '), throwsA(isA<StateError>()));
      await expectLater(
        repo.addChronicMed(customerId: 0, customerName: 'x', productId: 1, productName: 'y'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        repo.addControlledEntry(productId: 1, productName: 'x', type: 'receive', qtyStrips: 0),
        throwsA(isA<StateError>()),
      );
    });
  });
}
