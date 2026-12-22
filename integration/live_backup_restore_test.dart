// النسخة الاحتياطية أوفلاين: بتاخد كل البيانات + العمليات المعلّقة،
// والاستعادة بترجّعها وتتزامن مرة واحدة من غير تكرار.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/backup_service.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_models.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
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
    test('نسخة احتياطية (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('نسخة أوفلاين فيها العمليات المعلّقة + استعادة + مزامنة بدون تكرار',
      timeout: const Timeout(Duration(minutes: 5)), () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('pharm_backup_test');
    final dbPath = '${dir.path}/local.db';
    final backupDir = '${dir.path}/backups';

    var db = await databaseFactoryFfi.openDatabase(dbPath);
    await LocalDb.createSchema(db);
    // زي ما التطبيق بيعمل: تفريغ الـWAL قبل النسخ (وإلا آخر العمليات ماتتحفظش).
    BackupService.checkpoint = () async {
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    };

    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();

    final suffix = DateTime.now().millisecondsSinceEpoch % 100000;

    // عمليات أوفلاين: عميل + فاتورة
    final parties = PartyRepository(db: db);
    final customerId = await parties.saveCustomer(
        Customer(name: 'عميل نسخة $suffix', phone: '0102$suffix', address: '', notes: 'نسخة احتياطية'));

    final localProducts = await db.query('products', where: 'server_id IS NOT NULL', limit: 1);
    final product = Product.fromDb(localProducts.first);
    final cart = Cart(lines: [
      CartLine(
        productId: product.id!,
        name: product.name,
        unitPrice: product.stripPrice,
        qty: 1,
        unit: SellUnit.strip,
        unitsPerBox: product.unitsPerBox,
        unitsPerStrip: product.unitsPerStrip,
        category: product.category,
      ),
    ]);
    final sale = await SaleRepository(db: db).createSale(
      cart,
      paymentMethod: 'cash',
      paid: cart.subtotal,
      userName: 'اختبار التطبيق',
      branchId: 1003,
      totalOverride: cart.subtotal,
      customerId: customerId,
    );

    final pendingBefore = (await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status='pending'")).first['c'];
    // ignore: avoid_print
    print('PENDING BEFORE BACKUP: $pendingBefore');
    expect((pendingBefore as num).toInt(), greaterThanOrEqualTo(2));

    // نسخة احتياطية
    final service = BackupService(databasePath: dbPath, backupDir: backupDir);
    final info = await service.create();
    // ignore: avoid_print
    print('BACKUP: ${info.fileName} size=${info.sizeLabel}');
    expect(File(info.path).existsSync(), isTrue);
    expect(info.bytes, greaterThan(0));

    // «فقدان البيانات»: بنمسح الفواتير والعميل والطابور
    await db.delete('sales');
    await db.delete('sale_items');
    await db.delete('customers');
    await db.delete('outbox');
    await db.close();

    final checkDb = await databaseFactoryFfi.openDatabase(dbPath, options: OpenDatabaseOptions(singleInstance: false));
    final emptyCount = (await checkDb.rawQuery('SELECT COUNT(*) AS c FROM sales')).first['c'];
    await checkDb.close();
    // ignore: avoid_print
    print('SALES AFTER WIPE: $emptyCount');
    expect((emptyCount as num).toInt(), 0);

    // استعادة
    await service.restore(info.path);
    db = await databaseFactoryFfi.openDatabase(dbPath, options: OpenDatabaseOptions(singleInstance: false));
    final restoredSales = await db.query('sales');
    final restoredCustomers = await db.query('customers', where: 'phone = ?', whereArgs: ['0102$suffix']);
    final restoredOutbox =
        await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status='pending'");
    // ignore: avoid_print
    print('RESTORED: sales=${restoredSales.length} customers=${restoredCustomers.length} '
        'pending=${restoredOutbox.first['c']}');
    expect(restoredSales.where((r) => (r['id'] as num).toInt() == sale.saleId).length, 1);
    expect(restoredCustomers.length, 1);
    expect((restoredOutbox.first['c'] as num).toInt(), pendingBefore.toInt());

    // المزامنة بعد الاستعادة: مرة واحدة بس
    final first = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH #1: pushed=${first.pushed} failed=${first.failed} pending=${first.pending}');
    if (first.failed > 0) {
      for (final row in await db.query('outbox', where: "status <> 'done'")) {
        // ignore: avoid_print
        print('  LEFT ${row['entity']}/${row['status']} err=${row['last_error'] ?? ''}');
      }
    }
    expect(first.failed, 0);
    expect(first.pending, 0);

    final second = await SyncEngine(api: api, db: db).push();
    // ignore: avoid_print
    print('PUSH #2: pushed=${second.pushed}');
    expect(second.pushed, 0);

    final custRes = await api.raw('GET', '/api/customers');
    final rows = ((custRes['rows'] as List?) ?? const []).whereType<Map>();
    // ignore: avoid_print
    print('SERVER CUSTOMERS MATCH: ${rows.where((r) => '${r['phone']}' == '0102$suffix').length}');
    expect(rows.where((r) => '${r['phone']}' == '0102$suffix').length, 1);

    await db.close();
    await dir.delete(recursive: true);
  });
}
