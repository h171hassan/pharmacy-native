import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';
import 'party_models.dart';
import 'product_models.dart';
import 'update_service.dart';
import 'pricing_math.dart';
import '../app/i18n.dart';

/// نتيجة سحب البيانات من السيرفر للتطبيق.
class PullReport {
  const PullReport({this.products = 0, this.batches = 0, this.error});

  final int products;
  final int batches;
  final String? error;

  String get summary => error != null
      ? trf('تعذر السحب: {error}', {'error': error})
      : trf('اتسحب {products} صنف و{batches} تشغيلة',
          {'products': products, 'batches': batches});
}

/// سحب بيانات النظام (أصناف/تشغيلات) من السيرفر للقاعدة المحلية.
///
/// القاعدة: السيرفر هو المصدر في القراءة. أي صنف موجود عندنا ومش متزامن
/// (فيه تعديل محلي مستني في الطابور) مش بنكتب فوقه — عشان ما نضيعش شغل المستخدم.
class CatalogSync {
  CatalogSync({required this.api, Database? db}) : _injected = db;

  final ApiClient api;
  final Database? _injected;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  Future<PullReport> pullAll() async {
    final db = await _db;
    if (db == null) return PullReport(error: tr('قاعدة البيانات المحلية مش متاحة'));
    try {
      final boot = await api.bootstrap();
      // إعلان التحديث ممكن يجي جوه bootstrap كمان.
      UpdateService.captureBootstrap(boot);
      // القائمة الكاملة من /api/products — bootstrap بيرجّع المفعّل بس (وبعض
      // الحقول ناقصة)، فبنستخدمه كخطة بديلة لو المسار الكامل فشل.
      var productRows = _asList(boot['products']) ?? const <dynamic>[];
      String? productsError;
      try {
        // ?all=1 عشان السيرفر ما يفلترش على فرع واحد (العقد الجديد).
        final full = await api.raw('GET', '/api/products', query: {'all': '1'});
        final rows = _asList(full['rows']) ??
            _asList(full['products']) ??
            _asList(full['data']) ??
            _asList(full['items']);
        if (rows != null && rows.isNotEmpty) productRows = rows;
      } catch (e) {
        productsError = '$e';
      }
      // هل الليستة دي كتالوج كامل من /api/products؟ ساعتها بس نعلّم
      // الأصناف اللي مش موجودة فيها إنها اتشالت من السيرفر.
      final fullCatalog = productsError == null && productRows.isNotEmpty;
      final products = await _upsertProducts(db, productRows, pruneMissing: fullCatalog);
      if (products == 0) {
        return PullReport(
          products: 0,
          error: productsError ?? tr('السيرفر رجّع قائمة أصناف فاضية'),
        );
      }
      var batches = 0;
      try {
        final res = await api.raw('GET', '/api/batches');
        batches = await _upsertBatches(db, (res['rows'] as List?) ?? (res['batches'] as List?) ?? const []);
      } catch (_) {
        // مسار التشغيلات مش موجود؟ الأصناف لوحدها كفاية في الأول.
      }
      // العملاء والموردون من مساراتهم الكاملة — bootstrap بيرجع عيّنة بس.
      var customers = (boot['customers'] as List?) ?? const [];
      var suppliers = (boot['suppliers'] as List?) ?? const [];
      try {
        final c = await api.raw('GET', '/api/customers');
        customers = (c['rows'] as List?) ?? customers;
      } catch (_) {}
      try {
        final s = await api.raw('GET', '/api/suppliers');
        suppliers = (s['rows'] as List?) ?? suppliers;
      } catch (_) {}
      // العروض وإعدادات التسعير: الإجمالي على السيرفر بيتحسب بالعروض
      // والضريبة والتقريب، فلازم التطبيق يحسب بنفس الطريقة.
      try {
        await _upsertOffers(db, (boot['offers'] as List?) ?? const []);
        final settings = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
        await db.insert(
          'app_meta',
          {
            'key': 'pricing_settings',
            'value': jsonEncode({
              'tax_rate': settings['tax_rate'] ?? 0,
              'tax_included': settings['tax_included'] ?? '0',
              'price_rounding': settings['price_rounding'] ?? 0,
            }),
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (_) {}
      // أسعار الفروع — الكاشير لازم يبيع بسعر فرعه، والسيرفر بيرفض أي سعر تاني.
      try {
        await _upsertBranchPrices(db, (boot['branch_prices'] as List?) ?? const []);
      } catch (_) {}
      await _upsertCustomers(db, customers);
      await _upsertSuppliers(db, suppliers);
      return PullReport(products: products, batches: batches);
    } on ApiException catch (e) {
      return PullReport(error: e.message);
    }
  }

  /// بيرجّع الليستة من أي شكل رد (list، أو {rows:[...]}، أو null).
  static List<dynamic>? _asList(Object? value) {
    if (value is List) return value;
    if (value is Map) {
      for (final key in const ['rows', 'products', 'data', 'items']) {
        final inner = value[key];
        if (inner is List) return inner;
      }
    }
    return null;
  }

  Future<int> _upsertProducts(Database db, List<dynamic> rows, {bool pruneMissing = false}) async {
    var count = 0;
    final seenServerIds = <int>{};
    for (final raw in rows) {
      if (raw is! Map) continue;
      final product = Product.fromApi(raw.cast<String, dynamic>());
      final serverId = product.serverId;
      if (serverId == null) continue;
      seenServerIds.add(serverId);

      final existing = await db.query('products', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('products', {...product.toDb(), 'on_server': 1});
        count++;
        continue;
      }
      final localId = (existing.first['id'] as num).toInt();
      final pending = await db.query('outbox',
          where: "entity = 'product' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
      if (pending.isNotEmpty) continue; // تعديل محلي مستني — منكتبش فوقه

      await db.update('products', {...product.toDb(), 'on_server': 1},
          where: 'id = ?', whereArgs: [localId]);
      count++;
    }
    // الأصناف اللي كانت متسحبة قبل كده وظهرت تاني بترجع 1 (فوق).
    // واللي مش في الكتالوج الجديد بتتعلم 0 — مش بتتمسح عشان تاريخ الفواتير.
    if (pruneMissing && seenServerIds.isNotEmpty) {
      final placeholders = List.filled(seenServerIds.length, '?').join(',');
      try {
        await db.rawUpdate(
          'UPDATE products SET on_server = 0 WHERE server_id IS NOT NULL '
          'AND server_id NOT IN ($placeholders)',
          seenServerIds.toList(),
        );
      } catch (_) {
        // عمود on_server مش موجود (قاعدة قديمة) — بنكمل من غير تعليم.
      }
    }
    return count;
  }

  Future<void> _upsertBranchPrices(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final branchId = (raw['branch_id'] as num?)?.toInt();
      final productId = (raw['product_id'] as num?)?.toInt();
      if (branchId == null || productId == null) continue;
      await db.insert(
        'branch_prices',
        {
          'branch_id': branchId,
          'product_id': productId,
          'price_box': _num(raw['price_box']),
          'price_strip': _num(raw['price_strip']),
          'updated_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> _upsertOffers(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final offer = Offer.fromApi(Map<String, dynamic>.from(raw));
      if (offer.id == null) continue;
      await db.insert(
        'offers',
        {...offer.toDb(), 'updated_at': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  static double _num(Object? v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim()) ?? 0;
  }

  Future<void> _upsertCustomers(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final customer = Customer.fromApi(raw.cast<String, dynamic>());
      final serverId = customer.serverId;
      if (serverId == null) continue;
      final existing = await db.query('customers', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('customers', customer.toDb());
      } else {
        final localId = (existing.first['id'] as num).toInt();
        final pending = await db.query('outbox',
            where: "entity = 'customer' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
        if (pending.isNotEmpty) continue;
        await db.update('customers', customer.toDb(), where: 'id = ?', whereArgs: [localId]);
      }
    }
  }

  Future<void> _upsertSuppliers(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final supplier = Supplier.fromApi(raw.cast<String, dynamic>());
      final serverId = supplier.serverId;
      if (serverId == null) continue;
      final existing = await db.query('suppliers', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('suppliers', supplier.toDb());
      } else {
        final localId = (existing.first['id'] as num).toInt();
        final pending = await db.query('outbox',
            where: "entity = 'supplier' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
        if (pending.isNotEmpty) continue;
        await db.update('suppliers', supplier.toDb(), where: 'id = ?', whereArgs: [localId]);
      }
    }
  }

  Future<int> _upsertBatches(Database db, List<dynamic> rows) async {
    var count = 0;
    for (final raw in rows) {
      if (raw is! Map) continue;
      final m = raw.cast<String, dynamic>();
      final serverId = (m['id'] as num?)?.toInt();
      final productServerId = (m['product_id'] as num?)?.toInt();
      if (serverId == null || productServerId == null) continue;

      final productRows =
          await db.query('products', where: 'server_id = ?', whereArgs: [productServerId], limit: 1);
      if (productRows.isEmpty) continue;
      final localProductId = (productRows.first['id'] as num).toInt();

      final batch = Batch(
        serverId: serverId,
        productId: localProductId,
        batchNo: (m['batch_no'] ?? '').toString(),
        expiryDate: (m['expiry_date'] ?? '').toString(),
        qtyStrips: (m['qty_strips'] as num?)?.toInt() ?? 0,
        costStrip: (m['cost_strip'] as num?)?.toDouble() ?? 0,
        bonusQty: (m['bonus_qty'] as num?)?.toInt() ?? 0,
        branchId: (m['branch_id'] as num?)?.toInt(),
        supplierId: (m['supplier_id'] as num?)?.toInt(),
      );

      final existing = await db.query('batches', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('batches', batch.toDb());
      } else {
        final localId = (existing.first['id'] as num).toInt();
        final pending = await db.query('outbox',
            where: "entity = 'batch' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
        if (pending.isNotEmpty) continue;
        await db.update('batches', batch.toDb(), where: 'id = ?', whereArgs: [localId]);
      }
      count++;
    }
    return count;
  }

  /// حفظ منتج محليًا من JSON خام (للاختبارات).
  static Map<String, dynamic> decode(String json) =>
      (jsonDecode(json) as Map).cast<String, dynamic>();
}
