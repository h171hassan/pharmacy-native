// تكامل حقيقي للمرحلة ٦: العملاء والموردون على test-pharmacy.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_models.dart';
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
    test('تكامل العملاء (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  sqfliteFfiInit();
  late ApiClient api;
  late Database db;
  final suffix = Random().nextInt(999999).toString();

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDownAll(() async => db.close());

  test('1) السحب بينزّل العملاء والموردين محليًا', () async {
    final report = await CatalogSync(api: api, db: db).pullAll();
    expect(report.error, isNull);
    final repo = PartyRepository(db: db);
    final customers = await repo.customers();
    final suppliers = await repo.suppliers();
    // ignore: avoid_print
    print('PULL PARTIES: customers=${customers.length} suppliers=${suppliers.length}');
    expect(customers, isNotEmpty);
    expect(suppliers, isNotEmpty);
    final totals = await repo.totals();
    // ignore: avoid_print
    print('TOTALS: receivable=${totals.receivable} payable=${totals.payable}');
  });

  test('2) عميل جديد من التطبيق → مزامنة → يظهر على السيرفر', () async {
    final repo = PartyRepository(db: db);
    final name = 'عميل تكامل $suffix';
    final id = await repo.saveCustomer(Customer(name: name, phone: '0100000$suffix', creditLimit: 250));
    final report = await SyncEngine(api: api, db: db).push();
    expect(report.pushed, greaterThan(0));
    expect(report.conflicts, 0);

    final saved = (await db.query('customers', where: 'id = ?', whereArgs: [id])).first;
    expect((saved['server_id'] as num?)?.toInt(), isNotNull, reason: 'server_id لازم يتخزن');

    final res = await api.raw('GET', '/api/customers');
    final rows = (res['rows'] as List?) ?? const [];
    final found = rows.whereType<Map>().any((r) => (r['name'] ?? '').toString() == name);
    expect(found, isTrue, reason: 'العميل لازم يظهر على السيرفر');
    // ignore: avoid_print
    print('PUSH CUSTOMER: local=$id server=${saved['server_id']}');
  });

  test('3) عميل من الموقع → يظهر في التطبيق بعد السحب', () async {
    final name = 'عميل من الموقع $suffix';
    final created = await api.raw('POST', '/api/customers', body: {
      'name': name,
      'phone': '0111111$suffix',
      'credit_limit': 150,
    });
    expect(created['ok'], isTrue);

    await CatalogSync(api: api, db: db).pullAll();
    final repo = PartyRepository(db: db);
    final found = await repo.customers(query: name);
    expect(found, isNotEmpty, reason: 'العميل اللي اتعمل على الموقع لازم ينزل في التطبيق');
    expect(found.first.creditLimit, 150);
    // ignore: avoid_print
    print('PULL CUSTOMER: ${found.first.name} server=${found.first.serverId}');
  });
}
