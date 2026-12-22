// تكامل حقيقي: سحب الأصناف والتشغيلات من test-pharmacy وظهورها في شاشة الأصناف.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

/// السيرفر بيرجّع أرقام كنصوص أو فاضية — بنقراها بنفس التسامح اللي في التطبيق.
double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('تكامل الأصناف (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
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

  test('السحب بيملا الأصناف والتشغيلات والقائمة بتعرضهم', () async {
    final serverProducts = await api.raw('GET', '/api/products');
    final serverRows = ((serverProducts['rows'] as List?) ?? const []).whereType<Map>().length;
    final serverBatches = await api.raw('GET', '/api/batches');
    final serverBatchRows = ((serverBatches['rows'] as List?) ?? const []).whereType<Map>().length;

    final before = await db.query('products');
    final report = await CatalogSync(api: api, db: db).pullAll();
    // ignore: avoid_print
    print('PULL: products=${report.products} batches=${report.batches} error=${report.error} '
        'serverProducts=$serverRows serverBatches=$serverBatchRows before=${before.length}');
    expect(report.error, isNull);
    expect(report.products, greaterThan(0));

    final localProducts = await db.query('products');
    final localBatches = await db.query('batches');
    final list = await ProductRepository(db: db).list();
    // ignore: avoid_print
    print('LOCAL: products=${localProducts.length} batches=${localBatches.length} '
        'screenRows=${list.length} first="${list.isEmpty ? "-" : list.first.product.name}"');
    expect(localProducts.length, greaterThanOrEqualTo(report.products));
    expect(localProducts.length, greaterThanOrEqualTo(serverRows - 1)); // السيرفر بيرجّع صنف واحد غير نشط
    expect(localBatches.length, greaterThan(0));
    // القائمة اللي شاشة الأصناف بتعرضها لازم تكون مليانة
    expect(list, isNotEmpty);
    expect(list.first.product.name, isNotEmpty);
  });

  test('حالات السيرفر الخاصة: price_box=0 وأصناف مخزونها صفر وactive فاضي', () async {
    final raw = await api.raw('GET', '/api/products');
    final rows = ((raw['rows'] as List?) ?? const []).whereType<Map>().toList();
    final zeroPriceBox = rows.where((r) => _num(r['price_box']) == 0).length;
    final blankActive = rows.where((r) => '${r['active']}'.trim().isEmpty).length;

    final list = await ProductRepository(db: db).list();
    final listedNames = list.map((r) => r.product.name).toSet();
    final zeroPriceBoxNames = rows
        .where((r) => _num(r['price_box']) == 0 && '${r['active']}'.trim() != '0')
        .map((r) => '${r['name']}')
        .where(listedNames.contains)
        .length;
    final zeroStockListed = list.where((r) => r.total == 0).length;
    // ignore: avoid_print
    print('EDGE: serverRows=${rows.length} zeroPriceBox=$zeroPriceBox blankActive=$blankActive '
        'zeroPriceBoxListed=$zeroPriceBoxNames screenRows=${list.length} zeroStockListed=$zeroStockListed');
    expect(zeroPriceBox, greaterThan(0), reason: 'السيرفر فيه أصناف سعر علبتها صفر');
    expect(zeroPriceBoxNames, zeroPriceBox, reason: 'كل صنف سعر علبته صفر لازم يظهر في القائمة');
    expect(zeroStockListed, greaterThan(0), reason: 'الأصناف اللي مخزونها صفر لازم تظهر');
    expect(list.length, greaterThanOrEqualTo(rows.length - 2));
  });

  test('السحب التاني مايكررش الأصناف', () async {
    final first = await db.query('products');
    await CatalogSync(api: api, db: db).pullAll();
    final second = await db.query('products');
    // ignore: avoid_print
    print('IDEMPOTENT: before=${first.length} after=${second.length}');
    expect(second.length, first.length);
  });
}
