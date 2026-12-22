
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/inventory_math.dart';
import 'package:pharmacy_native/data/inventory_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ShortageInput s(String name, int stock, int min, {int perBox = 10, int sold = 0}) =>
    ShortageInput(productId: name.hashCode, name: name, stockStrips: stock, minStockStrips: min, stripsPerBox: perBox, sold30: sold);

void main() {
  group('حساب النواقص', () {
    test('الصنف تحت الحد بيدخل النواقص', () {
      expect(s('أ', 3, 5).isShortage, isTrue);
      expect(s('ب', 9, 5).isShortage, isFalse);
    });

    test('الترتيب بالأشد نقصًا ثم الأكثر مبيعًا', () {
      final list = InventoryMath.shortages([
        s('صغير', 4, 5),
        s('كبير', 0, 10),
        s('نفس النقص مبيعات أعلى', 0, 10, sold: 50),
        s('مش ناقص', 20, 5),
      ]);
      expect(list.first.name, 'نفس النقص مبيعات أعلى');
      expect(list.map((e) => e.name), isNot(contains('مش ناقص')));
    });

    test('اقتراح الشراء بالعلب', () {
      expect(s('أ', 0, 10, perBox: 10).suggestedBoxes, 2);   // (20-0)/10
      expect(s('ب', 15, 10, perBox: 10).suggestedBoxes, 1);  // (20-15)/10 → 1
      expect(s('ج', 0, 3, perBox: 20).suggestedBoxes, 1);    // (6)/20 → 1
    });

    test('إجمالي العلب', () {
      expect(InventoryMath.totalBoxes([s('أ', 0, 10), s('ب', 0, 10)]), 4);
    });

    test('التحقق من كمية التحويل', () {
      expect(InventoryMath.validateTransfer(available: 10, qty: 5), isNull);
      expect(InventoryMath.validateTransfer(available: 10, qty: 11), contains('10'));
      expect(InventoryMath.validateTransfer(available: 10, qty: 0), contains('أكبر من صفر'));
    });
  });

  group('بودي الـAPI', () {
    test('طلب تحويل بالشكل اللي السيرفر بيقبله', () {
      final payload = InventoryRepository.transferPayload(
        fromBranchId: 1003,
        toBranchId: 1004,
        note: 'نقل',
        items: const [TransferItem(productId: 2001, productName: 'أ', qtyStrips: 3)],
      );
      expect(payload['from_branch_id'], 1003);
      expect(payload['to_branch_id'], 1004);
      expect((payload['items'] as List).first, {'product_id': 2001, 'qty_strips': 3});
    });

    test('طلب شراء بالعلب', () {
      final payload = InventoryRepository.purchaseOrderPayload(
        supplierId: 7,
        items: const [PurchaseOrderItem(productId: 2001, qtyBoxes: 5, costBox: 120, batchNo: 'B1', expiryDate: '2027-01-01')],
      );
      expect(payload['supplier_id'], 7);
      final item = (payload['items'] as List).first as Map;
      expect(item['qty_boxes'], 5);
      expect(item['cost_box'], 120);
    });
  });

  group('مزامنة التحويلات', () {
    test('إنشاء/اعتماد/رفض + طلب شراء', () {
      expect(SyncEngine.buildRequest('transfer', 'create', {}).path, '/api/transfers');
      expect(SyncEngine.buildRequest('transfer_approve', 'create', {'transfer_id': 5}).path,
          '/api/transfers/5/approve');
      expect(SyncEngine.buildRequest('transfer_reject', 'create', {'transfer_id': 6}).path,
          '/api/transfers/6/reject');
      expect(SyncEngine.buildRequest('transfer_ship', 'create', {'transfer_id': 7}).path,
          '/api/transfers/7/ship');
      expect(SyncEngine.buildRequest('transfer_receive', 'create', {'transfer_id': 8}).path,
          '/api/transfers/8/receive');
      expect(SyncEngine.buildRequest('purchase_order', 'create', {}).path, '/api/purchase-orders');
    });
  });

  group('تحويل حقيقي على قاعدة البيانات', () {
    sqfliteFfiInit();
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('الاعتماد بينقل الكمية من فرع لفرع ويسجل مزامنة', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'صنف تحويل', priceStrip: 10));
      await products.saveBatch(Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-05-01', qtyStrips: 10, branchId: 1003));

      final inv = InventoryRepository(db: db);
      final transferId = await inv.createTransfer(
        fromBranchId: 1003,
        toBranchId: 1004,
        items: [TransferItem(productId: pid, productName: 'صنف تحويل', qtyStrips: 4)],
      );
      expect(transferId, greaterThan(0));

      await inv.approveTransfer(transferId);
      await inv.shipTransfer(transferId);
      await inv.receiveTransfer(transferId);

      final source = await db.query('batches', where: 'product_id = ? AND branch_id = ?', whereArgs: [pid, 1003]);
      final target = await db.query('batches', where: 'product_id = ? AND branch_id = ?', whereArgs: [pid, 1004]);
      expect((source.first['qty_strips'] as num).toInt(), 6);
      expect((target.first['qty_strips'] as num).toInt(), 4);

      final outbox = await db.query('outbox');
      expect(outbox.map((r) => r['entity']), contains('transfer'));
      final transferRow = (await db.query('transfers', where: 'id = ?', whereArgs: [transferId])).first;
      expect(transferRow['status'], 'received');
    });

    test('الاستلام مرتين مايحركش الكمية مرتين', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'صنف مكرر', priceStrip: 10));
      await products.saveBatch(Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-05-01', qtyStrips: 10, branchId: 1003));

      final inv = InventoryRepository(db: db);
      final transferId = await inv.createTransfer(
        fromBranchId: 1003,
        toBranchId: 1004,
        items: [TransferItem(productId: pid, productName: 'صنف مكرر', qtyStrips: 4)],
      );
      await inv.approveTransfer(transferId);
      await inv.shipTransfer(transferId);
      await inv.receiveTransfer(transferId);
      // استلام تاني بالغلط (ضغطة مكررة)
      await inv.receiveTransfer(transferId);

      final source = await db.query('batches', where: 'product_id = ? AND branch_id = ?', whereArgs: [pid, 1003]);
      final target = await db.query('batches', where: 'product_id = ? AND branch_id = ?', whereArgs: [pid, 1004]);
      expect((source.first['qty_strips'] as num).toInt(), 6, reason: 'الخصم مرة واحدة');
      expect(target.fold<num>(0, (s, r) => s + (r['qty_strips'] as num)).toInt(), 4,
          reason: 'الإضافة مرة واحدة');
      final receives = await db.query('outbox', where: "entity = 'transfer_receive'");
      expect(receives.length, lessThanOrEqualTo(1));
    });

    test('الاستلام قبل الشحن بيترفض', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'صنف', priceStrip: 10));
      await products.saveBatch(Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-05-01', qtyStrips: 10, branchId: 1003));
      final inv = InventoryRepository(db: db);
      final transferId = await inv.createTransfer(
        fromBranchId: 1003,
        toBranchId: 1004,
        items: [TransferItem(productId: pid, productName: 'صنف', qtyStrips: 2)],
      );
      await expectLater(inv.receiveTransfer(transferId), throwsA(isA<StateError>()));
    });

    test('النواقص بتتحسب برصيد فرع السيرفر لو مفيش تشغيلات محلية', () async {
      final products = ProductRepository(db: db);
      final low = await products.saveProduct(Product(name: 'ناقص', priceStrip: 10, minStrips: 20));
      await db.update('products', {'stock_strips': 5, 'server_id': 700}, where: 'id = ?', whereArgs: [low]);
      final ok = await products.saveProduct(Product(name: 'متوفر', priceStrip: 10, minStrips: 20));
      await db.update('products', {'stock_strips': 40, 'server_id': 701}, where: 'id = ?', whereArgs: [ok]);

      final shortages = await InventoryRepository(db: db).shortages(branchId: 1003);
      expect(shortages.map((s) => s.name), contains('ناقص'));
      expect(shortages.map((s) => s.name), isNot(contains('متوفر')));
      expect(shortages.firstWhere((s) => s.name == 'ناقص').stockStrips, 5);
    });

    test('التحويل بيرفض لو رصيد المصدر مش كفاية', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'قليل', priceStrip: 10));
      await products.saveBatch(Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-05-01', qtyStrips: 2, branchId: 1003));

      final inv = InventoryRepository(db: db);
      final id = await inv.createTransfer(
        fromBranchId: 1003,
        toBranchId: 1004,
        items: [TransferItem(productId: pid, productName: 'قليل', qtyStrips: 5)],
      );
      await inv.approveTransfer(id);
      await inv.shipTransfer(id);
      await expectLater(inv.receiveTransfer(id), throwsA(isA<StateError>()));
      final source = await db.query('batches', where: 'product_id = ? AND branch_id = ?', whereArgs: [pid, 1003]);
      expect((source.first['qty_strips'] as num).toInt(), 2, reason: 'مفيش خصم نصفي');
    });

    test('نفس الفرع مصدر وهدف بيترفض', () async {
      final inv = InventoryRepository(db: db);
      await expectLater(
        inv.createTransfer(fromBranchId: 1003, toBranchId: 1003, items: const []),
        throwsA(isA<StateError>()),
      );
    });
  });

}
