import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cash_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  group('حسابات الخزنة', () {
    test('المتوقع = عهدة + مبيعات كاش − مصروفات كاش', () {
      expect(CashMath.expectedCash(openingCash: 200, cashSales: 500, cashExpenses: 50), 650);
    });

    test('الفرق موجب زيادة وسالب عجز', () {
      expect(CashMath.difference(counted: 660, expected: 650), 10);
      expect(CashMath.differenceLabel(10), contains('زيادة'));
      expect(CashMath.differenceLabel(-5), contains('عجز'));
      expect(CashMath.differenceLabel(0), 'مطابق');
    });

    test('تحقق المصروف والعد', () {
      expect(CashMath.validateExpense(0), isNotNull);
      expect(CashMath.validateExpense(10), isNull);
      expect(CashMath.validateCounted(-1), isNotNull);
      expect(CashMath.validateCounted(0), isNull);
    });
  });

  group('مسارات المزامنة', () {
    test('فتح/إغلاق وردية ومصروف', () {
      expect(SyncEngine.buildRequest('shift_open', 'create', {}).path, '/api/shift/open');
      expect(SyncEngine.buildRequest('shift_close', 'create', {}).path, '/api/shift/close');
      expect(SyncEngine.buildRequest('expense', 'create', {}).path, '/api/expenses');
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

    test('فتح وردية بيسجل في الطابور ويمنع وردية تانية', () async {
      final repo = ShiftRepository(db: db);
      final shift = await repo.openShift(openingCash: 200, branchId: 1003, userName: 'كاشير');
      expect(shift.id, greaterThan(0));
      expect(await repo.currentShift(), isNotNull);

      final outbox = await db.query('outbox', where: "entity = 'shift_open'");
      expect(outbox.length, 1);
      final payload = outbox.first['payload'] as String;
      expect(payload, contains('opening_cash'));
      expect(payload, contains('client_uuid'));

      await expectLater(repo.openShift(openingCash: 100), throwsA(isA<StateError>()));
    });

    test('إغلاق الوردية بيحسب المتوقع من مبيعات ومصروفات الكاش', () async {
      final repo = ShiftRepository(db: db);
      final shift = await repo.openShift(openingCash: 200, userName: 'كاشير');

      // مبيعات: ٣٠٠ كاش + ١٠٠ كارت (الكارت مش بيأثر على الخزنة)
      for (final sale in [
        {'invoice_no': 'A1', 'status': 'completed', 'payment_method': 'cash', 'total': 300.0, 'created_at': DateTime.now().toIso8601String()},
        {'invoice_no': 'A2', 'status': 'completed', 'payment_method': 'card', 'total': 100.0, 'created_at': DateTime.now().toIso8601String()},
      ]) {
        await db.insert('sales', sale);
      }
      await repo.addExpense(const Expense(category: 'كهربا', amount: 50, method: 'cash'));

      final closed = await repo.closeShift(countedCash: 440, userName: 'كاشير');
      // 200 + 300 − 50 = 450 متوقع، والعد 440 → عجز 10
      expect(closed.expectedCash, 450);
      expect(closed.difference, -10);
      expect(closed.status, 'closed');
      expect(await repo.currentShift(), isNull);

      final outbox = await db.query('outbox', where: "entity = 'shift_close'");
      expect(outbox.length, 1);
      expect(shift.openingCash, 200);
    });

    test('إغلاق بدون وردية مفتوحة بيترفض', () async {
      await expectLater(
        ShiftRepository(db: db).closeShift(countedCash: 100),
        throwsA(isA<StateError>()),
      );
    });

    test('مصروف بمبلغ غلط بيترفض', () async {
      final repo = ShiftRepository(db: db);
      await expectLater(
        repo.addExpense(const Expense(category: 'x', amount: 0)),
        throwsA(isA<StateError>()),
      );
      expect(await repo.expenses(), isEmpty);
    });
  });
}
