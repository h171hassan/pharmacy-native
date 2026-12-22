// تكامل حقيقي للمرحلة ٨: الورديات والمصروفات على test-pharmacy.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('تكامل الورديات (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  sqfliteFfiInit();
  late ApiClient api;
  late Database db;

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDownAll(() async => db.close());

  test('1) فتح وردية من التطبيق → مزامنة → مفتوحة على السيرفر', () async {
    final boot = await api.bootstrap();
    final branchId = ((boot['user'] as Map)['branch_id'] as num?)?.toInt();
    final repo = ShiftRepository(db: db);
    await repo.openShift(openingCash: 150, branchId: branchId, userName: _email);

    final push = await SyncEngine(api: api, db: db).push();
    expect(push.pushed, greaterThan(0));
    expect(push.conflicts, 0);

    final res = await api.raw('GET', '/api/shifts');
    final rows = (res['rows'] as List?) ?? const [];
    final open = rows.whereType<Map>().where((r) => r['closed_at'] == null).toList();
    // ignore: avoid_print
    print('SHIFT OPEN: server rows=${rows.length} open=${open.length} '
        'opening_cash=${open.isEmpty ? '-' : open.first['opening_cash']}');
    expect(open, isNotEmpty, reason: 'لازم تبقى وردية مفتوحة على السيرفر');
  });

  test('2) مصروف من التطبيق → مزامنة → يظهر على السيرفر', () async {
    final repo = ShiftRepository(db: db);
    await repo.addExpense(
      const Expense(category: 'اختبار تكامل التطبيق', amount: 3, method: 'cash', note: 'بند اختبار'),
      userName: _email,
    );
    final push = await SyncEngine(api: api, db: db).push();
    expect(push.pushed, greaterThan(0));

    final res = await api.raw('GET', '/api/expenses');
    final rows = (res['rows'] as List?) ?? const [];
    final found = rows.whereType<Map>().any((r) => (r['category'] ?? '').toString() == 'اختبار تكامل التطبيق');
    // ignore: avoid_print
    print('EXPENSE: server rows=${rows.length} found=$found');
    expect(found, isTrue, reason: 'المصروف لازم يظهر على السيرفر');
  });

  test('3) إغلاق الوردية بالعد الفعلي → السيرفر بيرجع متوقع وفرق', () async {
    final repo = ShiftRepository(db: db);
    final closed = await repo.closeShift(countedCash: 150, userName: _email);
    final push = await SyncEngine(api: api, db: db).push();
    expect(push.pushed, greaterThan(0));

    final res = await api.raw('GET', '/api/shifts');
    final rows = (res['rows'] as List?) ?? const [];
    final last = rows.whereType<Map>().firstWhere((r) => r['closed_at'] != null, orElse: () => <String, dynamic>{});
    // ignore: avoid_print
    print('SHIFT CLOSE: localExpected=${closed.expectedCash} localDiff=${closed.difference} '
        'serverExpected=${last['expected_cash']} serverCounted=${last['counted_cash']} serverDiff=${last['difference']}');
    expect(last, isNotEmpty);
    expect((last['counted_cash'] as num?)?.toDouble(), 150);
  });
}
