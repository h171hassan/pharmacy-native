import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';
import 'pharmacy_code.dart';
import 'product_models.dart';
import 'stock_math.dart';
import 'sync_cursor.dart';

import 'auto_sync.dart';

/// صف جاهز للعرض: صنف + رصيده وحالته.
class ProductRow {
  const ProductRow({required this.product, required this.batches});

  final Product product;
  final List<Batch> batches;

  /// المتاح للبيع: تشغيلات الجهاز، ولو مفيش تشغيلات محلية بناخد رصيد
  /// السيرفر اللي اتسحب في الكاش (stock_strips) — عشان الكارت ما يقولش
  /// «مخزون صفر» والسيرفر شايف رصيد.
  double get sellable {
    final local = StockMath.sellableStrips(batches.map((b) => b.toLike()));
    if (local > 0) return local;
    return product.stockStrips > 0 ? product.stockStrips : 0;
  }
  double get total {
    final local = StockMath.totalStrips(batches.map((b) => b.toLike()));
    if (local > 0) return local;
    return product.stockStrips > 0 ? product.stockStrips : 0;
  }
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
  ProductRepository({Database? db, this.api}) : _injected = db;

  final Database? _injected;

  /// لو موجود، بيستخدمه لبدائل الصنف من السيرفر (نفس المادة الفعالة).
  ApiClient? api;

  /// حالة الصنف بالنسبة لآخر كتالوج اتسحب من السيرفر:
  /// `on` موجود، `removed` اتشال من السيرفر، `unsynced` لسه ما اترفعش.
  Future<String> serverState(int productId) async {
    final db = await _db;
    if (db == null) return 'on';
    try {
      final rows = await db.query('products',
          columns: ['server_id', 'on_server'], where: 'id = ?', whereArgs: [productId], limit: 1);
      if (rows.isEmpty) return 'on';
      final serverId = (rows.first['server_id'] as num?)?.toInt();
      final onServer = (rows.first['on_server'] as num?)?.toInt() ?? 1;
      if (onServer == 0) return 'removed';
      if (serverId == null) return 'unsynced';
      return 'on';
    } catch (_) {
      return 'on';
    }
  }

  /// تأكيد حالة الصنف من السيرفر نفسه — بيتنده لما العلم المحلي يقول «اتشال».
  ///
  /// العلم المحلي (`on_server`) ممكن يبقى قديم أو غلط (سحب ناقص/صنف اتوقف على
  /// جهاز تاني)، فممنوع نمنع صرف صنف موجود بسبب علم محلي. بيرجع:
  /// `on` (السيرفر شايفه مفعّل واتصلح محليًا) · `inactive` (متوقف على السيرفر)
  /// · `missing` (مش موجود عند السيرفر) · `unknown` (مفيش اتصال).
  Future<String> verifyOnServer(int productId) async {
    final db = await _db;
    if (db == null) return 'unknown';
    List<Map<String, Object?>> rows;
    try {
      rows = await db.query('products',
          columns: ['server_id', 'barcode', 'name'], where: 'id = ?', whereArgs: [productId], limit: 1);
    } catch (_) {
      return 'unknown';
    }
    if (rows.isEmpty) return 'missing';
    final serverId = (rows.first['server_id'] as num?)?.toInt();
    final barcode = (rows.first['barcode'] ?? '').toString().trim();
    final name = (rows.first['name'] ?? '').toString().trim();
    final ApiClient client;
    try {
      client = api ?? await ApiClient.fromSettings();
    } catch (_) {
      return 'unknown';
    }
    try {
      final res = await client.raw('GET', '/api/products', query: {
        'all': '1',
        'include_inactive': '1',
        if (barcode.isNotEmpty) 'q': barcode,
        if (barcode.isEmpty && name.isNotEmpty) 'q': name,
      });
      final list = (res['rows'] as List?) ?? (res['products'] as List?) ?? const [];
      for (final raw in list) {
        if (raw is! Map) continue;
        final id = (raw['id'] as num?)?.toInt();
        final active = raw['active'];
        final isActive = active == null || active == 1 || active == '1' || active == true;
        final matches = serverId != null
            ? id == serverId
            : (barcode.isNotEmpty
                ? (raw['barcode'] ?? '').toString().trim() == barcode
                : (raw['name'] ?? '').toString().trim() == name);
        if (!matches) continue;
        if (!isActive) return 'inactive';
        await db.update('products', {'on_server': 1}, where: 'id = ?', whereArgs: [productId]);
        return 'on';
      }
      return 'missing';
    } catch (_) {
      return 'unknown';
    }
  }

  /// السيرفر أكّد إن الصنف مش موجود خالص → بيتشال من قايمة الأصناف محليًا.
  /// بنعمل ده وقت البيع نفسه كمان (مش بس مع السحب) عشان الصنف ما يفضلش ظاهر
  /// برصيده ومستحيل يتباع لحد ما حد يفتكر يعمل تحديث للأصناف.
  Future<void> hideLocally(int productId) async {
    final db = await _db;
    if (db == null) return;
    try {
      await db.update('products', {'is_active': 0, 'on_server': 0},
          where: 'id = ?', whereArgs: [productId]);
    } catch (_) {
      // عمود ناقص في قاعدة قديمة — بنكمل.
    }
    // السحب التفاضلي مايعرفش إن الصنف اتمسح من السيرفر (المسح بيتم بـDELETE
    // نهائي من غير سطر في sync_changes)، فبنسقط مؤشر الأصناف عشان السحب الجاي
    // يبقى كامل ويشيل باقي الأصناف الشبح بنفسه.
    try {
      final client = await ApiClient.fromSettings();
      await SyncCursor.clearKind(db, 'products', tenant: client.tenantSlug);
    } catch (_) {
      // مفيش إعدادات/قاعدة — مش مشكلة، الصنف نفسه اتشال خلاص.
    }
  }

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  /// بدائل الصنف من السيرفر (نفس المادة الفعالة). بترجّع الصفوف جاهزة بالرصيد
  /// المحلي لو موجود، وبترجع فاضي لو السيرفر مش متاح — الشاشة بتستخدم البدائل
  /// المحلية كبديل في الحالة دي.
  Future<List<ProductRow>> alternatives(int serverId) async {
    final ApiClient client;
    try {
      client = api ?? await ApiClient.fromSettings();
    } catch (_) {
      return const [];
    }
    final res = await client.raw('GET', '/api/products/$serverId/alternatives');
    final rows = ((res['alternatives'] as List?) ?? const []).whereType<Map>().toList();
    if (rows.isEmpty) return const [];
    final db = await _db;
    final out = <ProductRow>[];
    for (final raw in rows) {
      final serverProduct = Product.fromApi(Map<String, dynamic>.from(raw));
      // بنربط بالصنف المحلي عشان الرصيد والتشغيلات تبقى من الداتابيز.
      Map<String, Object?>? local;
      if (db != null) {
        final found = await db.query('products', where: 'server_id = ?', whereArgs: [serverProduct.serverId], limit: 1);
        if (found.isNotEmpty) local = found.first;
      }
      final product = local == null ? serverProduct : Product.fromDb(local).copyWith(
            name: serverProduct.name,
            priceStrip: serverProduct.priceStrip,
            priceBox: serverProduct.priceBox,
            unitsPerBox: serverProduct.unitsPerBox,
            unitKind: serverProduct.unitKind,
            priceUnit: serverProduct.priceUnit,
            unitsPerStrip: serverProduct.unitsPerStrip,
            activeIngredient: serverProduct.activeIngredient,
            barcode: serverProduct.barcode,
          );
      final batches = product.id == null ? const <Batch>[] : await batchesFor(product.id!, db: db);
      out.add(ProductRow(product: product, batches: batches));
    }
    return out;
  }

  /// صفحة أصناف للكاشير: الأصناف اللي عليها مخزون الأول، وبعدها اللي مخزونه صفر،
  /// مع بحث اختياري. بترجّع [limit] صنف بداية من [offset] — للتحميل بالتدريج.
  Future<List<ProductRow>> page({String query = '', int offset = 0, int limit = 30, int? branchId}) async {
    final db = await _db;
    if (db == null) return const [];
    final q = query.trim();
    final args = <Object?>[];
    var filterSql = 'p.is_active = 1';
    if (q.isNotEmpty) {
      filterSql += ' AND (p.name LIKE ? OR p.barcode LIKE ? OR p.active_ingredient LIKE ? OR p.company LIKE ?)';
      final like = '%$q%';
      args.addAll([like, like, like, like]);
    }
    final rows = await db.rawQuery('''
      SELECT p.*, COALESCE((SELECT SUM(b.qty_strips) FROM batches b WHERE b.product_id = p.id), 0) AS stock_sum
      FROM products p
      WHERE $filterSql
      ORDER BY (stock_sum > 0) DESC, p.name COLLATE NOCASE
      LIMIT ? OFFSET ?
    ''', [...args, limit, offset]);
    if (rows.isEmpty) return const [];
    final products = rows.map(Product.fromDb).toList();
    final ids = products.map((p) => p.id).whereType<int>().toList();
    final batchRows = ids.isEmpty
        ? const <Map<String, Object?>>[]
        : await db.query('batches', where: 'product_id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
    final byProduct = <int, List<Batch>>{};
    for (final row in batchRows) {
      final batch = Batch.fromDb(row);
      byProduct.putIfAbsent(batch.productId, () => []).add(batch);
    }
    return [
      for (final product in products)
        ProductRow(
          product: product,
          // رصيد الفرع الحالي بس — البيع من فرع مايخصمش من فرع تاني.
          batches: (byProduct[product.id] ?? const [])
              .where((b) => branchId == null || b.branchId == null || b.branchId == branchId)
              .toList(),
        ),
    ];
  }

  Future<List<ProductRow>> list({String query = '', ProductFilter filter = ProductFilter.all, int? branchId}) async {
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
      final all = await batchesFor(product.id!, db: db);
      final batches = branchId == null
          ? all
          : all.where((b) => b.branchId == null || b.branchId == branchId).toList();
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
  /// رصيد كل فرع لصنف أو أكتر: productId → {branchId: شرائط}.
  /// بيستخدمه الكاشير عشان يقول «متوفر في فرع كذا» لما رصيد فرعه صفر.
  Future<Map<int, Map<int, double>>> stockByBranch(List<int> productIds) async {
    final db = await _db;
    if (db == null || productIds.isEmpty) return const {};
    final placeholders = List.filled(productIds.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT product_id, branch_id, SUM(qty_strips) AS q FROM batches '
      'WHERE product_id IN ($placeholders) AND branch_id IS NOT NULL GROUP BY product_id, branch_id',
      productIds,
    );
    final out = <int, Map<int, double>>{};
    for (final row in rows) {
      final productId = (row['product_id'] as num?)?.toInt();
      final branchId = (row['branch_id'] as num?)?.toInt();
      if (productId == null || branchId == null) continue;
      final qty = (row['q'] as num?)?.toDouble() ?? 0;
      if (qty <= 0) continue;
      out.putIfAbsent(productId, () => {})[branchId] = qty;
    }
    return out;
  }

  /// رصيد الأصناف في كل الفروع من السيرفر (/api/branches-stock).
  /// بيرجّع: معرّف الصنف → [(معرّف الفرع، اسم الفرع، شرائط)].
  Future<Map<int, List<({int branchId, String branch, double qty})>>> stockByBranchFromServer(
      {ApiClient? api}) async {
    final cached = await LocalDb.get('branch_stock_cache_v2');
    Map<int, List<({int branchId, String branch, double qty})>> fromCache() {
      if (cached == null || cached.isEmpty) return const {};
      try {
        final decoded = jsonDecode(cached) as Map;
        return {
          for (final e in decoded.entries)
            int.parse('${e.key}'): [
              for (final row in (e.value as List))
                (
                  branchId: ((row as Map)['branch_id'] as num?)?.toInt() ?? 0,
                  branch: '${row['branch']}',
                  qty: (row['qty'] as num?)?.toDouble() ?? 0,
                ),
            ],
        };
      } catch (_) {
        return const {};
      }
    }

    final client = api ?? await ApiClient.fromSettings();
    try {
      final res = await client.raw('GET', '/api/branches-stock');
      final rows = ((res['rows'] ?? res['stock'] ?? res['branch_stock']) as List?) ?? const [];
      final out = <int, List<({int branchId, String branch, double qty})>>{};
      for (final raw in rows.whereType<Map>()) {
        final productId = (raw['product_id'] as num?)?.toInt();
        final branchId = (raw['branch_id'] as num?)?.toInt() ?? 0;
        final branch = '${raw['branch_name'] ?? ''}'.trim();
        // السيرفر بيبعت `stock_valid` (صالح بس) و`stock` (فيه منتهي الصلاحية)،
        // وبعض الردود بتسميها qty_strips/qty — بنفضّل الصالح دايمًا.
        final rawQty = raw['stock_valid'] ?? raw['stock'] ?? raw['qty_strips'] ?? raw['qty'];
        final qty = (rawQty as num?)?.toDouble() ?? double.tryParse('${rawQty ?? ''}') ?? 0;
        if (productId == null || branch.isEmpty) continue;
        out.putIfAbsent(productId, () => []).add((branchId: branchId, branch: branch, qty: qty));
      }
      if (out.isNotEmpty) {
        final encoded = {
          for (final e in out.entries)
            '${e.key}': [
              for (final v in e.value) {'branch_id': v.branchId, 'branch': v.branch, 'qty': v.qty},
            ],
        };
        await LocalDb.set('branch_stock_cache_v2', jsonEncode(encoded));
      }
      return out;
    } catch (_) {
      return fromCache();
    }
  }

  /// أسماء الفروع (كاش محلي) — بتتسحب من /api/branches مرة واحدة.
  Future<Map<int, String>> branchNames({ApiClient? api}) async {
    final cached = await LocalDb.get('branch_names_cache');
    if (cached != null && cached.isNotEmpty) {
      try {
        final decoded = jsonDecode(cached) as Map;
        return {for (final e in decoded.entries) int.parse('${e.key}'): '${e.value}'};
      } catch (_) {
        // كاش قديم تالف — بنسحبه تاني.
      }
    }
    final client = api ?? await ApiClient.fromSettings();
    try {
      final res = await client.raw('GET', '/api/branches');
      final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
      final map = {
        for (final r in rows)
          if ((r['id'] as num?) != null) (r['id'] as num).toInt(): '${r['name'] ?? ''}',
      };
      if (map.isNotEmpty) await LocalDb.set('branch_names_cache', jsonEncode(map));
      return map;
    } catch (_) {
      return const {};
    }
  }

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
      var data = product.toDb();
      int id;
      final isNew = product.id == null;
      if (isNew && product.barcode.trim().isEmpty) {
        // باركود الصنف الجديد بيتولّد محليًا بنفس بادئة كود الصيدلية.
        final code = await PharmacyCode.nextBarcode(txn);
        data = {...data, 'barcode': code};
        product = product.copyWith(barcode: code);
      }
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
