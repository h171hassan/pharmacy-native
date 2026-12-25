import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// إجمالي شاشة «الفواتير والمرتجعات» لازم يبقى إجمالي **كل** الفواتير
/// المطابقة، مش مجموع أول 200 صف معروض.
void main() {
  sqfliteFfiInit();
  late Database db;
  late ReturnRepository repo;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    repo = ReturnRepository(db: db);
  });

  tearDown(() async => db.close());

  test('250 فاتورة: القائمة بتعرض 200 والإجمالي بيجمع الـ250 كلهم', () async {
    final now = DateTime.now();
    for (var i = 1; i <= 250; i++) {
      await db.insert('sales', {
        'invoice_no': 'TT03-${i.toString().padLeft(6, '0')}',
        'status': 'completed',
        'total': 12.25,
        'created_at': now.toIso8601String(),
      });
    }
    final rows = await repo.invoices(todayOnly: true);
    expect(rows.length, 200, reason: 'القائمة نفسها لسه محدودة بـ200 للعرض');

    final total = await repo.invoicesTotal(todayOnly: true);
    expect(total, 3062.50, reason: '250 × 12.25 = 3062.50 — مش 200 × 12.25 = 2450');
  });

  test('الملغية والمعلقة مش داخلين في الإجمالي', () async {
    final now = DateTime.now().toIso8601String();
    await db.insert('sales', {'invoice_no': 'A1', 'status': 'completed', 'total': 100.0, 'created_at': now});
    await db.insert('sales', {'invoice_no': 'A2', 'status': 'canceled', 'total': 999.0, 'created_at': now});
    await db.insert('sales', {'invoice_no': 'A3', 'status': 'pending', 'total': 999.0, 'created_at': now});
    expect(await repo.invoicesTotal(todayOnly: true), 100.0);
  });

  test('الفلتر بالبحث بيمشي على الإجمالي كمان', () async {
    final now = DateTime.now().toIso8601String();
    await db.insert('sales', {'invoice_no': 'TT03-000001', 'status': 'completed', 'total': 50.0, 'created_at': now});
    await db.insert('sales', {'invoice_no': 'TT03-000002', 'status': 'completed', 'total': 70.0, 'created_at': now});
    expect(await repo.invoicesTotal(query: 'TT03-000001', todayOnly: true), 50.0);
    expect(await repo.invoicesTotal(todayOnly: true), 120.0);
  });
}
