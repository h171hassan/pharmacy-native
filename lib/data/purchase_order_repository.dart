import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'auto_sync.dart';
import 'local_db.dart';

double _num(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

String _str(Object? v) => v == null ? '' : v.toString();

/// سطر في أمر شراء.
class PurchaseOrderLine {
  const PurchaseOrderLine({
    required this.productId,
    required this.productName,
    required this.qtyBoxes,
    this.bonusBoxes = 0,
    this.costBox = 0,
    this.batchNo = '',
    this.expiryDate = '',
  });

  /// معرّف الصنف على السيرفر.
  final int productId;
  final String productName;
  final double qtyBoxes;
  final double bonusBoxes;
  final double costBox;
  final String batchNo;
  final String expiryDate;

  double get total => qtyBoxes * costBox;
}

/// أمر شراء محلي أو متزامن.
class PurchaseOrderRow {
  const PurchaseOrderRow({
    required this.id,
    required this.supplierId,
    required this.supplierName,
    required this.status,
    required this.total,
    required this.createdAt,
    this.serverId,
    this.code = '',
    this.pending = false,
    this.note = '',
  });

  final int id;
  final int? serverId;
  final String code;
  final int supplierId;
  final String supplierName;
  final String status;
  final double total;
  final String createdAt;
  final bool pending;
  final String note;
}

/// أوامر الشراء: بتتسجل محليًا الأول وبتتزامن في الطابور.
class PurchaseOrderRepository {
  PurchaseOrderRepository({this.api, this.db});

  ApiClient? api;
  Database? db;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  Future<Database?> _database() async => db ?? await LocalDb.instance();

  /// قائمة الأوامر: من السيرفر لو الشبكة موجودة، وإلا من الكاش المحلي.
  Future<List<PurchaseOrderRow>> list({bool refresh = true}) async {
    if (refresh) {
      try {
        final client = await _client();
        final res = await client.raw('GET', '/api/purchase-orders');
        final rows = ((res['rows'] as List?) ?? const []).whereType<Map>().toList();
        await _cacheOrders(rows);
      } catch (_) {
        // أوفلاين: بنكمل بالكاش.
      }
    }
    final database = await _database();
    if (database == null) return const [];
    final rows = await database.query('purchase_orders', orderBy: 'created_at DESC', limit: 100);
    return rows.map(_rowOf).toList();
  }

  PurchaseOrderRow _rowOf(Map<String, Object?> r) => PurchaseOrderRow(
        id: (r['id'] as num).toInt(),
        serverId: (r['server_id'] as num?)?.toInt(),
        code: _str(r['code']),
        supplierId: (r['supplier_id'] as num?)?.toInt() ?? 0,
        supplierName: _str(r['supplier_name']),
        status: _str(r['status']).isEmpty ? 'ordered' : _str(r['status']),
        total: _num(r['total']),
        createdAt: _str(r['created_at']),
        pending: _str(r['sync_status']) == 'pending',
        note: _str(r['note']),
      );

  Future<void> _cacheOrders(List<Map> rows) async {
    final database = await _database();
    if (database == null) return;
    await database.transaction((txn) async {
      for (final raw in rows) {
        final json = Map<String, dynamic>.from(raw);
        final serverId = _num(json['id']).toInt();
        if (serverId == 0) continue;
        final existing = await txn.query('purchase_orders',
            where: 'server_id = ?', whereArgs: [serverId], limit: 1);
        final values = <String, Object?>{
          'server_id': serverId,
          'code': _str(json['code']),
          'supplier_id': _num(json['supplier_id']).toInt(),
          'supplier_name': _str(json['supplier_name']),
          'status': _str(json['status']).isEmpty ? 'ordered' : _str(json['status']),
          'total': _num(json['total']),
          'created_at': _str(json['created_at']),
          'sync_status': 'synced',
        };
        if (existing.isEmpty) {
          await txn.insert('purchase_orders', values);
        } else if (_str(existing.first['sync_status']) != 'pending') {
          await txn.update('purchase_orders', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        }
      }
    });
  }

  /// سطور أمر شراء من الكاش المحلي.
  Future<List<PurchaseOrderLine>> lines(int orderId) async {
    final database = await _database();
    if (database == null) return const [];
    final rows = await database.query('purchase_order_items', where: 'order_id = ?', whereArgs: [orderId]);
    return rows
        .map((r) => PurchaseOrderLine(
              productId: (r['product_id'] as num?)?.toInt() ?? 0,
              productName: _str(r['product_name']),
              qtyBoxes: _num(r['qty_boxes']),
              bonusBoxes: _num(r['bonus_boxes']),
              costBox: _num(r['cost_box']),
              batchNo: _str(r['batch_no']),
              expiryDate: _str(r['expiry_date']),
            ))
        .toList();
  }

  /// إنشاء أمر شراء: بيتسجل محليًا فورًا وبيتبعت في الطابور.
  Future<int> create({
    required int supplierId,
    required String supplierName,
    required List<PurchaseOrderLine> items,
    String note = '',
  }) async {
    final database = await _database();
    final payload = {
      'supplier_id': supplierId,
      if (note.trim().isNotEmpty) 'note': note.trim(),
      'items': [
        for (final i in items)
          {
            'product_id': i.productId,
            'qty_boxes': i.qtyBoxes,
            'bonus_boxes': i.bonusBoxes,
            'cost_box': i.costBox,
            if (i.batchNo.trim().isNotEmpty) 'batch_no': i.batchNo.trim(),
            if (i.expiryDate.trim().isNotEmpty) 'expiry_date': i.expiryDate.trim(),
          }
      ],
    };
    // تقريب كل سطر لقرشين قبل الجمع — جمع double خام بيطلّع فروق قرش.
    final total = items.fold<double>(0, (sum, i) => sum + ((i.total * 100).roundToDouble() / 100));
    if (database == null) {
      final client = await _client();
      await client.raw('POST', '/api/purchase-orders', body: payload);
      return 0;
    }
    final orderId = await database.transaction((txn) async {
      final id = await txn.insert('purchase_orders', {
        'supplier_id': supplierId,
        'supplier_name': supplierName,
        'status': 'ordered',
        'total': total,
        'note': note.trim(),
        'created_at': DateTime.now().toIso8601String(),
        'sync_status': 'pending',
      });
      for (final item in items) {
        await txn.insert('purchase_order_items', {
          'order_id': id,
          'product_id': item.productId,
          'product_name': item.productName,
          'qty_boxes': item.qtyBoxes,
          'bonus_boxes': item.bonusBoxes,
          'cost_box': item.costBox,
          'batch_no': item.batchNo,
          'expiry_date': item.expiryDate,
        });
      }
      await txn.insert('outbox', {
        'entity': 'purchase_order',
        'op': 'create',
        'local_id': id,
        'payload': jsonEncode(payload),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      return id;
    });
    AutoSync.instance.kick();
    return orderId;
  }
}
