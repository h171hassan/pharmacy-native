import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'inventory_math.dart';
import 'local_db.dart';
import 'product_models.dart';
import 'stock_math.dart';

import 'auto_sync.dart';
import '../app/i18n.dart';

/// سطر مخزون لصنف في فرع.
class StockLine {
  const StockLine({required this.product, required this.batches, this.branchId});

  final Product product;
  final List<Batch> batches;
  final int? branchId;

  /// المتاح للبيع: التشغيلات المحلية، ولو فاضية بناخد رصيد فرع المستخدم
  /// المسحوب من السيرفر (`stock_strips`) — نفس رقم كارت الكاشير.
  double get strips {
    final local = StockMath.sellableStrips(batches.map((b) => b.toLike()));
    if (local > 0) return local;
    return product.stockStrips > 0 ? product.stockStrips : 0;
  }
  double get expired => StockMath.totalStrips(batches.map((b) => b.toLike())) - strips;
  bool get nearExpiry => batches.any((b) => StockMath.isNearExpiry(b.toLike()));
  bool get isShortage => strips <= product.minStrips;
  ShortageInput toShortage() => ShortageInput(
        productId: product.id ?? 0,
        name: product.name,
        stockStrips: strips,
        minStockStrips: product.minStrips,
        stripsPerBox: product.unitsPerBox,
      );
}

/// تحويل بين فرعين.
class Transfer {
  const Transfer({
    this.id,
    this.serverId,
    this.code = '',
    required this.fromBranchId,
    required this.toBranchId,
    this.status = 'pending',
    this.note = '',
    this.items = const [],
    this.createdAt = '',
    this.fromName = '',
    this.toName = '',
    this.approvedBy = 0,
    this.approvedAt = '',
    this.receivedAt = '',
    this.requestedBy = 0,
    this.resolvedRole = '',
    this.rejectReason = '',
  });

  final int? id;
  final int? serverId;
  final String code;
  final int fromBranchId;
  final int toBranchId;
  final String status;
  final String note;
  final List<TransferItem> items;

  /// أسماء الفروع وبيانات الموافقة/الاستلام زي ما السيرفر بيرجّعها.
  final String fromName;
  final String toName;
  final int approvedBy;
  final String approvedAt;
  final String receivedAt;
  final int requestedBy;

  /// مين حلّ التحويل (owner/manager) وسبب الرفض من السيرفر.
  final String resolvedRole;
  final String rejectReason;
  final String createdAt;

  int get strips => items.fold(0, (s, i) => s + i.qtyStrips);

  String get statusLabel {
    switch (status) {
      case 'pending':
        return tr('بانتظار الموافقة');
      case 'approved':
        return tr('تمت الموافقة — جاهز للشحن');
      case 'in_transit':
        return tr('في الطريق');
      case 'rejected':
        return tr('مرفوض');
      case 'received':
        return tr('تم الاستلام');
      default:
        return status;
    }
  }
}

class TransferItem {
  const TransferItem({required this.productId, required this.productName, required this.qtyStrips});

  final int productId;
  final String productName;
  final int qtyStrips;
}

/// مستودع المخزون والتحويلات — أوفلاين-فرست: كل خطوة محلية + سطر في الطابور.
class InventoryRepository {
  InventoryRepository({Database? db, this.api}) : _injected = db;

  final Database? _injected;
  final ApiClient? api;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  /// مخزون فرع معيّن (أو كل الفروع لو branchId == null).
  Future<List<StockLine>> stock({int? branchId, String query = ''}) async {
    final db = await _db;
    if (db == null) return const [];
    final where = <String>['is_active = 1'];
    final args = <Object?>[];
    if (query.trim().isNotEmpty) {
      where.add('(name LIKE ? OR barcode LIKE ?)');
      args.addAll(['%${query.trim()}%', '%${query.trim()}%']);
    }
    final products = await db.query('products', where: where.join(' AND '), whereArgs: args);
    final result = <StockLine>[];
    for (final row in products) {
      final product = Product.fromDb(row);
      final batchRows = branchId == null
          ? await db.query('batches', where: 'product_id = ?', whereArgs: [product.id])
          : await db.query('batches',
              where: 'product_id = ? AND (branch_id = ? OR branch_id IS NULL)',
              whereArgs: [product.id, branchId]);
      result.add(StockLine(
        product: product,
        batches: batchRows.map(Batch.fromDb).toList(),
        branchId: branchId,
      ));
    }
    result.sort((a, b) => a.product.name.compareTo(b.product.name));
    return result;
  }

  Future<List<ShortageInput>> shortages({int? branchId}) async {
    final lines = await stock(branchId: branchId);
    return InventoryMath.shortages(lines.map((l) => l.toShortage()));
  }

  /// إنشاء طلب تحويل محليًا + سطر مزامنة.
  Future<int> createTransfer({
    required int fromBranchId,
    required int toBranchId,
    required List<TransferItem> items,
    String note = '',
    String userName = '',
  }) async {
    final db = await _db;
    if (db == null) return -1;
    if (fromBranchId == toBranchId) {
      throw StateError(tr('الفرع المصدر والهدف لازم يكونوا مختلفين'));
    }
    return db.transaction((txn) async {
      final id = await txn.insert('transfers', {
        'from_branch_id': fromBranchId,
        'to_branch_id': toBranchId,
        'status': 'pending',
        'note': note,
        'user_name': userName,
        'created_at': DateTime.now().toIso8601String(),
      });
      for (final item in items) {
        await txn.insert('transfer_items', {
          'transfer_id': id,
          'product_id': item.productId,
          'product_name': item.productName,
          'qty_strips': item.qtyStrips,
        });
      }
      await txn.insert('outbox', {
        'entity': 'transfer',
        'op': 'create',
        'local_id': id,
        'payload': jsonEncode(transferPayload(
          fromBranchId: fromBranchId,
          toBranchId: toBranchId,
          note: note,
          items: items,
        )),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });      AutoSync.instance.kick();
      return id;
    });

  }

  /// دورة حياة التحويل زي السيرفر: pending → approved → in_transit → received.
  ///
  /// المخزون بيتحرك فعليًا عند **الاستلام** (زي السيرفر)، مش عند الموافقة.
  Future<void> approveTransfer(int transferId) async {
    await _setStatus(transferId, 'approved', 'transfer_approve');
      AutoSync.instance.kick();
  }

  Future<void> shipTransfer(int transferId) async {
    await _setStatus(transferId, 'in_transit', 'transfer_ship');
      AutoSync.instance.kick();
  }

  Future<void> receiveTransfer(int transferId) async {
    final db = await _db;
    if (db == null) return;
    await db.transaction((txn) async {
      final rows = await txn.query('transfers', where: 'id = ?', whereArgs: [transferId], limit: 1);
      if (rows.isEmpty) throw StateError(tr('التحويل مش موجود'));
      // الكمية بتتحرك مرة واحدة بس عند الاستلام: لو اتعمل استلام قبل كده
      // (ضغطتين أو إعادة إرسال) بنرجع من غير أي تغيير.
      final status = (rows.first['status'] ?? '').toString();
      if (status == 'received') return;
      if (status != 'in_transit') {
        throw StateError(tr('التحويل لازم يتشحن قبل الاستلام'));
      }
      final from = (rows.first['from_branch_id'] as num).toInt();
      final to = (rows.first['to_branch_id'] as num).toInt();
      final items = await txn.query('transfer_items', where: 'transfer_id = ?', whereArgs: [transferId]);

      for (final item in items) {
        final productId = (item['product_id'] as num).toInt();
        final qty = (item['qty_strips'] as num).toInt();
        final batchRows = await txn.query('batches',
            where: 'product_id = ? AND (branch_id = ? OR branch_id IS NULL)',
            whereArgs: [productId, from]);
        final batches = batchRows.map(Batch.fromDb).toList();
        final allocation = StockMath.allocate(batches.map((b) => b.toLike()), qty);
        if (!allocation.fulfilled) {
          throw StateError(trf('{name}: المتوفر في الفرع المصدر مش كفاية',
              {'name': item['product_name']}));
        }
        for (final alloc in allocation.allocations) {
          final batch = batches.firstWhere((b) => b.id == alloc.batch.id);
          final remaining = batch.exactStrips - alloc.qty;
          await txn.update('batches', {'qty_strips': remaining < 0 ? 0 : remaining},
              where: 'id = ?', whereArgs: [batch.id]);
          // تشغيلة جديدة في الفرع الهدف بنفس رقم التشغيلة والصلاحية (زي السيرفر).
          await txn.insert('batches', {
            'product_id': productId,
            'batch_no': batch.batchNo,
            'expiry_date': batch.expiryDate,
            'qty_strips': alloc.qty,
            'cost_strip': batch.costStrip,
            'bonus_qty': 0,
            'branch_id': to,
            'updated_at': DateTime.now().toIso8601String(),
          });
        }
      }

      await txn.update('transfers', {'status': 'received'}, where: 'id = ?', whereArgs: [transferId]);
      final serverId = (rows.first['server_id'] as num?)?.toInt();
      if (serverId != null) {
        await txn.insert('outbox', {
          'entity': 'transfer_receive',
          'op': 'create',
          'local_id': transferId,
          'payload': jsonEncode({'transfer_id': serverId}),
          'status': 'pending',
          'attempts': 0,
          'created_at': DateTime.now().toIso8601String(),
        });
      }
    });
      AutoSync.instance.kick();
  }

  Future<void> _setStatus(int transferId, String status, String entity) async {
    final db = await _db;
    if (db == null) return;
    await db.update('transfers', {'status': status}, where: 'id = ?', whereArgs: [transferId]);
    final rows = await db.query('transfers', where: 'id = ?', whereArgs: [transferId], limit: 1);
    final serverId = rows.isEmpty ? null : (rows.first['server_id'] as num?)?.toInt();
    if (serverId == null) return;
    await db.insert('outbox', {
      'entity': entity,
      'op': 'create',
      'local_id': transferId,
      'payload': jsonEncode({'transfer_id': serverId}),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> rejectTransfer(int transferId, {String reason = ''}) async {
    final db = await _db;
    if (db == null) return;
    // سبب الرفض بيتحفظ محليًا عشان الفرع الطالب يشوفه (السيرفر مش بيرجّعه).
    await db.update(
      'transfers',
      {
        'status': 'rejected',
        if (reason.trim().isNotEmpty) 'note': reason.trim(),
      },
      where: 'id = ?',
      whereArgs: [transferId],
    );
    final rows = await db.query('transfers', where: 'id = ?', whereArgs: [transferId], limit: 1);
    final serverId = rows.isEmpty ? null : (rows.first['server_id'] as num?)?.toInt();
    if (serverId != null) {
      await db.insert('outbox', {
        'entity': 'transfer_reject',
        'op': 'create',
        'local_id': transferId,
        // السيرفر بيرفض الرفض من غير سبب (400)، فبنبعت السبب دايمًا.
        'payload': jsonEncode({
          'transfer_id': serverId,
          'reason': reason.trim().isEmpty ? tr('مرفوض من الفرع') : reason.trim(),
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
    }
      AutoSync.instance.kick();
  }

  /// سحب التحويلات من السيرفر — عشان الفرع المطلوب منه يشوف الطلبات الواردة
  /// وحالتها (موافقة/رفض/استلام) حتى لو ما اتعملتش من جهازه.
  Future<void> refreshTransfers({ApiClient? api}) async {
    final db = await _db;
    if (db == null) return;
    final client = api ?? this.api ?? await ApiClient.fromSettings();
    final res = await client.raw('GET', '/api/transfers');
    final rows = ((res['rows'] as List?) ?? const []).whereType<Map>().toList();
    await db.transaction((txn) async {
      for (final raw in rows) {
        final json = Map<String, dynamic>.from(raw);
        final serverId = (json['id'] as num?)?.toInt();
        if (serverId == null) continue;
        final existing = await txn.query('transfers', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
        final values = <String, Object?>{
          'server_id': serverId,
          'code': '${json['code'] ?? ''}',
          'from_branch_id': (json['from_branch_id'] as num?)?.toInt(),
          'to_branch_id': (json['to_branch_id'] as num?)?.toInt(),
          // السيرفر بيسميها pending_approval — بنوحّدها لـpending محليًا.
          'status': _normalizeStatus('${json['status'] ?? 'pending'}'),
          'note': '${json['note'] ?? ''}',
          'created_at': '${json['created_at'] ?? ''}',
          'from_name': '${json['from_name'] ?? ''}',
          'to_name': '${json['to_name'] ?? ''}',
          'approved_by': (json['approved_by'] as num?)?.toInt() ?? 0,
          'approved_at': '${json['approved_at'] ?? ''}',
          'received_at': '${json['received_at'] ?? ''}',
          'requested_by': (json['requested_by'] as num?)?.toInt() ?? 0,
          'resolved_role': '${json['resolved_role'] ?? ''}',
          'reject_reason': '${json['reject_reason'] ?? ''}',
        };
        if (existing.isEmpty) {
          await txn.insert('transfers', values);
        } else {
          // الحالة من السيرفر هي الحكم.
          await txn.update('transfers', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        }
      }
    });
  }

  static String _normalizeStatus(String status) => switch (status) {
        'pending_approval' => 'pending',
        'in_transit' || 'shipped' => 'in_transit',
        _ => status,
      };

  Future<List<Transfer>> transfers() async {
    final db = await _db;
    if (db == null) return const [];
    final rows = await db.query('transfers', orderBy: 'created_at DESC', limit: 100);
    final result = <Transfer>[];
    for (final row in rows) {
      final id = (row['id'] as num).toInt();
      final items = await db.query('transfer_items', where: 'transfer_id = ?', whereArgs: [id]);
      result.add(Transfer(
        id: id,
        serverId: (row['server_id'] as num?)?.toInt(),
        code: (row['code'] ?? '').toString(),
        fromBranchId: (row['from_branch_id'] as num?)?.toInt() ?? 0,
        toBranchId: (row['to_branch_id'] as num?)?.toInt() ?? 0,
        status: _normalizeStatus((row['status'] ?? 'pending').toString()),
        note: (row['note'] ?? '').toString(),
        createdAt: (row['created_at'] ?? '').toString(),
        fromName: (row['from_name'] ?? '').toString(),
        toName: (row['to_name'] ?? '').toString(),
        approvedBy: (row['approved_by'] as num?)?.toInt() ?? 0,
        approvedAt: (row['approved_at'] ?? '').toString(),
        receivedAt: (row['received_at'] ?? '').toString(),
        requestedBy: (row['requested_by'] as num?)?.toInt() ?? 0,
        resolvedRole: (row['resolved_role'] ?? '').toString(),
        rejectReason: (row['reject_reason'] ?? '').toString(),
        items: items
            .map((i) => TransferItem(
                  productId: (i['product_id'] as num).toInt(),
                  productName: (i['product_name'] ?? '').toString(),
                  qtyStrips: (i['qty_strips'] as num?)?.toInt() ?? 0,
                ))
            .toList(),
      ));
    }
    return result;
  }

  /// طلب تحويل زي ما السيرفر بيستقبله.
  static Map<String, Object?> transferPayload({
    required int fromBranchId,
    required int toBranchId,
    required List<TransferItem> items,
    String note = '',
  }) =>
      {
        'from_branch_id': fromBranchId,
        'to_branch_id': toBranchId,
        'note': note,
        'items': [
          for (final i in items) {'product_id': i.productId, 'qty_strips': i.qtyStrips}
        ],
      };

  /// طلب شراء زي ما السيرفر بيستقبله (بالعلب).
  static Map<String, Object?> purchaseOrderPayload({
    required int supplierId,
    required List<PurchaseOrderItem> items,
  }) =>
      {
        'supplier_id': supplierId,
        'items': [
          for (final i in items)
            {
              'product_id': i.productId,
              'qty_boxes': i.qtyBoxes,
              'bonus_boxes': i.bonusBoxes,
              'cost_box': i.costBox,
              'batch_no': i.batchNo,
              'expiry_date': i.expiryDate,
            }
        ],
      };
}

class PurchaseOrderItem {
  const PurchaseOrderItem({
    required this.productId,
    required this.qtyBoxes,
    this.bonusBoxes = 0,
    this.costBox = 0,
    this.batchNo = '',
    this.expiryDate = '',
  });

  final int productId;
  final int qtyBoxes;
  final int bonusBoxes;
  final double costBox;
  final String batchNo;
  final String expiryDate;
}
