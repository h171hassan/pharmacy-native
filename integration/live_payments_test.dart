// تكامل حقيقي للتحصيل والسداد على test-pharmacy (مبالغ صغيرة جدًا).
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_repository.dart';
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
    test('تكامل التحصيل (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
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
    await CatalogSync(api: api, db: db).pullAll();
  });

  tearDownAll(() async => db.close());

  test('تحصيل ٥ ج.م من عميل → الرصيد بيتغير على السيرفر وفي التطبيق', () async {
    final repo = PartyRepository(db: db);
    final customers = await repo.customers();
    final target = customers.firstWhere((c) => c.balance > 5, orElse: () => customers.first);
    final before = target.balance;
    final serverId = target.serverId;
    expect(serverId, isNotNull);

    // تحصيل محلي (نفس مسار الشاشة) ثم مزامنة
    final localAfter = await repo.payCustomer(target.id!, 5);
    expect(localAfter, closeTo(before - 5, 0.01), reason: 'الرصيد المحلي لازم يقل ٥');

    final report = await SyncEngine(api: api, db: db).push();
    expect(report.pushed, greaterThan(0));
    expect(report.conflicts, 0);

    final res = await api.raw('GET', '/api/customers');
    final rows = (res['rows'] as List?) ?? const [];
    final server = rows.whereType<Map>().firstWhere((r) => (r['id'] as num?)?.toInt() == serverId);
    final serverBalance = (server['balance'] as num?)?.toDouble() ?? 0;
    // ignore: avoid_print
    print('PAYMENT: customer=$serverId before=$before localAfter=$localAfter serverAfter=$serverBalance');
    expect(serverBalance, closeTo(before - 5, 0.01), reason: 'رصيد السيرفر لازم يقل ٥');

    // ملاحظة: السيرفر بيرفض المبالغ السالبة، فالتحصيل ده بيفضل مسجل
    // على الصيدلية التجريبية (٥ ج.م). ده متوقع ومقصود في بيئة الاختبار.
  });
}
