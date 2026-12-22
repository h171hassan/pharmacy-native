// بنود المرتب: إضافة/مسح محليًا + مزامنة + ظهورها في كشف المرتب.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/payroll_repository.dart';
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
    test('بنود المرتب (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('بند جزاء وبند مكافأة: بيتزامنوا وبيظهروا في الكشف',
      timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);

    final repo = PayrollRepository(api: api, db: db);
    final period = PayrollRepository.monthOf(DateTime.now());

    // كل الموظفين المفعّلين من الـendpoint الجديد
    final rows = await repo.payrolls(period);
    // ignore: avoid_print
    print('PAYROLL ROWS: ${rows.length} -> ${rows.map((r) => '${r.userName}:${r.id}').join(', ')}');
    expect(rows, isNotEmpty);
    final target = rows.firstWhere((r) => r.id > 0, orElse: () => rows.first);
    expect(target.id, greaterThan(0), reason: 'لازم الشهر يكون متولّد');
    final userId = target.userId ?? 0;
    expect(userId, greaterThan(0));

    final before = await repo.items(userId, period);
    // ignore: avoid_print
    print('ITEMS BEFORE: ${before.length}');

    final stamp = DateTime.now().millisecondsSinceEpoch % 10000;
    await repo.addItem(
      userId: userId,
      period: period,
      kind: 'penalty',
      label: 'جزاء اختبار $stamp',
      amount: 25,
      note: 'من اختبار التطبيق',
      userName: target.userName,
    );
    await repo.addItem(
      userId: userId,
      period: period,
      kind: 'bonus',
      label: 'مكافأة اختبار $stamp',
      amount: 40,
      userName: target.userName,
    );

    final localItems = await repo.items(userId, period, refresh: false);
    // ignore: avoid_print
    print('ITEMS LOCAL: ${localItems.length} pending=${localItems.where((i) => i.pending).length}');
    expect(localItems.where((i) => i.pending).length, greaterThanOrEqualTo(2));

    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} failed=${push.failed} pending=${push.pending}');
    if (push.failed > 0) {
      for (final row in await db.query('outbox', where: "status <> 'done'")) {
        // ignore: avoid_print
        print('  LEFT ${row['entity']}/${row['status']} err=${row['last_error'] ?? ''}');
      }
    }
    expect(push.failed, 0);

    final res = await api.raw('GET', '/api/salary-items?user_id=$userId&period=$period');
    final serverItems = ((res['rows'] as List?) ?? const []).whereType<Map>().toList();
    // ignore: avoid_print
    print('SERVER ITEMS: ${serverItems.length}');
    for (final i in serverItems.where((i) => '${i['label']}'.contains('$stamp'))) {
      // ignore: avoid_print
      print('  ${i['kind']} ${i['label']} = ${i['amount']}');
    }
    expect(serverItems.where((i) => '${i['label']}'.contains('جزاء اختبار $stamp')).length, 1);
    expect(serverItems.where((i) => '${i['label']}'.contains('مكافأة اختبار $stamp')).length, 1);

    final slip = await repo.slip(target.id);
    // ignore: avoid_print
    print('SLIP: net=${slip.net} items=${slip.items.length}');
    expect(slip.items.where((i) => i.label.contains('$stamp')).length, greaterThanOrEqualTo(2));

    // مسح بند الجزاء والتأكد إنه اختفى من السيرفر
    final penalty = serverItems.firstWhere((i) => '${i['label']}'.contains('جزاء اختبار $stamp'));
    await repo.removeItem((penalty['id'] as num).toInt());
    final push2 = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH DELETE: pushed=${push2.pushed} failed=${push2.failed}');
    expect(push2.failed, 0);
    final res2 = await api.raw('GET', '/api/salary-items?user_id=$userId&period=$period');
    final after2 = ((res2['rows'] as List?) ?? const []).whereType<Map>();
    expect(after2.where((i) => '${i['label']}'.contains('جزاء اختبار $stamp')).isEmpty, isTrue);

    await db.close();
  });
}
