// دورة التحويل: إنشاء من فرع، سحب الحالة، موافقة، ورفض بسبب.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/inventory_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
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
    test('التحويلات (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('تحويل 1003 ← 1004: إنشاء، سحب الحالة، موافقة، ورفض بسبب',
      timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();

    final repo = InventoryRepository(db: db);
    final productRow = (await db.query('products', where: 'server_id IS NOT NULL', limit: 1)).first;
    final product = Product.fromDb(productRow);

    final transferId = await repo.createTransfer(
      fromBranchId: 1003,
      toBranchId: 1004,
      items: [TransferItem(productId: product.id!, productName: product.name, qtyStrips: 2)],
      note: 'اختبار دورة التحويل',
      userName: 'اختبار التطبيق',
    );
    expect(transferId, greaterThan(0));

    final push = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH TRANSFER: ${push.pushed} pushed / ${push.failed} failed');
    expect(push.failed, 0);

    await repo.refreshTransfers(api: api);
    var all = await repo.transfers();
    var t = all.firstWhere((x) => x.id == transferId);
    // ignore: avoid_print
    print('AFTER CREATE: status=${t.status} code=${t.code} serverId=${t.serverId} from=${t.fromName} to=${t.toName}');
    expect(t.serverId, isNotNull);
    expect(t.status, 'pending');

    await repo.approveTransfer(transferId);
    await SyncEngine(api: api, db: db).push();
    await repo.refreshTransfers(api: api);
    all = await repo.transfers();
    t = all.firstWhere((x) => x.id == transferId);
    // ignore: avoid_print
    print('AFTER APPROVE: status=${t.status} approvedBy=${t.approvedBy} approvedAt=${t.approvedAt}');
    expect(t.status, 'approved');
    expect(t.approvedAt, isNotEmpty, reason: 'وقت الموافقة لازم يظهر');

    // رفض تحويل تاني بسبب
    final second = await repo.createTransfer(
      fromBranchId: 1003,
      toBranchId: 1004,
      items: [TransferItem(productId: product.id!, productName: product.name, qtyStrips: 1)],
      note: '',
      userName: 'اختبار التطبيق',
    );
    await SyncEngine(api: api, db: db).push();
    await repo.refreshTransfers(api: api);
    await repo.rejectTransfer(second, reason: 'الكمية مش متاحة');
    await SyncEngine(api: api, db: db).push();
    await repo.refreshTransfers(api: api);
    final rejected = (await repo.transfers()).firstWhere((x) => x.id == second);
    // ignore: avoid_print
    print('AFTER REJECT: status=${rejected.status} reason=${rejected.rejectReason} note=${rejected.note}');
    expect(rejected.status, 'rejected');
    expect('${rejected.rejectReason} ${rejected.note}', contains('الكمية مش متاحة'));

    await db.close();
  });
}
