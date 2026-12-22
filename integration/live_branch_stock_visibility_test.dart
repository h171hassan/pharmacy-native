// صنف مخزونه صفر في فرع الكاشير وموجود في فرع تاني: لازم يظهر «متوفر في …».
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

void main() {
  if (!_configured) {
    test('مخزون الفروع (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('الصنف الموجود في فرع تاني بيتعرف عليه الكاشير',
      timeout: const Timeout(Duration(minutes: 3)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();

    final repo = ProductRepository(db: db);
    final rows = await repo.list(branchId: 1004);
    // ignore: avoid_print
    print('PRODUCTS IN 1004: ${rows.length}');

    final outRows = rows.where((r) => r.sellable <= 0 && r.product.id != null).toList();
    // ignore: avoid_print
    print('OUT OF STOCK IN 1004: ${outRows.length}');
    expect(outRows, isNotEmpty, reason: 'محتاج صنف واحد على الأقل مخزونه صفر في 1003');

    final ids = outRows.map((r) => r.product.id!).toList();
    final stock = await repo.stockByBranch(ids);
    final names = await repo.branchNames(api: api);
    // ignore: avoid_print
    print('BRANCH NAMES: $names');

    // رصيد الفروع من السيرفر (بالاسم) — الـendpoint بيرجّع أسماء مش معرّفات.
    final serverStock = await repo.stockByBranchFromServer(api: api);
    // ignore: avoid_print
    print('SERVER BRANCH STOCK ROWS: ${serverStock.length}');

    var found = 0;
    for (final row in outRows) {
      final elsewhere = serverStock[row.product.serverId];
      if (elsewhere != null) {
        final others = elsewhere.where((e) => e.qty > 0 && e.branchId != 1004).toList();
        if (others.isNotEmpty) {
          found++;
          // ignore: avoid_print
          print('SERVER ELSEWHERE: ${row.product.name} -> '
              '${others.map((e) => '${e.branch}: ${e.qty}').join(', ')}');
        }
      }
      final map = stock[row.product.id!];
      if (map == null) continue;
      final other = map.entries.where((e) => e.key != 1003 && e.value > 0).toList();
      if (other.isEmpty) continue;
      found++;
      // ignore: avoid_print
      print('AVAILABLE ELSEWHERE: ${row.product.name} -> '
          '${other.map((e) => '${names[e.key] ?? e.key}: ${e.value}').join(', ')}');
    }
    // ignore: avoid_print
    print('PRODUCTS AVAILABLE IN OTHER BRANCHES: $found');
    expect(found, greaterThan(0), reason: 'لازم نلاقي صنف متوفر في فرع تاني ومش في 1003');

    await db.close();
  });
}
