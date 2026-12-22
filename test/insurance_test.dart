import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/insurance_models.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/insurance_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  group('المزمنة', () {
    test('مستحق لما الموعد النهارده أو قبله', () {
      const med = ChronicMed(productName: 'أ', customerName: 'ب', nextRefill: '2026-12-22');
      expect(med.isDue(today: DateTime(2026, 12, 22)), isTrue);
      expect(med.isDue(today: DateTime(2026, 12, 21)), isFalse);
      expect(med.isDue(today: DateTime(2026, 12, 25)), isTrue);
    });

    test('بدون موعد مش مستحق', () {
      expect(const ChronicMed(productName: 'أ', customerName: 'ب').isDue(), isFalse);
    });
  });

  group('مسارات المزامنة', () {
    test('تسوية مطالبة/صرف مزمن/قيد مراقبة', () {
      expect(SyncEngine.buildRequest('claim_settle', 'create', {}).path, '/api/claims/settle');
      expect(SyncEngine.buildRequest('chronic_dispense', 'create', {}).path, '/api/chronic/dispense');
      expect(SyncEngine.buildRequest('controlled', 'create', {}).path, '/api/controlled');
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

    test('تسوية مطالبة بتتسجل محليًا وفي الطابور', () async {
      await db.insert('claims', {
        'server_id': 5001,
        'sale_code': 'INV-1',
        'company_name': 'شركة',
        'amount': 120.0,
        'status': 'pending',
      });
      final repo = InsuranceRepository(db: db);
      final claim = (await repo.claims()).first;
      await repo.settleClaim(claim, 'settled');

      final after = (await repo.claims()).first;
      expect(after.status, 'settled');
      final outbox = await db.query('outbox', where: "entity = 'claim_settle'");
      expect(outbox.length, 1);
      expect(await repo.pendingClaimsTotal(), 0);
    });

    test('صرف المزمن بقدّم الموعد بأيام التكرار', () async {
      await db.insert('chronic_meds', {
        'server_id': 6001,
        'customer_name': 'عميل',
        'product_name': 'دواء',
        'refill_days': 30,
        'next_refill': '2026-12-01',
        'active': 1,
      });
      final repo = InsuranceRepository(db: db);
      final med = (await repo.chronicMeds()).first;
      await repo.dispenseChronic(med, today: DateTime(2026, 12, 1));

      final after = (await repo.chronicMeds()).first;
      expect(after.nextRefill, '2026-12-31');
      final outbox = await db.query('outbox', where: "entity = 'chronic_dispense'");
      expect(outbox.length, 1);
    });

    test('قيد يدوي في المراقبة بيدخل الطابور', () async {
      final repo = InsuranceRepository(db: db);
      await repo.addControlledEntry(
        productId: 2001,
        productName: 'ترامادول',
        type: 'receive',
        qtyStrips: 10,
        note: 'استلام من المورد',
      );
      final log = await repo.controlledLog();
      expect(log.length, 1);
      expect(log.first.typeLabel, 'استلام');
      final outbox = await db.query('outbox', where: "entity = 'controlled'");
      expect(outbox.length, 1);
    });
  });
}
