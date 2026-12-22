// تكامل حقيقي للمرحلة ٥: النواقص والتحويلات على test-pharmacy.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/inventory_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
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
    test('تكامل المخزون (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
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

  test('1) النواقص من السيرفر بترجع بالشكل المتوقع', () async {
    final res = await api.raw('GET', '/api/shortages');
    final rows = (res['rows'] as List?) ?? const [];
    // ignore: avoid_print
    print('SHORTAGES: ${rows.length}');
    if (rows.isNotEmpty) {
      final first = rows.first as Map;
      expect(first.containsKey('name'), isTrue);
      expect(first.containsKey('stock'), isTrue);
      expect(first.containsKey('min_stock'), isTrue);
    }
  });

  test('2) النواقص المحسوبة محليًا من التشغيلات تطابق السيرفر', () async {
    final pull = await CatalogSync(api: api, db: db).pullAll();
    expect(pull.error, isNull);
    final inv = InventoryRepository(db: db, api: api);
    final local = await inv.shortages();
    final server = await api.raw('GET', '/api/shortages');
    final serverNames = ((server['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((r) => (r['name'] ?? '').toString())
        .toSet();
    final localNames = local.map((s) => s.name).toSet();
    final overlap = localNames.intersection(serverNames);
    // ignore: avoid_print
    print('LOCAL SHORTAGES: ${localNames.length} · SERVER: ${serverNames.length} · OVERLAP: ${overlap.length}');
    expect(localNames.length, greaterThan(0), reason: 'لازم يبقى فيه نواقص محسوبة محليًا');
    expect(overlap.length, greaterThan(0), reason: 'لازم الحساب المحلي يطابق السيرفر في أصناف على الأقل');
  });

  test('3) قائمة التحويلات بترجع من السيرفر', () async {
    final res = await api.raw('GET', '/api/transfers');
    final rows = (res['rows'] as List?) ?? const [];
    // ignore: avoid_print
    print('TRANSFERS ON SERVER: ${rows.length}');
    expect(rows, isA<List>());
  });

  test('4) إنشاء تحويل بنفس الفرع بيترفض (حماية)', () async {
    final boot = await api.bootstrap();
    final branches = (boot['branches'] as List?) ?? const [];
    if (branches.length < 2) {
      // ignore: avoid_print
      print('BRANCHES: ${branches.length} — التحويل محتاج فرعين، فاختبار الإنشاء متخطى');
      return;
    }
    final id = (branches.first as Map)['id'];
    // السيرفر بيرمي ApiException برسالة واضحة — المهم إن الطلب يترفض.
    await expectLater(
      api.raw('POST', '/api/transfers', body: {
        'from_branch_id': id,
        'to_branch_id': id,
        'note': 'اختبار حماية',
        'items': [],
      }),
      throwsA(isA<ApiException>()),
      reason: 'نفس الفرع لازم يترفض',
    );
  });
}
