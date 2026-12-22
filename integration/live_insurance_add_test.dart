// تكامل حقيقي: إضافة شركة تأمين ودواء مزمن وقيد مراقبة من التطبيق → السيرفر.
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
    test('تكامل إضافات التأمين (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  sqfliteFfiInit();
  late ApiClient api;
  late Database db;
  late int customerId;
  late int productId;
  final marker = '${DateTime.now().millisecondsSinceEpoch % 100000}';

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);

    final customers = await api.raw('GET', '/api/customers');
    final rows = ((customers['rows'] as List?) ?? const []).whereType<Map>().toList();
    customerId = (rows.first['id'] as num).toInt();
    final products = await api.raw('GET', '/api/products');
    final prodRows = ((products['rows'] as List?) ?? const []).whereType<Map>().toList();
    productId = (prodRows.first['id'] as num).toInt();
  });

  tearDownAll(() async => db.close());

  test('الإضافات الثلاثة بتوصل السيرفر فعليًا', () async {
    final repo = InsuranceRepository(db: db, api: api);
    final companyName = 'شركة اختبار التطبيق $marker';
    await repo.addCompany(name: companyName, phone: '01000000000', coveragePercent: 70);
    await repo.addChronicMed(
      customerId: customerId,
      customerName: 'عميل',
      productId: productId,
      productName: 'صنف',
      dose: 'قرص',
      refillDays: 21,
    );
    await repo.addControlledEntry(
      productId: productId,
      productName: 'صنف',
      type: 'adjust',
      qtyStrips: 1,
      note: 'اختبار التطبيق $marker',
    );

    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} failed=${push.failed} conflicts=${push.conflicts}');
    expect(push.failed, 0);
    expect(push.pushed, greaterThanOrEqualTo(3));

    final companies = await api.raw('GET', '/api/insurance_companies');
    final found = ((companies['rows'] as List?) ?? const [])
        .whereType<Map>()
        .any((c) => (c['name'] ?? '').toString() == companyName);
    // ignore: avoid_print
    print('SERVER COMPANIES: total=${((companies['rows'] as List?) ?? const []).length} found=$found');
    expect(found, isTrue, reason: 'الشركة لازم تظهر على السيرفر');

    final chronic = await api.raw('GET', '/api/chronic_meds');
    final chronicFound = ((chronic['rows'] as List?) ?? const []).whereType<Map>().any((c) =>
        (c['product_id'] as num?)?.toInt() == productId &&
        (c['refill_days'] as num?)?.toInt() == 21);
    // ignore: avoid_print
    print('SERVER CHRONIC: total=${((chronic['rows'] as List?) ?? const []).length} found=$chronicFound');
    expect(chronicFound, isTrue, reason: 'الدواء المزمن لازم يظهر على السيرفر');

    final controlled = await api.raw('GET', '/api/controlled');
    final ctrlFound = ((controlled['rows'] as List?) ?? const [])
        .whereType<Map>()
        .any((c) => (c['note'] ?? '').toString().contains('اختبار التطبيق $marker'));
    // ignore: avoid_print
    print('SERVER CONTROLLED: total=${((controlled['rows'] as List?) ?? const []).length} found=$ctrlFound');
    expect(ctrlFound, isTrue, reason: 'قيد المراقبة لازم يظهر على السيرفر');

    // والطابور لازم يبقى فاضي بعد المزامنة
    final pending = await db.query('outbox', where: "status = 'pending'");
    expect(pending, isEmpty);
  });
}
