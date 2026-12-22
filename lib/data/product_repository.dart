import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'local_db.dart';
import 'product_models.dart';
import 'stock_math.dart';

import 'auto_sync.dart';

/// صف جاهز للعرض: صنف + رصيده وحالته.
class ProductRow {
  const ProductRow({required this.product, required this.batches});

  final Product product;
  final List<Batch> batches;

  double get sellable => StockMath.sellableStrips(batches.map((b) => b.toLike()));
  double get total => StockMath.totalStrips(batches.map((b) => b.toLike()));
  StockState get state =>
      StockMath.stateOf(batches.map((b) => b.toLike()), minStrips: product.minStrips);
  List<Batch> get fefo =>
      StockMath.fefoOrder(batches.map((b) => b.toLike()))
          .map((like) => batches.firstWhere((b) => b.id == like.id))
          .toList();
}

/// فلتر قائمة الأصناف.
enum ProductFilter { all, available, low, out, nearExpiry }

/// مستودع الأصناف — كل كتابة بتتم محليًا الأول ومعاها سطر في طابور المزامنة.
class ProductRepository {
  ProductRepository({Database? db}) : _injected = db;

  final Database? _injected;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  Future<List<ProductRow>> list({String query = '', ProductFilter filter = ProductFilter.all}) async {
    final db = await _db;
    if (db == null) return const [];
    final q = query.trim();
    final where = <String>['is_active = 1'];
    final args = <Object?>[];
    if (q.isNotEmpty) {
      where.add('(name LIKE ? OR barcode LIKE ? OR active_ingredient LIKE ? OR company LIKE ?)');
      final like = '%$q%';
      args.addAll([like, like, like, like]);
    }
    final rows = await db.query('products', where: where.join(' AND '), whereArgs: args, orderBy: 'name COLLATE NOCASE');
    final result = <ProductRow>[];
    for (final r in rows) {
      final product = Product.fromDb(r);
      final batches = await batchesFor(product.id!, db: db);
      result.add(ProductRow(product: product, batches: batches));
    }
    if (filter == ProductFilter.all) return result;
    return result.where((row) {
      switch (filter) {
        case ProductFilter.available:
          return row.state == StockState.available;
        case ProductFilter.low:
          return row.state == StockState.low;
        case ProductFilter.out:
          return row.state == StockState.out || row.state == StockState.expiredOnly;
        case ProductFilter.nearExpiry:
          return row.batches.any((b) => StockMath.isNearExpiry(b.toLike()));
        case ProductFilter.all:
          return true;
      }
    }).toList();
  }

  /// أسعار الفرع لكل صنف: serverId → (سعر العلبة، سعر الشريط).
  Future<Map<int, ({double box, double strip})>> branchPrices(int? branchId) async {
    final db = await _db;
    if (db == null || branchId == null) return const {};
    final rows = await db.query('branch_prices', where: 'branch_id = ?', whereArgs: [branchId]);
    return {
      for (final r in rows)
        (r['product_id'] as num).toInt(): (
          box: (r['price_box'] as num?)?.toDouble() ?? 0,
          strip: (r['price_strip'] as num?)?.toDouble() ?? 0,
        ),
    };
  }

  Future<Product?> byId(int id) async {
    final db = await _db;
    if (db == null) return null;
    final rows = await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Product.fromDb(rows.first);
  }

  Future<Product?> byBarcode(String barcode) async {
    final db = await _db;
    if (db == null) return null;
    final rows = await db.query('products', where: 'barcode = ?', whereArgs: [barcode.trim()], limit: 1);
    return rows.isEmpty ? null : Product.fromDb(rows.first);
  }

  Future<List<Batch>> batchesFor(int productId, {Database? db}) async {
    final database = db ?? await _db;
    if (database == null) return const [];
    final rows = await database.query('batches', where: 'product_id = ?', whereArgs: [productId]);
    return rows.map(Batch.fromDb).toList();
  }

  /// حفظ صنف (إضافة أو تعديل) — محليًا + طابور المزامنة في نفس الترانزاكشن.
  Future<int> saveProduct(Product product) async {
    final db = await _db;
    if (db == null) return -1;
    return db.transaction((txn) async {
      final data = product.toDb();
      int id;
      final isNew = product.id == null;
      if (isNew) {
        id = await txn.insert('products', data);
      } else {
        id = product.id!;
        await txn.update('products', data, where: 'id = ?', whereArgs: [id]);
      }
      await _enqueue(txn, entity: 'product', op: isNew ? 'create' : 'update', localId: id,
          payload: {...product.copyWith(id: id).toApi(), 'local_id': id});      AutoSync.instance.kick();
      return id;
    });

  }

  /// إضافة/تعديل تشغيلة.
  Future<int> saveBatch(Batch batch) async {
    final db = await _db;
    if (db == null) return -1;
    return db.transaction((txn) async {
      final data = batch.toDb();
      int id;
      final isNew = batch.id == null;
      if (isNew) {
        id = await txn.insert('batches', data);
      } else {
        id = batch.id!;
        await txn.update('batches', data, where: 'id = ?', whereArgs: [id]);
      }
      await _enqueue(txn, entity: 'batch', op: isNew ? 'create' : 'update', localId: id,
          payload: {
            ...batch.copyWith(id: id).toApi(),
            'local_id': id,
            // معرّف الصنف المحلي — المزامنة بتحوّله لمعرّف السيرفر وقت الإرسال.
            'local_product_id': batch.productId,
            'product_id': null,
          });      AutoSync.instance.kick();
      return id;
    });

  }

  Future<void> deleteBatch(int batchId) async {
    final db = await _db;
    if (db == null) return;
    await db.transaction((txn) async {
      final rows = await txn.query('batches', where: 'id = ?', whereArgs: [batchId], limit: 1);
      await txn.delete('batches', where: 'id = ?', whereArgs: [batchId]);
      if (rows.isNotEmpty) {
        final b = Batch.fromDb(rows.first);
        await _enqueue(txn, entity: 'batch', op: 'delete', localId: batchId,
            payload: {'id': b.serverId, 'local_id': batchId});
      }
    });
      AutoSync.instance.kick();
  }

  /// أرشفة صنف (مش حذف نهائي — الفواتير القديمة محتاجاه).
  Future<void> archiveProduct(int productId) async {
    final db = await _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.update('products', {'is_active': 0, 'updated_at': DateTime.now().toIso8601String()},
          where: 'id = ?', whereArgs: [productId]);
      final rows = await txn.query('products', where: 'id = ?', whereArgs: [productId], limit: 1);
      if (rows.isNotEmpty) {
        final p = Product.fromDb(rows.first);
        await _enqueue(txn, entity: 'product', op: 'update', localId: productId,
            payload: {...p.toApi(), 'is_active': 0, 'local_id': productId});
      }
    });
      AutoSync.instance.kick();
  }

  /// بدائل الصنف: بنفس المادة الفعالة، أو اللي المستخدم ربطهم يدويًا.
  Future<List<ProductRow>> substitutesFor(Product product) async {
    final db = await _db;
    if (db == null) return const [];
    final linked = await db.query('substitutes', where: 'product_id = ?', whereArgs: [product.id]);
    final ids = linked.map((r) => (r['substitute_id'] as num).toInt()).toSet();
    final result = <ProductRow>[];
    for (final id in ids) {
      if (id == product.id) continue;
      final p = await byId(id);
      if (p == null || !p.isActive) continue;
      result.add(ProductRow(product: p, batches: await batchesFor(id)));
    }
    if (result.isNotEmpty) return result;

    // مفيش ربط يدوي → اقترح نفس المادة الفعالة.
    final ingredient = product.activeIngredient.trim();
    if (ingredient.isEmpty) return const [];
    final rows = await db.query('products',
        where: 'is_active = 1 AND id != ? AND active_ingredient = ?',
        whereArgs: [product.id, ingredient],
        orderBy: 'name COLLATE NOCASE',
        limit: 12);
    for (final r in rows) {
      final p = Product.fromDb(r);
      result.add(ProductRow(product: p, batches: await batchesFor(p.id!)));
    }
    return result;
  }

  Future<void> linkSubstitute(int productId, int substituteId) async {
    final db = await _db;
    if (db == null) return;
    await db.transaction((txn) async {
      final exists = await txn.query('substitutes',
          where: 'product_id = ? AND substitute_id = ?', whereArgs: [productId, substituteId], limit: 1);
      if (exists.isNotEmpty) return;
      await txn.insert('substitutes', {'product_id': productId, 'substitute_id': substituteId});
      await _enqueue(txn, entity: 'substitute', op: 'create', localId: productId,
          payload: {'product_id': productId, 'substitute_id': substituteId});
    });
      AutoSync.instance.kick();
  }

  /// عدد سطور المزامنة المعلّقة (للتنبيه في الشريط العلوي).
  Future<int> pendingCount() async {
    final db = await _db;
    if (db == null) return 0;
    final rows = await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'");
    return (rows.first['c'] as num?)?.toInt() ?? 0;
  }

  static Future<void> _enqueue(
    DatabaseExecutor txn, {
    required String entity,
    required String op,
    required int localId,
    required Map<String, Object?> payload,
  }) async {
    await txn.insert('outbox', {
      'entity': entity,
      'op': op,
      'local_id': localId,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }
}
