// تكامل حقيقي للمرحلة ٧: التأمين والمطالبات والمزمنة والمراقبة.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/insurance_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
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
    test('تكامل التأمين (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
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

  test('1) السحب: شركات تأمين + مطالبات + مزمنة + مراقبة', () async {
    final repo = InsuranceRepository(db: db, api: api);
    final error = await repo.pullAll();
    expect(error, isNull);
    final companies = await repo.companies();
    final claims = await repo.claims();
    final chronic = await repo.chronicMeds();
    // ignore: avoid_print
    print('PULL: companies=${companies.length} claims=${claims.length} chronic=${chronic.length} '
        'pendingTotal=${await repo.pendingClaimsTotal()}');
    expect(claims, isNotEmpty);
    expect(chronic, isNotEmpty);
  });

  test('2) تسوية مطالبة حقيقية على السيرفر', () async {
    final repo = InsuranceRepository(db: db, api: api);
    await repo.pullAll();
    final claims = await repo.claims(status: 'pending');
    if (claims.isEmpty) {
      // ignore: avoid_print
      print('CLAIMS: مفيش مطالبات معلقة — متخطى');
      return;
    }
    final claim = claims.first;
    await repo.settleClaim(claim, 'settled');

    final push = await SyncEngine(api: api, db: db).push();
    expect(push.pushed, greaterThan(0));
    expect(push.conflicts, 0);

    final res = await api.raw('GET', '/api/claims');
    final rows = (res['rows'] as List?) ?? const [];
    final server = rows.whereType<Map>().firstWhere((r) => (r['id'] as num?)?.toInt() == claim.serverId);
    // ignore: avoid_print
    print('CLAIM SETTLE: id=${claim.serverId} status=${server['status']}');
    expect(server['status'], 'settled');
  });

  test('3) صرف دواء مزمن حقيقي على السيرفر', () async {
    final repo = InsuranceRepository(db: db, api: api);
    await repo.pullAll();
    final meds = await repo.chronicMeds();
    expect(meds, isNotEmpty);
    final med = meds.first;
    final before = med.nextRefill;

    await repo.dispenseChronic(med);
    final push = await SyncEngine(api: api, db: db).push();
    expect(push.pushed, greaterThan(0));

    final res = await api.raw('GET', '/api/chronic_meds');
    final rows = (res['rows'] as List?) ?? const [];
    final server = rows.whereType<Map>().firstWhere((r) => (r['id'] as num?)?.toInt() == med.serverId);
    // ignore: avoid_print
    print('CHRONIC DISPENSE: id=${med.serverId} before=$before after=${server['next_refill']}');
    expect((server['next_refill'] ?? '').toString(), isNot(before));
  });
}
