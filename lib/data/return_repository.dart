import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'sales_sync.dart';
import 'local_db.dart';
import 'return_math.dart';
import '../app/i18n.dart';


/// فاتورة في القائمة.
class InvoiceRow {
  const InvoiceRow({required this.row});

  final Map<String, Object?> row;

  int get id => (row['id'] as num).toInt();
  int? get serverId => (row['server_id'] as num?)?.toInt();
  String get invoiceNo => (row['invoice_no'] ?? '').toString();
  String get status => (row['status'] ?? '').toString();
  double get total => (row['total'] as num?)?.toDouble() ?? 0;

  /// إجمالي الخصم على الفاتورة (عرض + يدوي + كوبون + نقاط).
  double get discount => (row['discount'] as num?)?.toDouble() ?? 0;

  /// الإجمالي قبل الخصم.
  double get subtotal => (row['subtotal'] as num?)?.toDouble() ?? 0;
  String get createdAt => (row['created_at'] ?? '').toString();
  String get paymentMethod => (row['payment_method'] ?? '').toString();

  bool get canReturn => status == 'completed' && serverId != null;
  bool get synced => serverId != null;

  /// معرّف العميل — لازم لسؤال السيرفر عن الباقي على الفاتورة.
  int? get customerId => (row['customer_id'] as num?)?.toInt();

  /// اسم وتليفون العميل (لو الفاتورة على عميل).
  String get customerName => (row['customer_name'] ?? '').toString();
  String get customerPhone => (row['customer_phone'] ?? '').toString();

  /// الجزء الآجل على الفاتورة والمتحصل منه — «تم الدفع» بيقفل الباقي.
  double get paidCredit => (row['paid_credit'] as num?)?.toDouble() ?? 0;
  double get creditCollected => (row['credit_collected'] as num?)?.toDouble() ?? 0;
  double get creditRemaining {
    final left = paidCredit - creditCollected;
    return left > 0.005 ? left : 0;
  }

  bool get hasCreditDue => creditRemaining > 0 && status == 'completed';

  /// تجاوز حد الائتمان على الفاتورة (لو حصل بموافقة مدير).
  bool get creditOverride => ((row['credit_override'] as num?)?.toInt() ?? 0) == 1;

  /// إجمالي المرتجعات على الفاتورة وعددها.
  double get returnedTotal => (row['returned_total'] as num?)?.toDouble() ?? 0;
  int get returnsCount => (row['returns_count'] as num?)?.toInt() ?? 0;
  bool get hasReturns => returnsCount > 0;

  String get statusLabel {
    switch (status) {
      case 'completed':
        return tr('مكتملة');
      case 'held':
        return tr('معلّقة');
      case 'cancelled':
        return tr('ملغاة');
      case 'partial_return':
        return tr('مرتجع جزئي');
      case 'returned':
        return tr('مرتجعة');
      default:
        return status;
    }
  }
}

class ReturnResult {
  ReturnResult({required this.returnId, required this.total, required num strips, this.returnNo = ''})
      : strips = strips.toDouble();

  final int returnId;

  /// رقم المرتجع الرسمي من السيرفر (RT-003209) — فاضي لحد ما يتزامن.
  final String returnNo;

  /// رقم العرض: الرسمي لو موجود، وإلا رقم محلي مؤقت.
  String get displayNo => returnNo.isNotEmpty ? returnNo : 'RT-${returnId.toString().padLeft(6, '0')}';
  final double total;

  /// إجمالي الشرائط المرتجعة (ممكن يكون كسر لمرتجع القرص).
  final double strips;

  String get stripsLabel {
    if (strips == strips.roundToDouble()) return strips.toStringAsFixed(0);
    final text = strips.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
}

/// مستودع المرتجعات — بترجّع الكميات للتشغيلات الأصلية.
class ReturnRepository {
  ReturnRepository({Database? db, this.api}) : _injected = db;

  final Database? _injected;

  /// لو موجود، بيستخدمه لجلب sale_item_id الرسمية من السيرفر قبل المرتجع.
  final ApiClient? api;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  /// فواتير للعرض (مكتملة/معلقة/ملغاة) مع فلترة نصية.
  Future<List<InvoiceRow>> invoices({String query = '', bool todayOnly = false}) async {
    final db = await _db;
    if (db == null) return const [];
    // صفوف مش فواتير: معلّقة اتقفلت من غير رقم فاتورة (مالهاش سطور ولا
    // طابور). كانت بتظهر «ملغاة» جنب فاتورة حقيقية بنفس المبلغ فيبان
    // تكرار — وهي مش فاتورة أصلًا.
    final where = <String>[
      "(status <> 'cancelled' OR COALESCE(TRIM(invoice_no), '') <> '')"
    ];
    final args = <Object?>[];
    if (todayOnly) {
      final now = DateTime.now();
      where.add('created_at >= ?');
      args.add(DateTime(now.year, now.month, now.day).toIso8601String());
    }
    if (query.trim().isNotEmpty) {
      where.add('invoice_no LIKE ?');
      args.add('%${query.trim()}%');
    }
    // العميل (اسم/تليفون) + إجمالي المرتجعات على كل فاتورة — للعرض والتمييز.
    final rows = await db.rawQuery(
      'SELECT s.*, c.name AS customer_name, c.phone AS customer_phone, c.address AS customer_address, '
      '(SELECT COALESCE(SUM(r.total), 0) FROM returns r WHERE r.sale_id = s.id) AS returned_total, '
      '(SELECT COUNT(*) FROM returns r WHERE r.sale_id = s.id) AS returns_count '
      'FROM sales s LEFT JOIN customers c ON c.id = s.customer_id'
      '${where.isEmpty ? '' : ' WHERE ${where.join(' AND ').replaceAll('created_at', 's.created_at').replaceAll('invoice_no', 's.invoice_no')}'} '
      'ORDER BY s.created_at DESC LIMIT 200',
      args.isEmpty ? null : args,
    );
    return rows.map((r) => InvoiceRow(row: r)).toList();
  }

  /// إجمالي الفواتير المكتملة **كلها** اللي مطابقة لنفس فلتر القائمة
  /// (مش أول 200 صف) — عشان الرقم اللي بيتعرض كإجمالي يبقى إجمالي فعلاً.
  Future<double> invoicesTotal({String query = '', bool todayOnly = false}) async {
    final db = await _db;
    if (db == null) return 0;
    // نفس الفلتر اللي القايمة بتعرضه (مكتملة/مرتجع جزئي/مرتجعة) وبعد خصم
    // المرتجعات — قبل كده كان بيجمع «المكتملة» بس، فالإجمالي ماكانش بيطابق
    // الصفوف المعروضة (441 مقابل صفوف فيها 879 و126 مرتجعة).
    final where = <String>[
      "s.status IN ('completed', 'partial_return', 'returned')"
    ];
    final args = <Object?>[];
    if (todayOnly) {
      final now = DateTime.now();
      where.add('s.created_at >= ?');
      args.add(DateTime(now.year, now.month, now.day).toIso8601String());
    }
    if (query.trim().isNotEmpty) {
      where.add('s.invoice_no LIKE ?');
      args.add('%${query.trim()}%');
    }
    final rows = await db.rawQuery(
      'SELECT COALESCE(ROUND(SUM(s.total - '
      '(SELECT COALESCE(SUM(r.total), 0) FROM returns r WHERE r.sale_id = s.id)), 2), 0) AS t '
      'FROM sales s WHERE ${where.join(' AND ')}',
      args.isEmpty ? null : args,
    );
    return (rows.first['t'] as num?)?.toDouble() ?? 0;
  }

  Future<List<Map<String, Object?>>> itemsOf(int saleId) async {
    final db = await _db;
    if (db == null) return const [];
    return db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
  }

  /// الكميات القابلة للمرتجع لكل سطر (بعد خصم اللي اترجع قبل كده).
  Future<List<ReturnableLine>> returnableLines(int saleId) async {
    final db = await _db;
    if (db == null) return const [];
    // فاتورة جاية من جهاز تاني: بنودها بتتسحب أول ما نحتاجها (مرة واحدة).
    if (api != null) {
      try {
        await SalesSync(api: api!, db: db).ensureItems(saleId);
      } catch (_) {
        // مفيش نت أو مسار — بنكمّل بالبنود المحلية.
      }
    }
    final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
    final returned = await db.rawQuery('''
      SELECT ri.product_id, SUM(ri.qty_strips) AS qty
      FROM return_items ri
      JOIN returns r ON r.id = ri.return_id
      WHERE r.sale_id = ?
      GROUP BY ri.product_id
    ''', [saleId]);
    final returnedMap = {
      for (final r in returned) (r['product_id'] as num).toInt(): (r['qty'] as num?)?.toDouble() ?? 0
    };
    // وحدات العد من ملف الصنف — عشان المرتجع يقدر يستقبل الكمية بالعلبة/الشريط/القرص.
    final ids = items.map((i) => (i['product_id'] as num).toInt()).toSet().toList();
    final productRows = ids.isEmpty
        ? const <Map<String, Object?>>[]
        : await db.query('products',
            columns: ['id', 'units_per_box', 'tablets_per_strip', 'unit_kind'],
            where: 'id IN (${List.filled(ids.length, '?').join(',')})',
            whereArgs: ids);
    final units = {
      for (final r in productRows)
        (r['id'] as num).toInt(): (
          perBox: (r['units_per_box'] as num?)?.toDouble() ?? 0,
          perStrip: (r['tablets_per_strip'] as num?)?.toDouble() ?? 0,
          kind: (r['unit_kind'] ?? '').toString(),
        ),
    };
    final result = <ReturnableLine>[];
    // سطور متطابقة لنفس الصنف (فاتورة اتسحبت مرتين قبل الإصلاح) بتتعرض مرة
    // واحدة — وإلا الشيت بيعرض الصنف مرتين والكمية تتحسب مرتين.
    final seen = <String>{};
    for (final item in items) {
      final productId = (item['product_id'] as num).toInt();
      final dedupeKey = [
        productId,
        ((item['qty_strips'] as num?)?.toDouble() ?? 0).toStringAsFixed(3),
        ((item['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
        (item['unit'] ?? '').toString(),
        ((item['unit_factor'] as num?)?.toDouble() ?? 1).toStringAsFixed(3),
        (item['batch_id'] ?? '').toString(),
      ].join('|');
      if (productId > 0 && !seen.add(dedupeKey)) continue;
      final u = units[productId];
      result.add(ReturnableLine(
        productId: productId,
        productName: (item['product_name'] ?? '').toString(),
        soldStrips: (item['qty_strips'] as num?)?.toDouble() ?? 0,
        returnedStrips: returnedMap[productId] ?? 0,
        pricePerStrip: (item['price'] as num?)?.toDouble() ?? 0,
        batchId: (item['batch_id'] as num?)?.toInt(),
        unit: (item['unit'] ?? '').toString(),
        unitFactor: (item['unit_factor'] as num?)?.toDouble() ?? 1,
        stripsPerBox: u?.perBox ?? 0,
        unitsPerStrip: u?.perStrip ?? 0,
        unitKind: u?.kind ?? '',
      ));
    }
    return result;
  }

  /// تنفيذ مرتجع: إرجاع الكميات للتشغيلات + حفظ المرتجع + سطر مزامنة.
  Future<ReturnResult> createReturn({
    required InvoiceRow invoice,
    required ReturnPlan plan,
    String reason = '',
    String userName = '',
    String refundMethod = 'cash',
  }) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    if (invoice.serverId == null) {
      throw StateError(tr('الفاتورة لسه ما اتزامنتش مع السيرفر — المرتجع هيتاح بعد المزامنة'));
    }

    // معرّفات سطور الفاتورة على السيرفر — بتتحل قبل الترانزاكشن
    // (استعلام جوه ترانزاكشن مفتوح على نفس القاعدة بيعمل deadlock).
    final serverItemIds = await _resolveServerItemIds(invoice);

    return db.transaction((txn) async {
      final returnId = await txn.insert('returns', {
        'sale_id': invoice.id,
        'invoice_no': invoice.invoiceNo,
        'total': plan.total,
        'reason': reason,
        'user_name': userName,
        'refund_method': refundMethod,
        'created_at': DateTime.now().toIso8601String(),
      });

      final payloadItems = <Map<String, Object?>>[];
      for (final line in plan.lines) {
        await txn.insert('return_items', {
          'return_id': returnId,
          'product_id': line.productId,
          'product_name': line.productName,
          'batch_id': line.batchId,
          'qty_strips': line.qtyStrips,
          'price': line.qtyStrips == 0 ? 0 : line.total / line.qtyStrips,
          'total': line.total,
        });

        // رجوع الكمية على نفس التشغيلة اللي اتباعت منها.
        if (line.batchId != null) {
          await txn.rawUpdate('UPDATE batches SET qty_strips = qty_strips + ? WHERE id = ?',
              [line.qtyStrips, line.batchId]);
        }

        payloadItems.add({
          'sale_item_id': serverItemIds[line.productId],
          'qty_strips': line.qtyStrips,
        });
      }

      await txn.insert('outbox', {
        'entity': 'return',
        'op': 'create',
        'local_id': returnId,
        'payload': jsonEncode({
          'sale_id': invoice.serverId,
          'items': payloadItems,
          'reason': reason,
          'refund_method': refundMethod,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });

      return ReturnResult(returnId: returnId, total: plan.total, strips: plan.strips);
    });
  }

  /// خريطة product_id → sale_item_id الرسمي.
  ///
  /// الأولوية للمخزّن محليًا، ولو مش موجود بنجيبه من السيرفر (GET /api/sales/{id}).
  Future<Map<int, int>> _resolveServerItemIds(InvoiceRow invoice) async {
    final result = <int, int>{};
    final items = await itemsOf(invoice.id);
    for (final item in items) {
      final serverItemId = (item['server_id'] as num?)?.toInt();
      final productId = (item['product_id'] as num).toInt();
      if (serverItemId != null) result[productId] = serverItemId;
    }
    final client = api;
    if (result.isNotEmpty || client == null || invoice.serverId == null) return result;

    final detail = await client.raw('GET', '/api/sales/${invoice.serverId}');
    final sale = (detail['sale'] as Map?)?.cast<String, dynamic>();
    final remoteItems = (sale?['items'] as List?) ?? const [];

    // السيرفر بيرجّع product_id بمعرّف السيرفر، وسطورنا المحلية بمعرّف محلي —
    // فبنحوّل بينهم عن طريق جدول الأصناف.
    final db = _injected ?? await _db;
    final localProducts = db == null ? const <Map<String, Object?>>[] : await db.query('products');
    final localToServer = <int, int>{};
    final serverToLocal = <int, int>{};
    for (final row in localProducts) {
      final localId = (row['id'] as num?)?.toInt();
      final serverId = (row['server_id'] as num?)?.toInt();
      if (localId == null || serverId == null) continue;
      localToServer[localId] = serverId;
      serverToLocal[serverId] = localId;
    }
    for (final raw in remoteItems) {
      if (raw is! Map) continue;
      final itemId = (raw['id'] as num?)?.toInt();
      final productId = (raw['product_id'] as num?)?.toInt();
      if (itemId == null || productId == null) continue;
      final localId = serverToLocal[productId];
      if (localId != null) {
        result[localId] = itemId;
      } else {
        result[productId] = itemId;
      }
    }
    // خزّنهم محليًا عشان المرات الجاية.
    for (final entry in result.entries) {
      await (_injected ?? await _db)?.update('sale_items', {'server_id': entry.value},
          where: 'sale_id = ? AND product_id = ?', whereArgs: [invoice.id, entry.key]);
    }
    return result;
  }

  /// سطور مرتجع بعينه — لمستند المرتجع الكامل.
  Future<List<Map<String, Object?>>> returnItemsOf(int returnId) async {
    final db = await _db;
    if (db == null) return const [];
    return db.query('return_items', where: 'return_id = ?', whereArgs: [returnId]);
  }

  Future<List<Map<String, Object?>>> returnsOf(int saleId) async {
    final db = await _db;
    if (db == null) return const [];
    return db.query('returns', where: 'sale_id = ?', whereArgs: [saleId], orderBy: 'created_at DESC');
  }
}
