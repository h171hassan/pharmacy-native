// عميل جديد من الكاشير: يتسجل محليًا، يتزامن، ويظهر في شاشة العملاء.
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
    test('عميل سريع (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('عميل جديد من الكاشير بيتزامن ويظهر على السيرفر', timeout: const Timeout(Duration(minutes: 3)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();
    final repo = PartyRepository(db: db);

    final before = await repo.customers();
    // ignore: avoid_print
    print('CUSTOMERS BEFORE: ${before.length}');

    final suffix = DateTime.now().millisecondsSinceEpoch % 100000;
    final name = 'عميل كاشير $suffix';
    final phone = '0100$suffix';
    final id = await repo.saveCustomer(Customer(name: name, phone: phone, address: '', notes: 'من الكاشير'));
    final local = await repo.customerById(id);
    // ignore: avoid_print
    print('LOCAL: id=$id name=${local?.name} phone=${local?.phone}');

    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} failed=${push.failed}');
    for (final row in await db.query('outbox')) {
      // ignore: avoid_print
      print('  OUTBOX ${row['entity']}/${row['status']} err=${row['last_error'] ?? row['error'] ?? ''}');
    }
    expect(push.failed, 0, reason: 'العميل لازم يتزامن');

    final server = await api.raw('GET', '/api/customers');
    final rows = ((server['rows'] as List?) ?? const []).whereType<Map>().toList();
    final created = rows.where((r) => '${r['name']}' == name).toList();
    // ignore: avoid_print
    print('SERVER: total=${rows.length} created=${created.length} '
        '${created.isEmpty ? '' : 'phone=${created.first['phone']} id=${created.first['id']}'}');
    expect(created, isNotEmpty, reason: 'العميل الجديد لازم يظهر في /api/customers');

    // البحث بالاسم والموبايل في شاشة العملاء
    final byName = await repo.customers(query: name);
    final byPhone = await repo.customers(query: phone);
    // ignore: avoid_print
    print('SEARCH: byName=${byName.length} byPhone=${byPhone.length}');
    expect(byName.any((c) => c.id == id), isTrue);
    expect(byPhone.any((c) => c.id == id), isTrue);
  });
}
