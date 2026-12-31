import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';
import 'sale_repository.dart';
import '../app/i18n.dart';

/// نتيجة محاولة مزامنة واحدة.
class SyncReport {
  const SyncReport({
    this.pushed = 0,
    this.failed = 0,
    this.conflicts = 0,
    this.deferred = 0,
    this.pending = 0,
    this.message,
  });

  final int pushed;
  final int failed;
  final int conflicts;

  /// عمليات اتأجلت لأن صنف/عميل فيها لسه ما اترفعش (مش فشل نهائي).
  final int deferred;
  final int pending;
  final String? message;

  bool get hasWork => pushed + failed + conflicts > 0;

  String get summary {
    if (pushed == 0 && failed == 0 && conflicts == 0) return tr('مفيش حاجة مستنية مزامنة');
    final parts = <String>[];
    if (pushed > 0) parts.add(trf('اتزامن {count}', {'count': pushed}));
    if (conflicts > 0) parts.add(trf('{count} تعارض', {'count': conflicts}));
    if (failed > 0) parts.add(trf('{count} فشل', {'count': failed}));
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
    if (db == null) return SyncReport(message: tr('قاعدة البيانات المحلية مش متاحة'));

    final rows = await db.query('outbox',
        where: "status = 'pending'", orderBy: 'id ASC', limit: batchSize);

    var pushed = 0;
    var failed = 0;
    var conflicts = 0;
    var deferred = 0;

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
        final response = entity == 'attendance_clock'
            ? await _pushAttendanceClock(db, resolved)
            : await _dispatch(entity, op, localId, resolved);
        await _markDone(db, id, entity, localId, response);
        pushed++;
      } on ApiException catch (e) {
        if (e.status == 409 || e.status == 422) {
          await db.update('outbox', {'status': 'conflict', 'last_error': e.message},
              where: 'id = ?', whereArgs: [id]);
          conflicts++;
          // تحصيل آجل مرفوض (409/422 = رفض نهائي من السيرفر): المبلغ المحلي
          // بيرجع فورًا — السيرفر بيحدد سقف الباقي والتطبيق مش بيفترض نجاح.
          if (entity == 'sale_collect' && localId != null) {
            await _revertCollect(db, localId, payload);
          }
        } else if (e.code == 'pending_deps') {
          // تبعية ناقصة (صنف/عميل لسه ما اترفعش): بنسجل السبب وبنسيب باقي
          // السطور تكمل — مش بنوقف الطابور كله.
          await db.update('outbox', {'last_error': e.message}, where: 'id = ?', whereArgs: [id]);
          deferred++;
          continue;
        } else if (e.isNetwork) {
          // شبكة قطعت — نوقف المحاولة دلوقتي وأي سطر بعده يستنى دوره.
          await db.update('outbox', {'last_error': e.message}, where: 'id = ?', whereArgs: [id]);
          failed++;
          break;
        } else {
          final attempts = ((row['attempts'] as num?)?.toInt() ?? 0) + 1;
          // ٤xx دائمة (رفض منطقي من السيرفر: مخزون/مدفوع أقل/نسخة قديمة) —
          // بتتعلم «فشلت» فورًا بسببها بدل ما تفضل معلّقة للأبد وتوقف الطابور.
          final code = e.status;
          final permanent = code >= 400 && code < 500 && code != 408 && code != 429;
          final giveUp = permanent || attempts >= 5;
          await db.update(
            'outbox',
            {
              'attempts': attempts,
              'last_error': e.message,
              if (giveUp) 'status': 'failed',
            },
            where: 'id = ?',
            whereArgs: [id],
          );
          // فاتورة آجل اترفضت نهائيًا: لازم نرجّع رصيد العميل اللي زوّدناه محليًا،
          // وإلا الرصيد يفضل زايد على السيرفر والعميل يبان عليه دين مش موجود.
          if (giveUp && entity == 'sale' && localId != null) {
            await _revertCredit(db, payload);
            // والفاتورة نفسها كانت بتفضل «مكتملة» على الجهاز: تتحسب في الوردية
            // والتقارير والدرج والمخزون متخصوم، والسيرفر عمره ما شافها. دلوقتي
            // بتتعلم rejected والكميات بترجع للتشغيلات (زي رفض لحظة الحفظ).
            await SaleRepository(db: db).markRejected(localId, reason: e.message);
          }
          // مرتجع اترفض نهائيًا: المخزون اللي رجّعناه محليًا لازم يرجع يتخصم،
          // وإلا الجهاز يبقى فيه كمية مش موجودة على السيرفر.
          if (giveUp && entity == 'return' && localId != null) {
            await _revertReturn(db, localId);
          }
          // تحصيل آجل اترفض نهائيًا (السيرفر بيحدد سقف الباقي): المبلغ اللي
          // اتسجل محليًا بيرجع، ورصيد العميل بيرجع زي ما كان — مفيش «تم الدفع»
          // وهمي على الجهاز.
          if (giveUp && entity == 'sale_collect' && localId != null) {
            await _revertCollect(db, localId, payload);
          }
          // إغلاق وردية اترفض: بنفتحها تاني محليًا عشان الكاشير ما يفضلش
          // مقفول على جهازه والسيرفر لسه شايفها مفتوحة.
          if (giveUp && entity == 'shift_close' && localId != null) {
            await _reopenShift(db, localId);
          }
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
      deferred: deferred,
      pending: pending,
      message: pending > 0
          ? trf('فاضل {count} عملية مستنية المزامنة', {'count': pending})
          : null,
    );
  }

  /// بصمة حضور مسجّلة أوفلاين: بتتبعت بجلسة الموظف نفسها (الكوكي اللي
  /// اتخزن وقت آخر بصمة ناجحة) مش بجلسة الجهاز.
  Future<Map<String, dynamic>> _pushAttendanceClock(Database db, Map<String, dynamic> payload) async {
    final rows = await db.query('app_meta', where: 'key = ?', whereArgs: ['att_cookie'], limit: 1);
    final cookie = rows.isEmpty ? null : (rows.first['value'] ?? '').toString();
    if (cookie == null || cookie.isEmpty) {
      throw ApiException(tr('بصمة الموظف محتاجة تسجيل دخول مرة واحدة والنت شغال'), code: 'no_att_session');
    }
    final temp = ApiClient(baseUrl: api.baseUrl, tenantSlug: api.tenantSlug, deviceId: api.deviceId)
      ..sessionCookie = cookie;
    try {
      return await temp.raw('POST', '/api/attendance/clock', body: {
        if (payload['branch_id'] != null) 'branch_id': payload['branch_id'],
      });
    } finally {
      try {
        await temp.logout();
      } catch (_) {
        // مش مهم.
      }
    }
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
        throw ApiException(tr('الصنف لسه ما اتزامنش — التشغيلة هتتبعت بعديه'), code: 'network');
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
          // مش مشكلة شبكة: صنف في الفاتورة نفسه لسه ما اترفعش. قبل كده كان
          // بيتعامل كخطأ شبكة → الطابور كله يقف ويفضل يعيد المحاولة في صمت.
          throw ApiException(
            tr('في صنف في الفاتورة لسه ما اتزامنش — لازم الصنف يتزامن الأول'),
            code: 'pending_deps',
          );
        }
        item['product_id'] = serverProduct;
        item.remove('local_product_id');
        resolvedItems.add(item);
      }
      out['items'] = resolvedItems;
      // العميل: التطبيق بيشتغل بمعرّف محلي — بنحوّله لمعرّف السيرفر.
      final customerLocal = (out['customer_id'] as num?)?.toInt();
      if (customerLocal != null && customerLocal > 0) {
        final rows = await db.query('customers', where: 'id = ?', whereArgs: [customerLocal], limit: 1);
        if (rows.isNotEmpty) {
          final serverCustomer = (rows.first['server_id'] as num?)?.toInt();
          if (serverCustomer == null) {
            throw ApiException(
            tr('العميل لسه ما اتزامنش — لازم العميل يتزامن الأول'),
            code: 'pending_deps',
          );
          }
          out['customer_id'] = serverCustomer;
        }
      }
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
          throw ApiException(tr('الصنف مش متزامن قبل كده — لازم يتعمل أول مرة'), code: 'missing_server_id');
        }
        return OutboxRequest('PUT', '/api/products/$serverId', payload);
      case 'batch':
        if (op == 'create') return OutboxRequest('POST', '/api/batches', payload);
        if (serverId == null) {
          throw ApiException(tr('التشغيلة مش متزامنة قبل كده'), code: 'missing_server_id');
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
      case 'sale_collect':
        // POST /api/sales/:id/collect {amount, method, note}
        final saleId = payload['sale_id'];
        if (saleId == null) {
          throw ApiException(tr('الفاتورة مش متزامنة قبل كده — التحصيل هيتم بعد المزامنة'),
              code: 'missing_server_id');
        }
        return OutboxRequest('POST', '/api/sales/$saleId/collect', payload);
      case 'customer_payment':
        return OutboxRequest('POST', '/api/customer-payment', payload);
      case 'supplier_payment':
        return OutboxRequest('POST', '/api/supplier-payment', payload);
      case 'purchase_order':
        return OutboxRequest('POST', '/api/purchase-orders', payload);
      case 'salary_item_create':
        return OutboxRequest('POST', '/api/salary-items', payload);
      case 'salary_item_delete':
        final id = payload['server_id'];
        if (id == null) throw ApiException(tr('البند مش متزامن قبل كده'), code: 'missing_server_id');
        return OutboxRequest('DELETE', '/api/salary-items/$id', payload);
      case 'sale_cancel':
        return OutboxRequest('POST', '/api/sales/${payload['sale_id']}/cancel', payload);
      case 'substitute':
        return OutboxRequest('POST', '/api/products/${payload['product_id']}/substitutes', payload);
      // ===== الغياب والإجازات =====
      case 'absence_create':
        return OutboxRequest('POST', '/api/absences', payload);
      case 'absence_update':
        final id = payload['server_id'];
        if (id == null) throw ApiException(tr('الغياب مش متزامن قبل كده'), code: 'missing_server_id');
        return OutboxRequest('PUT', '/api/absences/$id', payload);
      case 'absence_delete':
        final id = payload['server_id'];
        if (id == null) throw ApiException(tr('الغياب مش متزامن قبل كده'), code: 'missing_server_id');
        return OutboxRequest('DELETE', '/api/absences/$id', payload);
      // ===== المرتبات =====
      case 'payroll_adjust':
        final id = payload['server_id'];
        if (id == null) throw ApiException(tr('سطر المرتب مش متزامن قبل كده'), code: 'missing_server_id');
        return OutboxRequest('PUT', '/api/payroll/$id', payload);
      case 'payroll_pay':
        final id = payload['server_id'];
        if (id == null) throw ApiException(tr('سطر المرتب مش متزامن قبل كده'), code: 'missing_server_id');
        return OutboxRequest('PUT', '/api/payroll/$id', payload);
      // ===== المستخدمون =====
      case 'user_create':
        return OutboxRequest('POST', '/api/users', payload);
      case 'user_update':
        final id = payload['server_id'] ?? payload['id'];
        if (id == null) throw ApiException(tr('المستخدم مش متزامن قبل كده'), code: 'missing_server_id');
        return OutboxRequest('PUT', '/api/users/$id', payload);
      // ===== الإعدادات =====
      case 'settings_save':
        return OutboxRequest('POST', '/api/settings', payload);
      case 'stocktake_apply':
        return OutboxRequest('POST', '/api/stocktake/apply', payload);
      default:
        throw ApiException(trf('نوع غير معروف في طابور المزامنة: {entity}', {'entity': entity}),
            code: 'unknown_entity');
    }
  }

  /// إعادة فتح وردية اترفض إغلاقها على السيرفر.
  Future<void> _reopenShift(Database db, int shiftId) async {
    try {
      await db.update(
        'shifts',
        {'status': 'open', 'counted_cash': null, 'expected_cash': null, 'difference': null, 'closed_at': null},
        where: 'id = ?',
        whereArgs: [shiftId],
      );
    } catch (_) {
      // الوردية مش موجودة — بنكمل.
    }
  }

  /// رجوع كميات مرتجع اترفض: بنخصمها من التشغيلات من تاني ونمسح سطوره.
  Future<void> _revertReturn(Database db, int returnId) async {
    try {
      final items = await db.query('return_items', where: 'return_id = ?', whereArgs: [returnId]);
      for (final item in items) {
        final batchId = (item['batch_id'] as num?)?.toInt();
        final qty = (item['qty_strips'] as num?)?.toDouble() ?? 0;
        if (batchId == null || qty <= 0) continue;
        await db.rawUpdate(
          'UPDATE batches SET qty_strips = ROUND(qty_strips - ?, 3) WHERE id = ?',
          [qty, batchId],
        );
      }
      await db.delete('return_items', where: 'return_id = ?', whereArgs: [returnId]);
      await db.delete('returns', where: 'id = ?', whereArgs: [returnId]);
    } catch (_) {
      // القاعدة مش متاحة — بنكمل.
    }
  }

  /// رجوع تحصيل آجل اترفض نهائيًا: نرجّع credit_collected ونزوّد رصيد العميل
  /// بالمبلغ اللي كنا لسه شايلينه عليه.
  Future<void> _revertCollect(Database db, int saleId, Map<String, dynamic> payload) async {
    final amount = _numOrNull(payload['amount']) ?? 0;
    try {
      final rows = await db.query('sales',
          columns: ['credit_collected', 'credit_collected_at', 'customer_id'],
          where: 'id = ?',
          whereArgs: [saleId],
          limit: 1);
      if (rows.isEmpty) return;
      final collected = _numOrNull(rows.first['credit_collected']) ?? 0;
      final left = collected - amount;
      final restored = left > 0.005 ? left : 0.0;
      await db.update(
        'sales',
        {
          'credit_collected': restored,
          'credit_collected_at': restored > 0 ? rows.first['credit_collected_at'] : null,
        },
        where: 'id = ?',
        whereArgs: [saleId],
      );
      final customerId = (rows.first['customer_id'] as num?)?.toInt() ??
          (payload['local_customer_id'] as num?)?.toInt();
      if (customerId != null && amount > 0) {
        await db.rawUpdate(
          'UPDATE customers SET balance = ROUND((COALESCE(balance, 0) + ?) * 100) / 100 WHERE id = ?',
          [amount, customerId],
        );
      }
    } catch (_) {
      // الفاتورة/العميل مش موجود — بنكمل.
    }
  }

  /// رجوع رصيد العميل لو فاتورة آجل اترفضت نهائيًا.
  Future<void> _revertCredit(Database db, Map<String, dynamic> payload) async {
    final customerId = (payload['customer_id'] as num?)?.toInt();
    final credit = _numOrNull(payload['paid_credit']) ?? 0;
    if (customerId == null || credit <= 0) return;
    try {
      await db.rawUpdate(
        'UPDATE customers SET balance = ROUND((COALESCE(balance, 0) - ?) * 100) / 100 WHERE id = ?',
        [credit, customerId],
      );
    } catch (_) {
      // العميل مش موجود — بنكمل.
    }
  }

  /// رقم من رد السيرفر (بييجي string أو num أو فاضي).
  static double? _numOrNull(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    final text = v.toString().trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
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
        // السيرفر بيرجع {id, code, total, subtotal, discount, offer_discount,
        // rounding_amount} — أرقامه هي المرجع، فبنكتبها فوق المحسوب محليًا.
        final code = (response['code'] ?? '').toString();
        await db.update('sales', {
          'server_id': newServerId,
          if (code.isNotEmpty) 'invoice_no': code,
          if (_numOrNull(response['total']) != null) 'total': _numOrNull(response['total']),
          if (_numOrNull(response['subtotal']) != null) 'subtotal': _numOrNull(response['subtotal']),
          if (_numOrNull(response['discount']) != null) 'discount': _numOrNull(response['discount']),
        }, where: 'id = ?', whereArgs: [localId]);
      case 'return':
        // مبلغ المرتجع من رد السيرفر (price_after) مش بحساب محلي.
        final amount = _numOrNull(response['amount']) ??
            _numOrNull(response['refund']) ??
            _numOrNull(response['total']);
        final refundMethod = (response['refund_method'] ?? '').toString();
        final returnNo = (response['return_no'] ?? response['code'] ?? '').toString();
        await db.update('returns', {
          'server_id': newServerId,
          if (amount != null) 'total': amount,
          if (refundMethod.isNotEmpty) 'refund_method': refundMethod,
          if (returnNo.isNotEmpty) 'invoice_no': returnNo,
        }, where: 'id = ?', whereArgs: [localId]);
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
      case 'absence_create':
        await db.update('absences', {'server_id': newServerId, 'status': 'synced'},
            where: 'id = ?', whereArgs: [localId]);
      case 'absence_update':
        await db.update('absences', {'status': 'synced'}, where: 'id = ?', whereArgs: [localId]);
      case 'absence_delete':
        await db.delete('absences', where: 'id = ?', whereArgs: [localId]);
      case 'payroll_adjust':
      case 'payroll_pay':
        await db.update('payroll_rows', {'status': 'synced'}, where: 'id = ?', whereArgs: [localId]);
      case 'user_create':
        await db.update('app_users', {'server_id': newServerId, 'status': 'synced'},
            where: 'id = ?', whereArgs: [localId]);
      case 'user_update':
        await db.update('app_users', {'status': 'synced'}, where: 'id = ?', whereArgs: [localId]);
      case 'settings_save':
        break;
      case 'stocktake_apply':
        await db.delete('stocktake_drafts', where: 'session_id = ?', whereArgs: [localId]);
        break;
      case 'purchase_order':
        // السيرفر بيرجّع الأمر من غير كود في بعض الأحيان — بنجيبه من القايمة.
        var code = (response['code'] ?? '').toString();
        if (code.isEmpty) {
          try {
            final res = await api.raw('GET', '/api/purchase-orders');
            for (final row in ((res['rows'] as List?) ?? const []).whereType<Map>()) {
              if ((row['id'] as num?)?.toInt() == newServerId) {
                code = (row['code'] ?? '').toString();
                break;
              }
            }
          } catch (_) {
            // نكمل من غير كود — الرقم موجود.
          }
        }
        await db.update(
          'purchase_orders',
          {
            'server_id': newServerId,
            'code': code,
            'sync_status': 'synced',
          },
          where: 'id = ?',
          whereArgs: [localId],
        );
        break;
      case 'attendance_clock':
        // نعلّم البصمة اللي اتبعتت بس (بنفس وقتها).
        final at = (response['at'] ?? '').toString();
        await db.update(
          'attendance_log',
          {'status': 'synced'},
          where: at.isEmpty ? "status = 'pending'" : "status = 'pending' AND at = ?",
          whereArgs: at.isEmpty ? null : [at],
        );
        break;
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
