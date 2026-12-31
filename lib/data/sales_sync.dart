import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';
import 'sync_cursor.dart';
import '../app/i18n.dart';

/// نتيجة سحب الفواتير والمرتجعات من السيرفر.
class SalesPullReport {
  const SalesPullReport({
    this.sales = 0,
    this.items = 0,
    this.returns = 0,
    this.deleted = 0,
    this.incremental = false,
    this.since = '',
    this.error,
  });

  final int sales;
  final int items;
  final int returns;
  final int deleted;
  final bool incremental;
  final String since;
  final String? error;

  int get rows => sales + items + returns;

  String get summary => error != null
      ? trf('تعذر سحب الفواتير: {error}', {'error': error})
      : incremental
          ? trf('فواتير جديدة من {since}: {rows} صف', {'since': since, 'rows': '$rows'})
          : trf('سحب فواتير كامل: {rows} صف', {'rows': '$rows'});
}

/// سحب الفواتير والمرتجعات من السيرفر (تفاضلي بـ`since`) عشان الفاتورة اللي
/// بتتعمل على جهاز تظهر على التاني.
///
/// **قاعدة أساسية**: السحب ده بيكتب في `sales` / `sale_items` / `returns` بس.
/// مابيلمسش `products` ولا `batches` ولا أي رصيد — خصم المخزون بيحصل على
/// السيرفر مرة واحدة، والأرصدة المحلية بتيجي من سحب الأصناف والتشغيلات.
class SalesSync {
  SalesSync({required this.api, Database? db}) : _injected = db;

  final ApiClient api;
  final Database? _injected;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  /// بداية الزمن — `since` أول سحب لما مفيش كيرسور محفوظ.
  static const String epochSince = '1970-01-01T00:00:00.000Z';

  static const String salesKind = 'sales';
  static const String returnsKind = 'returns';

  /// سحب الفواتير — عقد السيرفر:
  /// `GET /api/sales?since=&branch_id=&status=` →
  /// `{ok, delta, reset, rows:[فاتورة كاملة جوه items], returns:[...],
  ///   deleted_ids, deleted_return_ids, server_time, truncated?, next_since?}`
  ///
  /// - `reset:true` → since أقدم من بداية التشغيل: استبدال كامل للمحلي.
  /// - `truncated:true` + `next_since` → نكرر لحد ما تختفي.
  /// - `deleted_ids` → تتحذف من المحلي نهائيًا.
  Future<SalesPullReport> pull({int? branchId, String? status, int maxPages = 5}) async {
    final db = await _db;
    if (db == null) return SalesPullReport(error: tr('قاعدة البيانات المحلية مش متاحة'));
    final tenant = api.tenantSlug;
    var since = await SyncCursor.since(db, salesKind, tenant: tenant);
    var startedWith = since;
    // تصحيح ذاتي: لو عندنا كيرسور والمحلي مفيهوش ولا فاتورة (تحديث من نسخة
    // قديمة أو مسح جزئي)، بنمسح الكيرسور ونطلب سحب كامل — بدل ما الشاشة
    // تفضل فاضية للأبد.
    if (since != null) {
      final local = await db.query('sales', columns: ['id'], limit: 1);
      if (local.isEmpty) {
        await SyncCursor.clearAll(db, tenant: tenant);
        since = null;
        startedWith = null;
      }
    }
    // سحب كامل إجباري مرة واحدة بعد الترقية: الكيرسور القديم ممكن يكون اتخزن
    // من سحب رجع صفر (فلتر فرع) — ووقتها كل فاتورة أقدم منه مش هتتحسب أبدًا.
    final markerKey = tenant.isEmpty ? 'sales_full_pull' : 'sales_full_pull@$tenant';
    final marker = await db.query('app_meta', where: 'key = ?', whereArgs: [markerKey], limit: 1);
    var forceFull = marker.isEmpty;
    if (forceFull) {
      await SyncCursor.clearKind(db, salesKind, tenant: tenant);
      await SyncCursor.clearKind(db, returnsKind, tenant: tenant);
      since = null;
      startedWith = null;
    }
    var sales = 0, items = 0, returns = 0, deleted = 0;
    try {
      for (var page = 0; page < maxPages; page++) {
        final res = await api.raw('GET', '/api/sales', query: {
          if (branchId != null) 'branch_id': '$branchId',
          if (status != null && status.isNotEmpty) 'status': status,
          // السيرفر بيحسب التفاضل من `since`. أول سحب (مفيش كيرسور) لازم يبعت
          // أقدم تاريخ ممكن بدل ما يبعته فاضي — الرد من غير `since` بيرجع صفوف
          // من غير `server_time` فمفيش كيرسور يتخزن، والتطبيق يفضل ياخد نفس
          // الصفحة كل مرة.
          'since': since ?? epochSince,
        });
        final rows = _rows(res);
        final reset = res['reset'] == true;
        if (reset) {
          // since أقدم من بداية التشغيل: السيرفر رجّع أحدث 2000 — بنستبدل المحلي.
          await _clearLocal(db);
          sales = 0;
          items = 0;
          returns = 0;
        }
        for (final row in rows) {
          final applied = await _upsertSale(db, row);
          sales += applied.sale;
          items += applied.items;
        }
        returns += await _upsertReturns(db, _list(res['returns']));
        deleted += await _applyDeletions(db, res);
        final serverTime = (res['server_time'] ?? '').toString().trim();
        final next = (res['next_since'] ?? '').toString().trim();
        final cursor = serverTime.isNotEmpty ? serverTime : next;
        if (cursor.isNotEmpty) {
          await SyncCursor.save(db, salesKind, cursor, tenant: tenant);
        } else if (since != null) {
          await SyncCursor.markUnsupported(db, salesKind, tenant: tenant);
        }
        final truncated = res['truncated'] == true && next.isNotEmpty && next != since;
        if (!truncated) break;
        since = next;
      }
      if (forceFull) {
        await db.insert(
            'app_meta',
            {'key': markerKey, 'value': '1', 'updated_at': DateTime.now().toIso8601String()},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      return SalesPullReport(
        sales: sales,
        items: items,
        returns: returns,
        deleted: deleted,
        incremental: startedWith != null,
        since: startedWith ?? '',
      );
    } on ApiException catch (e) {
      return SalesPullReport(error: e.message);
    } catch (e) {
      return SalesPullReport(error: '$e');
    }
  }

  /// استبدال كامل (reset): بنمسح الفواتير والمرتجعات المحلية وبنحط اللي جه.
  Future<void> _clearLocal(Database db) async {
    await db.delete('sale_items');
    await db.delete('sales');
    await db.delete('return_items');
    await db.delete('returns');
  }

  /// المحذوف نهائيًا على السيرفر: بيتشال من المحلي (فاتورة أو مرتجع).
  Future<int> _applyDeletions(Database db, Map<String, dynamic> res) async {
    var count = 0;
    final saleIds = _ints(res['deleted_ids']);
    if (saleIds.isNotEmpty) {
      final ph = List.filled(saleIds.length, '?').join(',');
      final locals = await db.query('sales', where: 'server_id IN ($ph)', whereArgs: saleIds, columns: ['id']);
      for (final row in locals) {
        final localId = (row['id'] as num).toInt();
        await db.delete('sale_items', where: 'sale_id = ?', whereArgs: [localId]);
        await db.delete('sales', where: 'id = ?', whereArgs: [localId]);
      }
      count += saleIds.length;
    }
    final returnIds = _ints(res['deleted_return_ids']);
    if (returnIds.isNotEmpty) {
      final ph = List.filled(returnIds.length, '?').join(',');
      final locals = await db.query('returns', where: 'server_id IN ($ph)', whereArgs: returnIds, columns: ['id']);
      for (final row in locals) {
        final localId = (row['id'] as num).toInt();
        await db.delete('return_items', where: 'return_id = ?', whereArgs: [localId]);
        await db.delete('returns', where: 'id = ?', whereArgs: [localId]);
      }
      count += returnIds.length;
    }
    return count;
  }

  /// المرتجعات بتيجي كفواتير مستقلة في `returns[]` مربوطة بالأصل بـ`sale_id`.
  Future<int> _upsertReturns(Database db, List<Map<String, dynamic>> rows) async {
    var count = 0;
    for (final row in rows) {
      final serverId = _int(row['id']);
      if (serverId == null) continue;
      final saleServerId = _int(row['sale_id']);
      final localSale = saleServerId == null
          ? const <Map<String, Object?>>[]
          : await db.query('sales', where: 'server_id = ?', whereArgs: [saleServerId], limit: 1);
      if (localSale.isEmpty) continue; // الفاتورة الأصلية لسه ماسحبناهاش
      final saleId = (localSale.first['id'] as num).toInt();
      final existing = await db.query('returns', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      final payload = <String, Object?>{
        'server_id': serverId,
        'sale_id': saleId,
        'invoice_no': (row['code'] ?? row['invoice_no'] ?? '').toString(),
        'total': _num(row['total']),
        'reason': (row['reason'] ?? '').toString(),
        'user_name': (row['user_name'] ?? '').toString(),
        'refund_method': (row['refund_method'] ?? 'cash').toString(),
        'created_at': _localIso(row['created_at']),
      };
      int localReturnId;
      if (existing.isEmpty) {
        localReturnId = await db.insert('returns', payload);
      } else {
        localReturnId = (existing.first['id'] as num).toInt();
        await db.update('returns', payload, where: 'id = ?', whereArgs: [localReturnId]);
      }
      final items = row['items'];
      if (items is List) {
        for (final e in items.whereType<Map>()) {
          final item = Map<String, dynamic>.from(e);
          final productServerId = _int(item['product_id']);
          final productLocal = productServerId == null
              ? const <Map<String, Object?>>[]
              : await db.query('products', where: 'server_id = ?', whereArgs: [productServerId], limit: 1);
          await db.insert('return_items', {
            'return_id': localReturnId,
            'product_id': productLocal.isEmpty ? 0 : (productLocal.first['id'] as num).toInt(),
            'product_name': (item['product_name'] ?? item['name'] ?? '').toString(),
            'qty_strips': _num(item['qty_strips']).round(),
            'price': _num(item['unit_price'] ?? item['price']),
            'total': _num(item['total']),
          });
        }
      }
      // حالة الفاتورة الأصلية بتتغير مع المرتجع (مرتجع كامل/جزئي)، والسحب
      // ما بيجيبش تغيير الحالة لوحده — فبنحسبها من مجموع مرتجعات الفاتورة.
      await _syncSaleStatusFromReturns(db, saleId);
      count++;
    }
    return count;
  }

  Future<int> _dedupeItems(Database db, int saleId) async {
    try {
      return await db.rawDelete('''
        DELETE FROM sale_items WHERE sale_id = ? AND product_id > 0 AND id NOT IN (
          SELECT a.id FROM sale_items a
          WHERE a.sale_id = ? AND a.product_id > 0 AND a.id = (
            SELECT b.id FROM sale_items b
            WHERE b.sale_id = a.sale_id AND b.product_id = a.product_id
              AND ROUND(COALESCE(b.qty_strips,0),3) = ROUND(COALESCE(a.qty_strips,0),3)
              AND ROUND(COALESCE(b.price,0),2) = ROUND(COALESCE(a.price,0),2)
              AND COALESCE(b.unit,'') = COALESCE(a.unit,'')
              AND COALESCE(b.batch_id,-1) = COALESCE(a.batch_id,-1)
            ORDER BY (b.server_id IS NOT NULL) DESC, b.id ASC LIMIT 1
          )
        )
      ''', [saleId, saleId]);
    } catch (_) {
      return 0;
    }
  }

  /// إدخال/تحديث فاتورة من صف السيرفر — بيرجّع (فاتورة؟ بند؟).
  Future<({int sale, int items})> _upsertSale(Database db, Map<String, dynamic> row) async {
    final serverId = _int(row['id']);
    if (serverId == null) return (sale: 0, items: 0);
    final clientUuid = (row['client_uuid'] ?? '').toString();
    // فاتورة اتعملت على الجهاز ده واترفعت: بنلاقيها بالـuuid عشان ما نكرّرهاش.
    var existing = await db.query('sales', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
    if (existing.isEmpty && clientUuid.isNotEmpty) {
      existing = await db.query('sales', where: 'client_uuid = ?', whereArgs: [clientUuid], limit: 1);
    }
    // العميل بيربط بالمعرّف المحلي (الجدول مفيهوش اسم/تليفون — دول في customers).
    final customerServerId = _int(row['customer_id']);
    int? customerLocalId;
    if (customerServerId != null) {
      final c = await db.query('customers', where: 'server_id = ?', whereArgs: [customerServerId], limit: 1);
      if (c.isNotEmpty) customerLocalId = (c.first['id'] as num).toInt();
    }
    final payload = <String, Object?>{
      'server_id': serverId,
      if (clientUuid.isNotEmpty) 'client_uuid': clientUuid,
      'invoice_no': (row['invoice_no'] ?? row['code'] ?? '').toString(),
      'status': (row['status'] ?? 'completed').toString(),
      'payment_method': (row['payment_method'] ?? '').toString(),
      'subtotal': _num(row['subtotal']),
      'discount': _num(row['discount']),
      'total': _num(row['total']),
      'paid': _num(row['paid']),
      'change_due': _num(row['change_due']),
      'paid_cash': _num(row['paid_cash']),
      'paid_card': _num(row['paid_card']),
      'paid_wallet': _num(row['paid_wallet']),
      'paid_credit': _num(row['paid_credit']),
      'tax_amount': _num(row['tax_amount']),
      'rounding_amount': _num(row['rounding_amount']),
      'user_name': (row['user_name'] ?? row['cashier_name'] ?? '').toString(),
      if (customerLocalId != null) 'customer_id': customerLocalId,
      // التاريخ بيتخزن بالتوقيت المحلي بصيغة ISO واحدة — الفلترة «النهارده»
      // بتقارن نص، فأي صيغة تانية (UTC بـZ أو مسافة) بتخلي الفاتورة تختفي.
      'created_at': _localIso(row['created_at']),
    };
    int localId;
    var added = 0;
    if (existing.isEmpty) {
      localId = await db.insert('sales', payload);
      added = 1;
    } else {
      localId = (existing.first['id'] as num).toInt();
      // معلّقة اتقفلت محليًا (اتكملت واتصرفت أو اتلغت): السحب ما يرجّعهاش
      // معلّقة تاني — من غير كده تفضل تظهر في قايمة المعلّقة للأبد.
      final localStatus = (existing.first['status'] ?? '').toString();
      if (localStatus == 'cancelled' && (payload['status'] ?? '').toString() == 'held') {
        payload.remove('status');
      }
      // الفاتورة المرفوعة من الجهاز ده: بنحدّث أرقامها الرسمية من السيرفر
      // (رقم الفاتورة والحالة والإجماليات) — من غير ما نلمس بنودها.
      await db.update('sales', payload, where: 'id = ?', whereArgs: [localId]);
    }
    final items = await _upsertItems(db, localId, row);
    return (sale: added, items: items);
  }

  Future<int> _upsertItems(Database db, int localSaleId, Map<String, dynamic> row) async {
    final raw = row['items'];
    if (raw is! List) return 0;
    var count = 0;
    for (final e in raw.whereType<Map>()) {
      final item = Map<String, dynamic>.from(e);
      final serverItemId = _int(item['id']);
      final productServerId = _int(item['product_id']);
      final productLocal = productServerId == null
          ? const <Map<String, Object?>>[]
          : await db.query('products', where: 'server_id = ?', whereArgs: [productServerId], limit: 1);
      final payload = <String, Object?>{
        'sale_id': localSaleId,
        'server_id': serverItemId,
        'product_id': productLocal.isEmpty ? 0 : (productLocal.first['id'] as num).toInt(),
        'product_name': (item['product_name'] ?? item['name'] ?? '').toString(),
        'qty_strips': _num(item['qty_strips']),
        'unit': (item['unit'] ?? 'strip').toString(),
        'unit_factor': _num(item['unit_factor']),
        'qty': _num(item['qty']),
        'price': _num(item['unit_price'] ?? item['price']),
        'discount': _num(item['discount']),
        'total': _num(item['total']),
      };
      var existing = serverItemId == null
          ? const <Map<String, Object?>>[]
          : await db.query('sale_items', where: 'server_id = ?', whereArgs: [serverItemId], limit: 1);
      if (existing.isEmpty && (payload['product_id'] as num? ?? 0) > 0) {
        // سطر محلي اترفع من الجهاز ده (من غير server_id) — بنطابقه بالصنف
        // والكمية بدل ما نضيف سطر تاني، وإلا الفاتورة يبقى فيها سطرين لنفس
        // الصنف وشيت المرتجع يعرضه مرتين. (product_id = 0 يعني الصنف مش
        // موجود في كتالوج الجهاز — ساعتها مفيش مطابقة أصلًا.)
        existing = await db.query('sale_items',
            where: 'sale_id = ? AND product_id = ? AND ABS(COALESCE(qty_strips,0) - ?) < 0.001',
            whereArgs: [localSaleId, payload['product_id'], payload['qty_strips']],
            limit: 1);
      }
      if (existing.isEmpty) {
        await db.insert('sale_items', payload);
      } else {
        await db.update('sale_items', payload, where: 'id = ?', whereArgs: [existing.first['id']]);
      }
      count++;
    }
    // تنظيف التكرار: سطر محلي + سطر السحب المتطابقين بيتدموا في سطر واحد —
    // بيفضل اللي عليه server_id عشان السحب ما يضيفهوش تاني.
    await _dedupeItems(db, localSaleId);
    return count;
  }

  /// حالة الفاتورة من مجموع مرتجعاتها: كامل → `returned`، جزء → `partial_return`.
  /// بتتنده بعد سحب مرتجع، عشان جهاز تاني يشوف الفاتورة مرتجعة مش مكتملة.
  Future<void> _syncSaleStatusFromReturns(Database db, int saleId) async {
    try {
      final sale = await db.query('sales',
          columns: ['status', 'total'], where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (sale.isEmpty) return;
      final cur = (sale.first['status'] ?? '').toString();
      if (cur == 'cancelled' || cur == 'held') return;
      final sum = await db.rawQuery(
          'SELECT COALESCE(SUM(total),0) t FROM returns WHERE sale_id = ?', [saleId]);
      final returned = (sum.first['t'] as num?)?.toDouble() ?? 0;
      final total = (sale.first['total'] as num?)?.toDouble() ?? 0;
      final next = returned <= 0.004
          ? cur
          : (total > 0 && returned + 0.005 >= total ? 'returned' : 'partial_return');
      if (next != cur) {
        await db.update('sales', {'status': next}, where: 'id = ?', whereArgs: [saleId]);
      }
    } catch (_) {
      // القاعدة مش متاحة — بنكمّل.
    }
  }

  /// بنود فاتورة جاية من جهاز تاني: بتتسحب مرة واحدة عند أول احتياج
  /// (فتح تفاصيل الفاتورة أو عمل مرتجع) بدل ما نسحب بنود كل الفواتير كل مرة.
  Future<bool> ensureItems(int localSaleId) async {
    final db = await _db;
    if (db == null) return false;
    final existing = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [localSaleId], limit: 1);
    if (existing.isNotEmpty) return true;
    final sale = await db.query('sales', where: 'id = ?', whereArgs: [localSaleId], limit: 1);
    if (sale.isEmpty) return false;
    final serverId = _int(sale.first['server_id']);
    if (serverId == null) return false;
    try {
      final res = await api.raw('GET', '/api/sales/$serverId');
      final order = res['sale'] ?? res['order'] ?? res;
      if (order is Map) {
        await _upsertItems(db, localSaleId, Map<String, dynamic>.from(order));
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static List<Map<String, dynamic>> _list(Object? raw) =>
      raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];

  static List<int> _ints(Object? raw) {
    if (raw is! List) return const [];
    final out = <int>[];
    for (final v in raw) {
      final id = v is num ? v.toInt() : int.tryParse('$v'.trim());
      if (id != null && id > 0) out.add(id);
    }
    return out;
  }

  static List<Map<String, dynamic>> _rows(Map<String, dynamic> res) {
    for (final key in const ['rows', 'sales', 'data', 'items']) {
      final v = res[key];
      if (v is List) return v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  /// أي تاريخ من السيرفر → ISO بالتوقيت المحلي (نفس صيغة الفواتير المحلية).
  static String _localIso(Object? raw) {
    final text = (raw ?? '').toString().trim();
    if (text.isEmpty) return DateTime.now().toIso8601String();
    final parsed = DateTime.tryParse(text.replaceFirst(' ', 'T'));
    if (parsed == null) return DateTime.now().toIso8601String();
    return parsed.toLocal().toIso8601String();
  }

  static int? _int(Object? v) {
    if (v == null || v == '') return null;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString().trim());
  }

  static double _num(Object? v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim()) ?? 0;
  }
}
