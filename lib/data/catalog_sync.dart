import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'active_branch.dart';
import 'api_client.dart';
import 'local_db.dart';
import 'party_models.dart';
import 'product_models.dart';
import 'sync_cursor.dart';
import 'update_service.dart';
import 'pricing_math.dart';
import '../app/i18n.dart';

/// نتيجة المصالحة مع السيرفر.
class ReconcileReport {
  const ReconcileReport({
    this.added = 0,
    this.updated = 0,
    this.removed = 0,
    this.products = 0,
    this.batches = 0,
    this.pending = 0,
    this.pendingPreserved = true,
    this.error = '',
  });

  final int added;
  final int updated;
  final int removed;
  final int products;
  final int batches;

  /// عدد العمليات المستنية المزامنة اللي فضلت في الطابور.
  final int pending;
  final bool pendingPreserved;
  final String error;

  bool get ok => error.isEmpty;

  String get summary => ok
      ? trf('اتضاف {added} · اتصحح {updated} · اتشال {removed} · مستني مزامنة {pending}', {
          'added': '$added',
          'updated': '$updated',
          'removed': '$removed',
          'pending': '$pending',
        })
      : error;
}

/// نتيجة سحب البيانات من السيرفر للتطبيق.
class PullReport {
  const PullReport({
    this.products = 0,
    this.batches = 0,
    this.customers = 0,
    this.suppliers = 0,
    this.deleted = 0,
    this.incremental = false,
    this.since = '',
    this.error,
  });

  final int products;
  final int batches;
  final int customers;
  final int suppliers;

  /// عدد الصفوف اللي اتعلّمت محذوفة في السحب ده.
  final int deleted;

  /// السحب كان تفاضلي (السيرفر رجّع اللي اتغير بس) ولا كامل.
  final bool incremental;

  /// الوقت اللي اتسحب منه (فاضي في السحب الكامل).
  final String since;
  final String? error;

  /// إجمالي الصفوف اللي نزلت في السحب ده.
  int get rows => products + batches + customers + suppliers;

  String get summary => error != null
      ? trf('تعذر السحب: {error}', {'error': error})
      : incremental
          ? trf('سحب تفاضلي من {since}: {rows} صف و{deleted} محذوف',
              {'since': since, 'rows': '$rows', 'deleted': '$deleted'})
          : trf('سحب كامل: {rows} صف', {'rows': '$rows'});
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

  /// مصالحة مع السيرفر: بيسحب الكتالوج والأرصدة والتشغيلات والعملاء والموردين،
  /// بيضيف الناقص، بيصحح الأرقام والأسعار، وبيعلّم اللي اتشال من السيرفر —
  /// **من غير** ما يمسح العمليات المحلية غير المرفوعة (الطابور بيفضل زي ما هو).
  Future<ReconcileReport> reconcile() async {
    final db = await _db;
    if (db == null) return ReconcileReport(error: tr('قاعدة البيانات المحلية مش متاحة'));
    int count(List<Map<String, Object?>> rows) => rows.length;
    final before = count(await db.query('products', columns: ['id']));
    final pendingBefore = count(await db.query('outbox', where: "status = 'pending'", columns: ['id']));
    final pulled = await pullAll(serverWinsNumbers: true);
    if (pulled.error != null) {
      return ReconcileReport(error: pulled.error ?? '', pending: pendingBefore);
    }
    final after = count(await db.query('products', columns: ['id']));
    var removed = 0;
    try {
      final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM products WHERE on_server = 0');
      removed = (rows.first['c'] as num?)?.toInt() ?? 0;
    } catch (_) {}
    final added = after > before ? after - before : 0;
    final updated = pulled.products - added > 0 ? pulled.products - added : 0;
    final pendingAfter = count(await db.query('outbox', where: "status = 'pending'", columns: ['id']));
    return ReconcileReport(
      added: added,
      updated: updated,
      removed: removed,
      products: pulled.products,
      batches: pulled.batches,
      pending: pendingAfter,
      pendingPreserved: pendingBefore == pendingAfter,
    );
  }

  /// طلب بيرجع null بدل ما يرمي — عشان نجمع الطلبات مع بعض.
  static Future<Map<String, dynamic>?> _safe(Future<Map<String, dynamic>> Function() run) async {
    try {
      return await run();
    } catch (_) {
      return null;
    }
  }

  Future<PullReport> pullAll({bool serverWinsNumbers = false}) async {
    final db = await _db;
    if (db == null) return PullReport(error: tr('قاعدة البيانات المحلية مش متاحة'));
    try {
      final boot = await api.bootstrap();
      // إعلان التحديث ممكن يجي جوه bootstrap كمان.
      UpdateService.captureBootstrap(boot);
      // القائمة الكاملة من /api/products — bootstrap بيرجّع المفعّل بس (وبعض
      // الحقول ناقصة)، فبنستخدمه كخطة بديلة لو المسار الكامل فشل.
      var productRows = _asList(boot['products']) ?? const <dynamic>[];
      // هل الليستة دي جاية من /api/products نفسه؟ bootstrap بيرجّع عيّنة بس،
      // فلو مسار الأصناف رجع فاضي (200 بـrows فاضية) الليستة بتفضل عيّنة —
      // وممنوع نعلّم باقي الكتالوج «اتشال» بسبب عيّنة ناقصة.
      var productsFromApi = false;
      String? productsError;
      // الطلبات الأربعة بتتبعت مع بعض — السحب بيخلص في زمن أطول طلب بدل
      // مجموع الطلبات كلها.
      final branchId = await ActiveBranch.current();
      // السحب التفاضلي: بنبعت آخر وقت سحب ناجح لكل نوع، والسيرفر بيرجّع
      // اللي اتغير بعده بس (+ `deleted_ids` للمحذوف و`server_time` للمؤشر).
      // مفيش مؤشر (أول سحب/بعد مسح البيانات) → سحب كامل زي الأول.
      final tenant = api.tenantSlug;
      final sinceProducts = await SyncCursor.since(db, 'products', tenant: tenant);
      final sinceBatches = await SyncCursor.since(db, 'batches', tenant: tenant);
      final sinceCustomers = await SyncCursor.since(db, 'customers', tenant: tenant);
      final sinceSuppliers = await SyncCursor.since(db, 'suppliers', tenant: tenant);
      final productsReq = _safe(() => api.raw('GET', '/api/products', query: {
            'all': '1',
            if (branchId != null) 'branch_id': '$branchId',
            if (sinceProducts != null) 'since': sinceProducts,
          }));
      final batchesReq = _safe(() => api.raw('GET', '/api/batches',
          query: {if (sinceBatches != null) 'since': sinceBatches}));
      final customersReq = _safe(() => api.raw('GET', '/api/customers',
          query: {if (sinceCustomers != null) 'since': sinceCustomers}));
      final suppliersReq = _safe(() => api.raw('GET', '/api/suppliers',
          query: {if (sinceSuppliers != null) 'since': sinceSuppliers}));
      Map<String, dynamic>? productsRes;
      try {
        final full = await productsReq;
        if (full == null) throw StateError('products');
        productsRes = full;
        final rows = _asList(full['rows']) ??
            _asList(full['products']) ??
            _asList(full['data']) ??
            _asList(full['items']);
        if (rows != null && rows.isNotEmpty) {
          productRows = rows;
          productsFromApi = true;
        }
      } catch (e) {
        productsError = '$e';
      }
      // سحب تفاضلي؟ الرد فيه اللي اتغير بس، فممنوع نعلّم الباقي إنه اتشال.
      final incrementalProducts = sinceProducts != null;
      // هل الليستة دي كتالوج كامل من /api/products؟ ساعتها بس نعلّم
      // الأصناف اللي مش موجودة فيها إنها اتشالت من السيرفر.
      final fullCatalog = !incrementalProducts &&
          productsError == null &&
          productsFromApi &&
          productRows.isNotEmpty;
      final products = await _upsertProducts(db, productRows,
          pruneMissing: fullCatalog, serverWinsNumbers: serverWinsNumbers);
      var deleted = 0;
      if (productsRes != null) {
        deleted += await _applyDeletions(db, 'products', productsRes);
        await _finishKind(db, 'products', productsRes, sinceProducts, tenant);
      }
      // في السحب التفاضلي «صفر صف» معناه مفيش تغيير — مش خطأ.
      if (products == 0 && !incrementalProducts) {
        return PullReport(
          products: 0,
          error: productsError ?? tr('السيرفر رجّع قائمة أصناف فاضية'),
        );
      }
      var batches = 0;
      try {
        final res = await batchesReq;
        if (res != null) {
          batches = await _upsertBatches(db, (res['rows'] as List?) ?? (res['batches'] as List?) ?? const []);
          deleted += await _applyDeletions(db, 'batches', res);
          await _finishKind(db, 'batches', res, sinceBatches, tenant);
        }
      } catch (_) {
        // مسار التشغيلات مش موجود؟ الأصناف لوحدها كفاية في الأول.
      }
      // العملاء والموردون من مساراتهم الكاملة — bootstrap بيرجع عيّنة بس.
      var customers = (boot['customers'] as List?) ?? const [];
      var suppliers = (boot['suppliers'] as List?) ?? const [];
      Map<String, dynamic>? customersRes;
      Map<String, dynamic>? suppliersRes;
      try {
        final c = await customersReq;
        if (c != null) {
          customersRes = c;
          customers = (c['rows'] as List?) ?? customers;
        }
      } catch (_) {}
      try {
        final s = await suppliersReq;
        if (s != null) {
          suppliersRes = s;
          suppliers = (s['rows'] as List?) ?? suppliers;
        }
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
              // السيرفر بيحسب الضريبة شاملة السعر دايمًا (tax = subtotal × 14/114)،
              // فلو المفتاح مش راجع من السيرفر بنفترض «شاملة» — مش «مضافة».
              // لو السيرفر بيقول '0' صريح، بنحترمه.
              'tax_included': settings['tax_included'] ?? '1',
              'price_rounding': settings['price_rounding'] ?? 0,
            }),
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        // إعدادات الفاتورة والإيصال وترقيم الفواتير — الكاشير بيقراها من هنا
        // عشان الفاتورة تطلع على إعدادات الصيدلية من غير ما يفتح الإعدادات.
        await db.insert(
          'app_meta',
          {
            'key': 'invoice_settings',
            'value': jsonEncode({
              'invoice_prefix': settings['invoice_prefix'] ?? '',
              'invoice_number_padding': settings['invoice_number_padding'] ?? '',
              'next_invoice_number': settings['next_invoice_number'] ?? '',
              'receipt_footer': settings['receipt_footer'] ?? '',
              'receipt_show_tax': settings['receipt_show_tax'] ?? '',
              'pharmacy_name': settings['pharmacy_name'] ?? '',
              'phone': settings['phone'] ?? '',
              'address': settings['address'] ?? '',
              'tax_number': settings['tax_number'] ?? '',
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
      final customersCount = await _upsertCustomers(db, customers);
      final suppliersCount = await _upsertSuppliers(db, suppliers);
      if (customersRes != null) {
        deleted += await _applyDeletions(db, 'customers', customersRes);
        await _finishKind(db, 'customers', customersRes, sinceCustomers, tenant);
      }
      if (suppliersRes != null) {
        deleted += await _applyDeletions(db, 'suppliers', suppliersRes);
        await _finishKind(db, 'suppliers', suppliersRes, sinceSuppliers, tenant);
      }
      final incremental = sinceProducts != null || sinceBatches != null ||
          sinceCustomers != null || sinceSuppliers != null;
      return PullReport(
        products: products,
        batches: batches,
        customers: customersCount,
        suppliers: suppliersCount,
        deleted: deleted,
        incremental: incremental,
        since: sinceProducts ?? sinceBatches ?? sinceCustomers ?? sinceSuppliers ?? '',
      );
    } on ApiException catch (e) {
      return PullReport(error: e.message);
    }
  }

  /// بعد سحب ناجح: بنحفظ وقت السيرفر كمؤشر للسحب الجاي. لو الرد مفيهوش
  /// `server_time` يبقى السيرفر مش بيدعم التفاضلي → بنعلّمه ونرجع للسحب الكامل
  /// (من غير أي فقد بيانات).
  Future<void> _finishKind(
    Database db,
    String kind,
    Map<String, dynamic> res,
    String? sentSince,
    String? tenant,
  ) async {
    final serverTime = (res['server_time'] ?? res['now'] ?? '').toString().trim();
    if (serverTime.isEmpty) {
      if (sentSince != null) await SyncCursor.markUnsupported(db, kind, tenant: tenant);
      return;
    }
    await SyncCursor.save(db, kind, serverTime, tenant: tenant);
  }

  /// الصفوف اللي السيرفر قال إنها اتشالت (`deleted_ids`) — بنعلّمها محذوفة
  /// محليًا بدل ما نمسحها (تاريخ الفواتير والحركة بيفضل).
  Future<int> _applyDeletions(Database db, String kind, Map<String, dynamic> res) async {
    final raw = res['deleted_ids'] ?? res['deleted'];
    if (raw is! List || raw.isEmpty) return 0;
    final ids = <int>[];
    for (final v in raw) {
      final id = v is num ? v.toInt() : int.tryParse('$v'.trim());
      if (id != null && id > 0) ids.add(id);
    }
    if (ids.isEmpty) return 0;
    final placeholders = List.filled(ids.length, '?').join(',');
    switch (kind) {
      case 'products':
        // الصنف اللي السيرفر شايفه محذوف/متوقف بيتعلّم محليًا كمان مش مفعّل،
        // فما يفضلش ظاهر في الكاشير كأنه قابل للبيع وهو مستحيل يتباع (كان
        // بيظهر ويفضل مستحيل الصرف لحد ما حد يدوس عليه). لما السيرفر يرجّعه
        // مفعّل تاني، السحب بيعيد is_active = 1 تلقائيًا.
        await db.update('products', {'on_server': 0, 'is_active': 0},
            where: 'server_id IN ($placeholders)', whereArgs: ids);
      case 'customers':
        await db.update('customers', {'active': 0},
            where: 'server_id IN ($placeholders)', whereArgs: ids);
      case 'suppliers':
        await db.update('suppliers', {'active': 0},
            where: 'server_id IN ($placeholders)', whereArgs: ids);
      case 'batches':
        await db.delete('batches', where: 'server_id IN ($placeholders)', whereArgs: ids);
    }
    return ids.length;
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

  Future<int> _upsertProducts(Database db, List<dynamic> rows,
      {bool pruneMissing = false, bool serverWinsNumbers = false}) async {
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
      if (pending.isNotEmpty) {
        // تعديل محلي مستني — منكتبش فوقه، لكن في المصالحة السيرفر بيكسب
        // في الأسعار والأرصدة (القرار: السيرفر مرجع للأرقام).
        if (serverWinsNumbers) {
          await db.update(
            'products',
            {
              'price_box': product.priceBox,
              'price_strip': product.priceStrip,
              'price_unit': product.priceUnit,
              'stock_strips': product.stockStrips,
              'stock_boxes': product.stockBoxes,
              'stock_all_strips': product.stockAllStrips,
              'stock_all_boxes': product.stockAllBoxes,
              'on_server': 1,
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [localId],
          );
          count++;
        }
        continue;
      }

      await db.update('products', {...product.toDb(), 'on_server': 1},
          where: 'id = ?', whereArgs: [localId]);
      count++;
    }
    // الأصناف اللي كانت متسحبة قبل كده وظهرت تاني بترجع 1 (فوق).
    // واللي مش في الكتالوج الجديد بتتعلم 0 — مش بتتمسح عشان تاريخ الفواتير.
    if (pruneMissing && seenServerIds.isNotEmpty) {
      final placeholders = List.filled(seenServerIds.length, '?').join(',');
      try {
        // الصنف اللي مش في الكتالوج الكامل = مش موجود على السيرفر: بيتعلّم
        // محليًا «مش مفعّل» كمان عشان يختفي من الكاشير. قبل كده كان بيتعلّم
        // on_server=0 بس، فالصنف يفضل ظاهر برصيده ومستحيل يتباع.
        await db.rawUpdate(
          'UPDATE products SET on_server = 0, is_active = 0 WHERE server_id IS NOT NULL '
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

  Future<int> _upsertCustomers(Database db, List<dynamic> rows) async {
    var count = 0;
    for (final raw in rows) {
      if (raw is! Map) continue;
      final customer = Customer.fromApi(raw.cast<String, dynamic>());
      final serverId = customer.serverId;
      if (serverId == null) continue;
      final existing = await db.query('customers', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('customers', customer.toDb());
        count++;
      } else {
        final localId = (existing.first['id'] as num).toInt();
        final pending = await db.query('outbox',
            where: "entity = 'customer' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
        if (pending.isNotEmpty) continue;
        await db.update('customers', customer.toDb(), where: 'id = ?', whereArgs: [localId]);
        count++;
      }
    }
    return count;
  }

  Future<int> _upsertSuppliers(Database db, List<dynamic> rows) async {
    var count = 0;
    for (final raw in rows) {
      if (raw is! Map) continue;
      final supplier = Supplier.fromApi(raw.cast<String, dynamic>());
      final serverId = supplier.serverId;
      if (serverId == null) continue;
      final existing = await db.query('suppliers', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('suppliers', supplier.toDb());
        count++;
      } else {
        final localId = (existing.first['id'] as num).toInt();
        final pending = await db.query('outbox',
            where: "entity = 'supplier' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
        if (pending.isNotEmpty) continue;
        await db.update('suppliers', supplier.toDb(), where: 'id = ?', whereArgs: [localId]);
        count++;
      }
    }
    return count;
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
