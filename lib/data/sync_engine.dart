import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';

/// نتيجة محاولة مزامنة واحدة.
class SyncReport {
  const SyncReport({
    this.pushed = 0,
    this.failed = 0,
    this.conflicts = 0,
    this.pending = 0,
    this.message,
  });

  final int pushed;
  final int failed;
  final int conflicts;
  final int pending;
  final String? message;

  bool get hasWork => pushed + failed + conflicts > 0;

  String get summary {
    if (pushed == 0 && failed == 0 && conflicts == 0) return 'مفيش حاجة مستنية مزامنة';
    final parts = <String>[];
    if (pushed > 0) parts.add('اتزامن $pushed');
    if (conflicts > 0) parts.add('$conflicts تعارض');
    if (failed > 0) parts.add('$failed فشل');
    return parts.join(' · ');
  }
}

/// طلب HTTP ناتج من سطر طابور.
class OutboxRequest {
  const OutboxRequest(this.method, this.path, this.body);

  final String method;
  final String path;
  final Map<String, dynamic> body;
}

/// محرك المزامنة: بيقرأ طابور outbox بالترتيب ويبعته للسيرفر.
///
/// قواعد:
/// - الطابور بيتبعت بالترتيب (FIFO) عشان العمليات تتعمل بنفس ترتيبها.
/// - أي فشل شبكة: السطر يفضل pending ويتجرب تاني بعدين.
/// - 409 أو 422: تعارض — السطر بيتحول لـ`conflict` وبيظهر للمستخدم بدل ما يتكتب فوقه.
/// - أي سطر بينجح بيتشال من الطابور (status = done) وبيتخزن server_id اللي رجع.
class SyncEngine {
  SyncEngine({required this.api, Database? db, this.batchSize = 50}) : _injected = db;

  final ApiClient api;
  final Database? _injected;
  final int batchSize;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  Future<SyncReport> push() async {
    final db = await _db;
    if (db == null) return const SyncReport(message: 'قاعدة البيانات المحلية مش متاحة');

    final rows = await db.query('outbox',
        where: "status = 'pending'", orderBy: 'id ASC', limit: batchSize);

    var pushed = 0;
    var failed = 0;
    var conflicts = 0;

    for (final row in rows) {
      final id = row['id'] as int;
      final entity = (row['entity'] ?? '').toString();
      final op = (row['op'] ?? '').toString();
      final localId = (row['local_id'] as num?)?.toInt();
      Map<String, dynamic> payload;
      try {
        payload = (jsonDecode((row['payload'] ?? '{}').toString()) as Map).cast<String, dynamic>();
      } catch (_) {
        payload = <String, dynamic>{};
      }

      try {
        final resolved = await _withServerIds(db, entity, payload);
        final response = await _dispatch(entity, op, localId, resolved);
        await _markDone(db, id, entity, localId, response);
        pushed++;
      } on ApiException catch (e) {
        if (e.status == 409 || e.status == 422) {
          await db.update('outbox', {'status': 'conflict', 'last_error': e.message},
              where: 'id = ?', whereArgs: [id]);
          conflicts++;
        } else if (e.isNetwork) {
          // شبكة قطعت — نوقف المحاولة دلوقتي وأي سطر بعده يستنى دوره.
          await db.update('outbox', {'last_error': e.message}, where: 'id = ?', whereArgs: [id]);
          failed++;
          break;
        } else {
          final attempts = ((row['attempts'] as num?)?.toInt() ?? 0) + 1;
          await db.update(
            'outbox',
            {
              'attempts': attempts,
              'last_error': e.message,
              if (attempts >= 5) 'status': 'failed',
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          failed++;
        }
      }
    }

    final pendingRows = await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'");
    final pending = (pendingRows.first['c'] as num?)?.toInt() ?? 0;
    return SyncReport(
      pushed: pushed,
      failed: failed,
      conflicts: conflicts,
      pending: pending,
      message: pending > 0 ? 'فاضل $pending عملية مستنية المزامنة' : null,
    );
  }

  /// تحويل المعرّفات المحلية لمعرّفات السيرفر قبل الإرسال.
  ///
  /// أي صنف لسه ما اتزامنش → بنرمي خطأ شبكي (بيخلي السطر pending ويتجرب بعدين)
  /// بدل ما نبعت معرّف محلي للسيرفر.
  Future<Map<String, dynamic>> _withServerIds(
    Database db,
    String entity,
    Map<String, dynamic> payload,
  ) async {
    Future<int?> serverProductId(Object? localId) async {
      final id = (localId as num?)?.toInt();
      if (id == null) return null;
      final rows = await db.query('products', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) return null;
      return (rows.first['server_id'] as num?)?.toInt();
    }

    final out = Map<String, dynamic>.from(payload);

    if (entity == 'batch') {
      final serverProduct = await serverProductId(out['local_product_id'] ?? out['product_id']);
      if (serverProduct == null) {
        throw ApiException('الصنف لسه ما اتزامنش — التشغيلة هتتبعت بعديه', code: 'network');
      }
      out['product_id'] = serverProduct;
      out.remove('local_product_id');
      return out;
    }

    if (entity == 'sale') {
      final items = (out['items'] as List?) ?? const [];
      final resolvedItems = <Map<String, dynamic>>[];
      for (final raw in items) {
        final item = Map<String, dynamic>.from((raw as Map).cast<String, dynamic>());
        final serverProduct = await serverProductId(item['local_product_id'] ?? item['product_id']);
        if (serverProduct == null) {
          throw ApiException('في صنف في الفاتورة لسه ما اتزامنش — الفاتورة هتتبعت بعديه', code: 'network');
        }
        item['product_id'] = serverProduct;
        item.remove('local_product_id');
        resolvedItems.add(item);
      }
      out['items'] = resolvedItems;
      return out;
    }

    return out;
  }

  /// بيحوّل سطر الطابور لنداء السيرفر الصح.
  Future<Map<String, dynamic>> _dispatch(
    String entity,
    String op,
    int? localId,
    Map<String, dynamic> payload,
  ) async {
    final request = buildRequest(entity, op, payload);
    return api.raw(request.method, request.path, body: request.body);
  }

  /// تحويل سطر طابور لطلب HTTP — دالة خالصة عشان تتختبر لوحدها.
  static OutboxRequest buildRequest(String entity, String op, Map<String, dynamic> payload) {
    final serverId = payload['id'];
    switch (entity) {
      case 'product':
        if (op == 'create') return OutboxRequest('POST', '/api/products', payload);
        if (serverId == null) {
          throw ApiException('الصنف مش متزامن قبل كده — لازم يتعمل أول مرة', code: 'missing_server_id');
        }
        return OutboxRequest('PUT', '/api/products/$serverId', payload);
      case 'batch':
        if (op == 'create') return OutboxRequest('POST', '/api/batches', payload);
        if (serverId == null) {
          throw ApiException('التشغيلة مش متزامنة قبل كده', code: 'missing_server_id');
        }
        if (op == 'delete') return OutboxRequest('DELETE', '/api/batches/$serverId', payload);
        return OutboxRequest('PUT', '/api/batches/$serverId', payload);
      case 'sale':
        // POST /api/checkout هو مسار البيع في النظام الحالي، وبيرجع {id, code}.
        // client_uuid جوه البودي بيمنع تكرار الفاتورة لو اتبعتت مرتين.
        return OutboxRequest('POST', '/api/checkout', payload);
      case 'return':
        // POST /api/return {sale_id, items:[{sale_item_id, qty_strips}], reason}
        return OutboxRequest('POST', '/api/return', payload);
      case 'hold':
        return OutboxRequest('POST', '/api/hold', payload);
      case 'transfer':
        return OutboxRequest('POST', '/api/transfers', payload);
      case 'transfer_approve':
        return OutboxRequest('POST', '/api/transfers/${payload['transfer_id']}/approve', payload);
      case 'transfer_ship':
        return OutboxRequest('POST', '/api/transfers/${payload['transfer_id']}/ship', payload);
      case 'transfer_receive':
        return OutboxRequest('POST', '/api/transfers/${payload['transfer_id']}/receive', payload);
      case 'transfer_reject':
        return OutboxRequest('POST', '/api/transfers/${payload['transfer_id']}/reject', payload);
      case 'customer':
        if (op == 'create') return OutboxRequest('POST', '/api/customers', payload);
        return OutboxRequest('PUT', '/api/customers/${payload['id']}', payload);
      case 'supplier':
        if (op == 'create') return OutboxRequest('POST', '/api/suppliers', payload);
        return OutboxRequest('PUT', '/api/suppliers/${payload['id']}', payload);
      case 'shift_open':
        return OutboxRequest('POST', '/api/shift/open', payload);
      case 'shift_close':
        return OutboxRequest('POST', '/api/shift/close', payload);
      case 'expense':
        return OutboxRequest('POST', '/api/expenses', payload);
      case 'claim_settle':
        return OutboxRequest('POST', '/api/claims/settle', payload);
      case 'chronic_dispense':
        return OutboxRequest('POST', '/api/chronic/dispense', payload);
      case 'insurance_company':
        return OutboxRequest('POST', '/api/insurance_companies', payload);
      case 'chronic_med':
        return OutboxRequest('POST', '/api/chronic_meds', payload);
      case 'controlled':
        return OutboxRequest('POST', '/api/controlled', payload);
      case 'customer_payment':
        return OutboxRequest('POST', '/api/customer-payment', payload);
      case 'supplier_payment':
        return OutboxRequest('POST', '/api/supplier-payment', payload);
      case 'purchase_order':
        return OutboxRequest('POST', '/api/purchase-orders', payload);
      case 'sale_cancel':
        return OutboxRequest('POST', '/api/sales/${payload['sale_id']}/cancel', payload);
      case 'substitute':
        return OutboxRequest('POST', '/api/products/${payload['product_id']}/substitutes', payload);
      default:
        throw ApiException('نوع غير معروف في طابور المزامنة: $entity', code: 'unknown_entity');
    }
  }

  Future<void> _markDone(
    Database db,
    int outboxId,
    String entity,
    int? localId,
    Map<String, dynamic> response,
  ) async {
    await db.update('outbox', {'status': 'done'}, where: 'id = ?', whereArgs: [outboxId]);
    final newServerId = (response['id'] as num?)?.toInt() ??
        (response['row'] is Map ? (response['row']['id'] as num?)?.toInt() : null);
    if (newServerId == null || localId == null) return;
    switch (entity) {
      case 'product':
        await db.update('products', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'batch':
        await db.update('batches', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'sale':
        // السيرفر بيرجع {id, code} — بنخزن رقم الفاتورة الرسمي مكان المؤقت.
        final code = (response['code'] ?? '').toString();
        await db.update('sales', {
          'server_id': newServerId,
          if (code.isNotEmpty) 'invoice_no': code,
        }, where: 'id = ?', whereArgs: [localId]);
      case 'return':
        await db.update('returns', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'shift_open':
        await db.update('shifts', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'expense':
        await db.update('expenses', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'customer':
        await db.update('customers', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'supplier':
        await db.update('suppliers', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'insurance_company':
        await db.update('insurance_companies', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'chronic_med':
        await db.update('chronic_meds', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'controlled':
        await db.update('controlled_log', {'server_id': newServerId}, where: 'id = ?', whereArgs: [localId]);
      case 'shift_close':
        // الإغلاق مش بيعمل صف جديد — بيحدّث الوردية المفتوحة، فمفيش server_id جديد.
        break;
      case 'transfer':
        final code = (response['code'] ?? '').toString();
        await db.update('transfers', {
          'server_id': newServerId,
          if (code.isNotEmpty) 'code': code,
        }, where: 'id = ?', whereArgs: [localId]);
    }
  }

  /// سطور اتعارضت — بتتعرض للمستخدم في شاشة التعارضات.
  Future<List<Map<String, Object?>>> conflicts() async {
    final db = await _db;
    if (db == null) return const [];
    return db.query('outbox', where: "status = 'conflict'", orderBy: 'id ASC');
  }

  /// إعادة محاولة سطور التعارض/الفشل بعد ما المستخدم يشوفها.
  Future<void> retryFailed() async {
    final db = await _db;
    if (db == null) return;
    await db.update('outbox', {'status': 'pending', 'attempts': 0},
        where: "status IN ('failed','conflict')");
  }
}
