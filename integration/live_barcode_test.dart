// الباركود التلقائي: صنف من غير باركود → السيرفر يولّد → البحث بالباركود يلاقيه.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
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
    test('باركود (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('صنف بباركود فاضي: السيرفر يولّد باركود والبحث بيه يلاقيه',
      timeout: const Timeout(Duration(minutes: 3)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = ProductRepository(db: db);

    final name = 'صنف باركود اختبار ${DateTime.now().millisecondsSinceEpoch % 100000}';
    final localId = await repo.saveProduct(Product(
      name: name,
      barcode: '',
      priceStrip: 15,
      unitsPerBox: 10,
      activeIngredient: 'باراسيتامول',
      unitKind: 'tablet',
      priceUnit: 1.5,
      unitsPerStrip: 10,
    ));
    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH: pushed=${push.pushed} failed=${push.failed}');
    expect(push.failed, 0);

    // سحب تاني عشان الباركود اللي السيرفر ولّده يوصل للتطبيق
    final pull = await CatalogSync(api: api, db: db).pullAll();
    expect(pull.error, isNull);

    final local = await repo.byId(localId);
    // ignore: avoid_print
    print('LOCAL AFTER PULL: id=$localId server=${local?.serverId} barcode="${local?.barcode}"');
    expect(local?.barcode.isNotEmpty, isTrue, reason: 'السيرفر لازم يكون ولّد باركود');

    final found = await repo.page(query: local!.barcode);
    // ignore: avoid_print
    print('SEARCH BY BARCODE: ${found.map((r) => "${r.product.name}/${r.product.barcode}").join(" | ")}');
    expect(found.any((r) => r.product.id == localId), isTrue, reason: 'البحث بالباركود لازم يلاقي الصنف');

    // الباركود مميز: صنف تاني بنفس الباركود بيترفض أو ياخد باركود مختلف
    final other = await repo.saveProduct(Product(name: '$name ب', barcode: local.barcode, priceStrip: 20, unitsPerBox: 10));
    final push2 = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('DUPLICATE PUSH: pushed=${push2.pushed} failed=${push2.failed} conflicts=${push2.conflicts}');
    if (push2.failed == 0) {
      await CatalogSync(api: api, db: db).pullAll();
      final dup = await repo.byId(other);
      // ignore: avoid_print
      print('DUPLICATE BARCODE AFTER PULL: "${dup?.barcode}"');
      expect(dup?.barcode, isNot(local.barcode), reason: 'الباركود لازم يكون مميز لكل صيدلية');
    }

    await db.close();
  });
}
