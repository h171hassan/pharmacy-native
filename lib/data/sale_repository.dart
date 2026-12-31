import 'dart:convert';
import '../app/i18n.dart';
import '../app/qty_format.dart';
import 'dart:math';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'cart_math.dart';
import 'pricing_math.dart';
import 'pharmacy_code.dart';
import 'local_db.dart';
import 'party_models.dart';
import 'product_models.dart';
import 'stock_math.dart';
import 'api_client.dart';
import 'sync_engine.dart';


/// نتيجة إنشاء فاتورة.
class SaleResult {
  const SaleResult({
    required this.saleId,
    required this.invoiceNo,
    required this.total,
    required this.shortages,
    required this.deducted,
  });

  final int saleId;
  final String invoiceNo;
  final double total;
  final List<String> shortages;

  /// كل تشغيلة اتخصم منها كام: (batchId, qty).
  final Map<int, double> deducted;

  bool get ok => shortages.isEmpty;
}

/// مستودع الفواتير — الخصم من التشغيلات والكتابة المحلية في ترانزاكشن واحد.
class SaleRepository {
  SaleRepository({Database? db}) : _injected = db;

  final Database? _injected;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  /// إنشاء فاتورة: خصم FEFO من التشغيلات + حفظ الفاتورة + سطر مزامنة.
  Future<SaleResult> createSale(
    Cart cart, {
    required String paymentMethod,
    required double paid,
    String userName = '',
    int? branchId,
    DateTime? now,
    double? totalOverride,
    int? customerId,
    String couponCode = '',
    int loyaltyPoints = 0,
    /// توزيع المدفوع على طرق الدفع (كاش/كارت/محفظة/آجل) — للدفع المقسّم.
    Map<String, double>? paidParts,

    /// إجمالي الفاتورة بمعادلة السيرفر (عروض + خصم + ضريبة + تقريب) —
    /// هو المرجع: الإجمالي اللي بيتخزن واللي بيتحسب عليه الباقي.
    CartTotals? totals,

    /// تجاوز حد الائتمان بموافقة مدير (بيتسجل مع الفاتورة والطلب).
    bool creditOverride = false,
    String creditOverrideBy = '',
    String approvalPin = '',
    String approvalPassword = '',
  }) async {
    final db = await _db;
    final when = now ?? DateTime.now();
    if (db == null) {
      return SaleResult(saleId: -1, invoiceNo: '', total: cart.total, shortages: const [], deducted: const {});
    }

    return db.transaction((txn) async {
      final shortages = <String>[];
      final deducted = <int, double>{};
      final itemRows = <Map<String, Object?>>[];

      for (final line in cart.lines) {
        final rows = await txn.query('batches', where: 'product_id = ?', whereArgs: [line.productId]);
        final all = rows.map(Batch.fromDb).toList();
        // رصيد الفرع الحالي بس (زائد التشغيلات من غير فرع) — زي الكارت في الكاشير.
        final batches = branchId == null
            ? all
            : all.where((b) => b.branchId == null || b.branchId == branchId).toList();
        final localAvailable = StockMath.sellableStrips(batches.map((b) => b.toLike()), now: when);
        // مصدر واحد للحقيقة: نفس الرقم اللي الكارت بيعرضه. لو التشغيلات المحلية
        // فاضية (بعد إعادة تهيئة أو قبل سحب التشغيلات) بنعتمد رصيد السيرفر
        // المسحوب — ممنوع الكارت يقول ٨ والسلة تقول ٠.
        final serverStock = await _serverStockOf(txn, line.productId);
        final available = localAvailable > serverStock ? localAvailable : serverStock;
        // بنخصم من التشغيلات المحلية اللي عندنا (FEFO)، والباقي بيتغطى من رصيد
        // السيرفر — السيرفر هو اللي بيرفض لو الرصيد الحقيقي أقل.
        final toDeduct = line.strips > localAvailable ? localAvailable : line.strips;
        final allocation = toDeduct <= 0
            ? StockMath.allocate(const [], 0, today: when)
            : StockMath.allocate(batches.map((b) => b.toLike()), toDeduct, today: when);
        if (available + 0.0001 < line.strips) {
          shortages.add(trf(
              '{name}: المتاح {available} وانت طالب {requested}',
              {
                'name': line.name,
                'available': _packsLabel(available, line),
                'requested': _packsLabel(line.strips, line),
              }));
          continue;
        }
        // الخصم من المخزون بيتم لكل تشغيلة (batch) على حدة،
        // لكن سطر الفاتورة واحد للصنف: الكمية والإجمالي بيتكتبوا مرة واحدة
        // عشان الصنف مايطلعش سطرين في الفاتورة والإجمالي مايتكررش.
        for (final alloc in allocation.allocations) {
          final batch = batches.firstWhere((b) => b.id == alloc.batch.id);
          final remaining = batch.qtyStrips - alloc.qty;
          await txn.update('batches', {'qty_strips': remaining < 0 ? 0 : remaining},
              where: 'id = ?', whereArgs: [batch.id]);
          deducted[batch.id!] = (deducted[batch.id!] ?? 0) + alloc.qty;
        }
        itemRows.add({
          'product_id': line.productId,
          'product_name': line.name,
          // التشغيلة اللي اتصرف منها أول شريط — المرجع لو رجع مرتجع.
          'batch_id': allocation.allocations.isEmpty
              ? null
              : batches
                  .firstWhere((b) => b.id == allocation.allocations.first.batch.id)
                  .id,
          'qty_strips': line.strips,
          'unit': line.unit.name,
          'unit_factor': line.unit == SellUnit.box
              ? (line.unitsPerBox <= 0 ? 1 : line.unitsPerBox)
              : line.unit == SellUnit.unit
                  ? (line.unitsPerStrip <= 0 ? 1 : 1 / line.unitsPerStrip)
                  : 1,
          'qty': line.qty,
          // سعر الشريط (زي السيرفر) — التقارير والمرتجع بيحسبوا بيه.
          'price': line.stripUnitPrice,
          'discount': line.discount,
          'total': line.total,
        });
      }

      if (shortages.isNotEmpty) {
        // نرجع الترانزاكشن كله — مفيش فاتورة ناقصة.
        throw SaleException(shortages);
      }

      // رقم الفاتورة: <كود الصيدلية>-<تسلسل ٦ أرقام> (بيتولّد أوفلاين).
      final invoiceNo = await PharmacyCode.nextInvoiceNo(txn);
      final clientUuid = _uuid();
      final invoiceTotal = totalOverride ?? totals?.total ?? cart.total;
      final payment = CheckoutMath.settle(invoiceTotal, paid);
      final applied = invoiceTotal;
      // توزيع المدفوع على طرق الدفع — الدرج والوردية بيتحسبوا منه.
      final parts = <String, double>{
        'cash': _paidPart(paidParts, 'cash', paymentMethod, applied),
        'card': _paidPart(paidParts, 'card', paymentMethod, applied),
        'wallet': _paidPart(paidParts, 'wallet', paymentMethod, applied),
        'credit': _paidPart(paidParts, 'credit', paymentMethod, applied),
      };
      // حماية في المستودع نفسه: مفيش فاتورة بمدفوع أقل من الإجمالي
      // (الناقص لازم يتحوّل آجل على عميل). الشاشة بتمنعها كمان.
      final covered = parts.values.fold<double>(0, (a, b) => a + (b > 0 ? b : 0));
      if (covered + 0.005 < invoiceTotal) {
        throw SaleException([
          trf('المدفوع أقل من الإجمالي — المطلوب {total} والمدفوع {paid}', {
            'total': invoiceTotal.toStringAsFixed(2),
            'paid': covered.toStringAsFixed(2),
          }),
        ]);
      }

      final saleId = await txn.insert('sales', {
        'invoice_no': invoiceNo,
        'client_uuid': clientUuid,
        'status': 'completed',
        'payment_method': paymentMethod,
        'subtotal': totals?.subtotal ?? cart.subtotal,
        'discount': totals?.discountApplied ?? (cart.linesDiscount + cart.invoiceDiscount),
        'total': invoiceTotal,
        'paid': payment.paid,
        'change_due': payment.change,
        'paid_cash': parts['cash'],
        'paid_card': parts['card'],
        'paid_wallet': parts['wallet'],
        'paid_credit': parts['credit'],
        'user_name': userName,
        'branch_id': branchId,
        // العميل لازم يتخزن على الفاتورة — عليه بيانات المرتجع والتقارير.
        'customer_id': customerId,
        'created_at': when.toIso8601String(),
        // الضريبة والتقريب بيتخزنوا مع الفاتورة عشان الإيصال الكامل
        // (صفحة الفواتير) يطبع نفس أرقام الكاشير بالحرف.
        'tax_amount': totals?.taxAmount ?? 0,
        'rounding_amount': totals?.roundingAmount ?? 0,
        'credit_override': creditOverride ? 1 : 0,
        'credit_override_by': creditOverrideBy.isEmpty ? null : creditOverrideBy,
        'credit_collected': 0,
      });

      for (final item in itemRows) {
        await txn.insert('sale_items', {...item, 'sale_id': saleId});
      }

      // الآجل بيزوّد رصيد العميل بالمبلغ المتبقي بالظبط (مرة واحدة).
      final creditPart = parts['credit'] ?? 0;
      if (creditPart > 0 && customerId != null) {
        await txn.rawUpdate(
          'UPDATE customers SET balance = ROUND((COALESCE(balance, 0) + ?) * 100) / 100 WHERE id = ?',
          [creditPart, customerId],
        );
      }

      await txn.insert('outbox', {
        'entity': 'sale',
        'op': 'create',
        'local_id': saleId,
        // نفس عقد /api/checkout في النظام الحالي (من كود الواجهة الشغالة).
        'payload': jsonEncode({
          'client_uuid': clientUuid,
          'branch_id': branchId,
          'customer_id': customerId,
          'discount': cart.linesDiscount + cart.invoiceDiscount,
          'offline_cashier_email': userName,
          // السيرفر بيرفض الفاتورة لو مجموع المدفوع مش مساوي للإجمالي،
          // فبنبعت الإجمالي على طريقة الدفع المختارة، والباقي بيتحسب على الجهاز.
          // توزيع المدفوع: المقسّم بيجي جاهز من شاشة الدفع، وغير كده كله على
          // طريقة الدفع المختارة. السيرفر بيرفض لو المجموع مش مساوي للإجمالي.
          'paid_cash': _paidPart(paidParts, 'cash', paymentMethod, applied),
          'paid_card': _paidPart(paidParts, 'card', paymentMethod, applied),
          'paid_wallet': _paidPart(paidParts, 'wallet', paymentMethod, applied),
          'paid_credit': _paidPart(paidParts, 'credit', paymentMethod, applied),
          'paid_insurance': 0,
          'insurance_company_id': null,
          'coupon_code': couponCode,
          'loyalty_points': loyaltyPoints,
          'items': [
            for (final l in cart.lines)
              {
                'local_product_id': l.productId,
                'product_id': null,
                'name': l.name,
                // الوحدة اللي المستخدم اختارها + الكمية بيها.
                'unit': sellUnitCode(l.unit),
                'qty_units': l.qty,
                'unit_factor': l.unit == SellUnit.box
                    ? (l.unitsPerBox <= 0 ? 1 : l.unitsPerBox)
                    : l.unit == SellUnit.unit
                        ? (l.unitsPerStrip <= 0 ? 1 : 1 / l.unitsPerStrip)
                        : 1,
                'qty_strips': l.strips,
                // السيرفر بيستقبل سعر الوحدة المختارة (علبة/شريط/قرص) ويخزّن
                // بنفسه سعر الشريط = السعر ÷ unit_factor.
                'unit_price': l.unitPrice,
                // سعر العلبة = سعر الشريط × شرايط العلبة (مش سعر الوحدة المفردة).
                'price_box': l.unit == SellUnit.box ? l.unitPrice : l.stripUnitPrice * l.unitsPerBox,
                'strips_per_box': l.unitsPerBox,
              }
          ],
          // بيانات محلية للعرض بعد المزامنة (السيرفر بيرجع الكود بنفسه)
          // تجاوز حد الائتمان: بيتسجل مع الفاتورة وبيتبعت للسيرفر مع مين وافق.
          if (creditOverride) 'credit_override': true,
          if (creditOverride && approvalPin.isNotEmpty) 'approval_pin': approvalPin,
          if (creditOverride && approvalPassword.isNotEmpty) 'approval_password': approvalPassword,
          if (creditOverride && creditOverrideBy.isNotEmpty) 'credit_override_by': creditOverrideBy,
          'local_invoice_no': invoiceNo,
          'local_total': payment.total,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': when.toIso8601String(),
      });

      return SaleResult(
        saleId: saleId,
        invoiceNo: invoiceNo,
        total: payment.total,
        shortages: const [],
        deducted: deducted,
      );
    });
  }

  /// الباقي على فاتورة آجل من السيرفر (`GET /api/customers/:id/invoices`).
  ///
  /// المرجع هو السيرفر — لأنه بيقل بالمرتجعات كمان. التطبيق مايحسبهوش بنفسه.
  Future<double?> creditRemainingFromServer({
    required int customerId,
    required int saleId,
    ApiClient? api,
  }) async {
    try {
      final client = api ?? await ApiClient.fromSettings();
      final res = await client.raw('GET', '/api/customers/$customerId/invoices');
      final rows = (res['rows'] as List?) ?? const [];
      for (final raw in rows.whereType<Map>()) {
        if ((raw['sale_id'] as num?)?.toInt() != saleId) continue;
        final value = raw['remaining'];
        final parsed = value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
        if (parsed != null) return parsed;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// «تم الدفع» على فاتورة آجل: بيسجل التحصيل على الفاتورة، بيقلل رصيد العميل،
  /// وبيرفع سطر `customer_payment` للسيرفر (نفس مسار تحصيل العملاء الموجود).
  Future<double> collectCredit(int saleId, {String method = 'cash', String userName = ''}) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    return db.transaction((txn) async {
      final rows = await txn.query('sales', where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (rows.isEmpty) throw StateError(tr('الفاتورة مش موجودة'));
      final sale = rows.first;
      final credit = (sale['paid_credit'] as num?)?.toDouble() ?? 0;
      final collected = (sale['credit_collected'] as num?)?.toDouble() ?? 0;
      final remaining = (credit - collected);
      if (remaining <= 0.005) {
        throw StateError(tr('الفاتورة دي متحصلة بالفعل'));
      }
      final customerId = (sale['customer_id'] as num?)?.toInt();
      if (customerId == null) throw StateError(tr('الفاتورة مش على عميل'));

      final when = DateTime.now().toIso8601String();
      await txn.update(
        'sales',
        {
          'credit_collected': (collected + remaining),
          'credit_collected_at': when,
        },
        where: 'id = ?',
        whereArgs: [saleId],
      );

      final customerRows = await txn.query('customers', where: 'id = ?', whereArgs: [customerId], limit: 1);
      if (customerRows.isEmpty) throw StateError(tr('العميل مش موجود'));
      final customer = Customer.fromDb(customerRows.first);
      final newBalance = CreditMath.balanceAfterPayment(customer.balance, remaining);
      await txn.update('customers', {'balance': newBalance}, where: 'id = ?', whereArgs: [customerId]);

      await txn.insert('outbox', {
        // POST /api/sales/:id/collect — تحصيل الفاتورة نفسها (عقد السيرفر).
        'entity': 'sale_collect',
        'op': 'create',
        'local_id': saleId,
        'payload': jsonEncode({
          'sale_id': (sale['server_id'] as num?)?.toInt(),
          'amount': remaining,
          'method': method,
          'note': userName,
          'local_invoice_no': sale['invoice_no'],
          'local_customer_id': customerId,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': when,
      });
      return newBalance;
    });
  }

  /// حالة رفع تحصيل الآجل: done / pending / failed مع رسالة السيرفر.
  Future<({String status, String? error})> collectState(int saleId) async {
    final db = await _db;
    if (db == null) return (status: 'pending', error: null);
    final rows = await db.query('outbox',
        where: "entity = 'sale_collect' AND local_id = ?",
        whereArgs: [saleId],
        orderBy: 'id DESC',
        limit: 1);
    if (rows.isEmpty) return (status: 'done', error: null);
    final status = (rows.first['status'] ?? '').toString();
    final error = (rows.first['last_error'] ?? '').toString();
    if (status == 'done') return (status: 'done', error: null);
    if (status == 'failed' || status == 'conflict') {
      return (status: 'failed', error: error.isEmpty ? null : error);
    }
    return (status: 'pending', error: error.isEmpty ? null : error);
  }

  /// تعليق فاتورة (من غير خصم من المخزون).
  Future<int> holdSale(Cart cart, {String userName = ''}) async {
    final db = await _db;
    if (db == null) return -1;
    return db.insert('sales', {
      'status': 'held',
      'cart_json': jsonEncode({
        'invoice_discount': cart.invoiceDiscount,
        'lines': [
          for (final l in cart.lines)
            {
              'product_id': l.productId,
              'name': l.name,
              'unit_price': l.unitPrice,
              'qty': l.qty,
              'unit': l.unit.name,
              'units_per_box': l.unitsPerBox,
              // وحدات القرص وفئة الصنف — بدونهم الفاتورة المعلّقة ترجع شرائط
              // والقرص يتحول ١٠ شرائط، والعروض المرتبطة بالفئة ما تتطبقش.
              'units_per_strip': l.unitsPerStrip,
              'unit_label': l.unitLabel,
              'category': l.category,
              'available_strips': l.availableStrips,
              'discount': l.discount,
            }
        ],
      }),
      'subtotal': cart.subtotal,
      'total': cart.total,
      'user_name': userName,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> heldSales() async {
    final db = await _db;
    if (db == null) return const [];
    return db.query('sales', where: "status = 'held'", orderBy: 'created_at DESC');
  }

  Cart? cartFromHeld(Map<String, Object?> row) {
    try {
      final json = (jsonDecode((row['cart_json'] ?? '{}').toString()) as Map).cast<String, dynamic>();
      final lines = <CartLine>[];
      for (final raw in (json['lines'] as List? ?? const [])) {
        final m = (raw as Map).cast<String, dynamic>();
        lines.add(CartLine(
          productId: (m['product_id'] as num).toInt(),
          name: (m['name'] ?? '').toString(),
          unitPrice: (m['unit_price'] as num).toDouble(),
          qty: (m['qty'] as num).toInt(),
          // الوحدة بتترجع زي ما كانت (علبة/شريط/قرص) — قبل كده أي وحدة غير
          // العلبة كانت ترجع شريط، فالقرص يتحول ١٠ شرائط بسعره الغلط.
          unit: _unitFromName((m['unit'] ?? 'strip').toString()),
          unitsPerBox: (m['units_per_box'] as num?)?.toInt() ?? 1,
          unitsPerStrip: (m['units_per_strip'] as num?)?.toInt() ?? 0,
          unitLabel: (m['unit_label'] ?? '').toString(),
          category: (m['category'] ?? '').toString(),
          availableStrips: (m['available_strips'] as num?)?.toInt() ?? 0,
          discount: (m['discount'] as num?)?.toDouble() ?? 0,
        ));
      }
      return Cart(lines: lines, invoiceDiscount: (json['invoice_discount'] as num?)?.toDouble() ?? 0);
    } catch (_) {
      return null;
    }
  }

  /// فاتورة معلّقة → سلة جاهزة للاستكمال.
  ///
  /// المعلّقة المحلية عندها `cart_json`، لكن الفاتورة المعلّقة اللي **جاية من
  /// السيرفر** (اتعلّقت على جهاز تاني) مالهاش `cart_json` — عندها سطور في
  /// `sale_items` بس. قبل كده الاستكمال كان بيرجّع سلة فاضية فالفاتورة
  /// «مبتتفتحش». دلوقتي بنبنيها من سطور الفاتورة نفسها.
  Future<Cart?> cartForHeld(Map<String, Object?> row) async {
    final local = cartFromHeld(row);
    if (local != null && local.lines.isNotEmpty) return local;
    final db = await _db;
    if (db == null) return null;
    final saleId = (row['id'] as num?)?.toInt();
    if (saleId == null) return null;
    final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
    if (items.isEmpty) return null;
    final ids = items.map((i) => (i['product_id'] as num).toInt()).toSet().toList();
    final products = ids.isEmpty
        ? const <Map<String, Object?>>[]
        : await db.query('products',
            columns: ['id', 'units_per_box', 'tablets_per_strip', 'category'],
            where: 'id IN (${List.filled(ids.length, '?').join(',')})',
            whereArgs: ids);
    final byId = {for (final p in products) (p['id'] as num).toInt(): p};
    final lines = <CartLine>[];
    for (final item in items) {
      final productId = (item['product_id'] as num).toInt();
      final strips = (item['qty_strips'] as num?)?.toDouble() ?? 0;
      if (strips <= 0) continue;
      final unit = _unitFromName((item['unit'] ?? 'strip').toString());
      final factor = (item['unit_factor'] as num?)?.toDouble() ?? 1;
      final priceStrip = (item['price'] as num?)?.toDouble() ?? 0;
      final qty = (item['qty'] as num?)?.toInt() ??
          (factor > 0 ? (strips / factor).round() : strips.round());
      final p = byId[productId];
      lines.add(CartLine(
        productId: productId,
        name: (item['product_name'] ?? '').toString(),
        // سعر الوحدة المختارة = سعر الشريط × معامل الوحدة.
        unitPrice: priceStrip * (factor > 0 ? factor : 1),
        qty: qty <= 0 ? strips.round() : qty,
        unit: unit,
        unitsPerBox: (p?['units_per_box'] as num?)?.toInt() ?? 1,
        unitsPerStrip: (p?['tablets_per_strip'] as num?)?.toInt() ?? 0,
        category: (p?['category'] ?? '').toString(),
        discount: (item['discount'] as num?)?.toDouble() ?? 0,
      ));
    }
    if (lines.isEmpty) return null;
    // خصم الفاتورة = الفرق بين مجموع السطور وإجمالي الفاتورة اللي السيرفر
    // حفظه (السيرفر مرجع للأرقام). لو خصمنا عمود discount كمان، الخصم
    // بيتحسب مرتين والإجمالي يطلع أقل من اللي على السيرفر.
    final gross = lines.fold<double>(0, (a, l) => a + l.total);
    final rowTotal = (row['total'] as num?)?.toDouble();
    final invoiceDiscount =
        rowTotal != null && gross - rowTotal > 0.005 ? Cart.round2(gross - rowTotal) : 0.0;
    return Cart(lines: lines, invoiceDiscount: invoiceDiscount);
  }

  /// بعد استكمال فاتورة معلّقة: المعلّقة القديمة بتتقفل (مش تتساب معلّقة
  /// للأبد وتظهر تاني في القايمة). لو كانت متزامنة، الإلغاء بيتبعت للسيرفر
  /// من نفس طابور المزامنة.
  Future<void> closeHeldAfterResume(int saleId) => _closeHeld(saleId, tr('اتكملت على الجهاز'));

  /// إغلاق معلّقة: بتخرج من قايمة المعلّقة، ولو كانت متزامنة الإلغاء بيتبعت
  /// للسيرفر (من غير كده السحب بيرجّعها معلّقة تاني وتفضل تظهر للأبد).
  Future<void> _closeHeld(int saleId, String reason) async {
    final db = await _db;
    if (db == null) return;
    try {
      final rows = await db.query('sales', columns: ['server_id'], where: 'id = ?', whereArgs: [saleId], limit: 1);
      if (rows.isEmpty) return;
      final serverId = (rows.first['server_id'] as num?)?.toInt();
      await db.update('sales', {'status': 'cancelled'}, where: 'id = ?', whereArgs: [saleId]);
      if (serverId != null) {
        await db.insert('outbox', {
          'entity': 'sale_cancel',
          'op': 'cancel',
          'local_id': saleId,
          'payload': jsonEncode({'sale_id': serverId, 'reason': reason}),
          'status': 'pending',
          'attempts': 0,
          'created_at': DateTime.now().toIso8601String(),
        });
      }
    } catch (_) {
      // القاعدة مش متاحة — المعلّقة تفضل زي ما هي.
    }
  }

  /// اسم الوحدة المخزّن في cart_json → الوحدة نفسها (الافتراضي شريط).
  static SellUnit _unitFromName(String name) {
    for (final u in SellUnit.values) {
      if (u.name == name) return u;
    }
    return SellUnit.strip;
  }

  /// حذف فاتورة معلّقة من القايمة: بتتقفل محليًا، ولو كانت متزامنة (جاية من
  /// السيرفر أو اترفعت) الإلغاء بيتبعت للسيرفر كمان.
  Future<void> cancelHeld(int saleId) => _closeHeld(saleId, tr('اتلغت من قايمة المعلّقة'));

  /// الفواتير اللي لسه ما اتزامنتش + سبب كل واحدة من طابور المزامنة.
  ///
  /// الفاتورة بتفضل `server_id = null` لو الطابور لسه ما بعتهاش أو السيرفر
  /// رفضها. السبب بيتقري من `outbox.last_error` — من غير كده المستخدم بيشوف
  /// «لسه ما اتزامنتش» ومش عارف ليه.
  Future<List<Map<String, Object?>>> unsyncedSales() async {
    final db = await _db;
    if (db == null) return const [];
    return db.rawQuery('''
      SELECT s.id, s.invoice_no, s.total, s.created_at, s.status,
             o.status AS outbox_status, o.last_error, o.attempts
      FROM sales s
      LEFT JOIN outbox o ON o.local_id = s.id AND o.entity = 'sale'
      WHERE s.server_id IS NULL
        AND COALESCE(s.status, '') <> 'rejected'
        -- المعلّقة مش فاتورة لسه؛ والملغاة بتظهر بس لو كان ليها سطر في الطابور
        -- (اتلغت قبل ما تتزامن) عشان ما تختفيش من الاتنين في صمت.
        AND (COALESCE(s.status, '') NOT IN ('held', 'cancelled')
             OR (s.status = 'cancelled' AND o.id IS NOT NULL))
      ORDER BY s.created_at DESC
    ''');
  }

  /// إعادة محاولة فاتورة واحدة: سطر الطابور يرجع `pending` والفاتورة تتزامن
  /// في أول مزامنة.
  Future<void> retrySync(int saleId) async {
    final db = await _db;
    if (db == null) return;
    final rows = await db.query('outbox',
        columns: ['id'], where: "entity = 'sale' AND local_id = ?", whereArgs: [saleId], limit: 1);
    if (rows.isEmpty) {
      // مفيش سطر في الطابور أصلًا — الفاتورة ما اترفعتش. بنعمل سطر جديد.
      await db.insert('outbox', {
        'entity': 'sale',
        'op': 'create',
        'local_id': saleId,
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      return;
    }
    await db.update('outbox', {'status': 'pending', 'attempts': 0, 'last_error': null},
        where: 'id = ?', whereArgs: [rows.first['id']]);
  }

  /// تنظيف «الفواتير الوهمية»: صفوف اتعملت كفاتورة معلّقة واتقفلت من غير ما
  /// تتحوّل لفاتورة ولا تترفع للسيرفر — مالهاش رقم ولا سطور ولا سطر طابور.
  ///
  /// بيشيلها من القايمة نهائيًا بدل ما تفضل ظاهرة «ملغاة» من غير رقم. مفيش
  /// أي أثر على المخزون أو الدرج: الصفوف دي عمرها ما خصمت مخزون ولا دخلت
  /// حساب الوردية (الوردية بتجمع المكتملة بس)، وبنشترط إنها فاضية من السطور.
  /// بيرجّع عدد الصفوف اللي اتشالت.
  Future<int> purgePhantomSales() async {
    final db = await _db;
    if (db == null) return 0;
    try {
      return await db.rawDelete('''
        DELETE FROM sales
        WHERE server_id IS NULL
          AND status = 'cancelled'
          AND (invoice_no IS NULL OR TRIM(invoice_no) = '')
          AND NOT EXISTS (SELECT 1 FROM sale_items i WHERE i.sale_id = sales.id)
          AND NOT EXISTS (SELECT 1 FROM outbox o WHERE o.entity = 'sale' AND o.local_id = sales.id)
          AND NOT EXISTS (SELECT 1 FROM returns r WHERE r.sale_id = sales.id)
      ''');
    } catch (_) {
      return 0;
    }
  }

  /// تكرار محلي: فاتورتين لسه ما اتزامنتش بنفس `client_uuid` أو نفس رقم
  /// الفاتورة — بيفضل واحدة (اللي عليها server_id لو فيه) والتانية بتتشال لو
  /// فاضية من السطور/المرتجعات/الطابور. بيرجّع عدد اللي اتشال.
  Future<int> dedupeLocalSales() async {
    final db = await _db;
    if (db == null) return 0;
    var removed = 0;
    for (final key in ['client_uuid', 'invoice_no']) {
      try {
        removed += await db.rawDelete('''
          DELETE FROM sales WHERE id IN (
            SELECT a.id FROM sales a
            WHERE COALESCE(a.$key, '') <> ''
              AND a.id > (SELECT MIN(b.id) FROM sales b WHERE b.$key = a.$key)
              AND a.server_id IS NULL
              AND NOT EXISTS (SELECT 1 FROM sale_items i WHERE i.sale_id = a.id)
              AND NOT EXISTS (SELECT 1 FROM returns r WHERE r.sale_id = a.id)
              AND NOT EXISTS (SELECT 1 FROM outbox o WHERE o.entity = 'sale' AND o.local_id = a.id)
          )
        ''');
      } catch (_) {
        // عمود ناقص في قاعدة قديمة — بنكمّل.
      }
    }
    return removed;
  }

  /// فواتير اليوم (للعرض السريع في الكاشير).
  Future<List<Map<String, Object?>>> todaySales({DateTime? now}) async {
    final db = await _db;
    if (db == null) return const [];
    final when = now ?? DateTime.now();
    final start = DateTime(when.year, when.month, when.day).toIso8601String();
    return db.query('sales',
        where: "status = 'completed' AND created_at >= ?", whereArgs: [start], orderBy: 'created_at DESC');
  }

  Future<List<Map<String, Object?>>> itemsOf(int saleId) async {
    final db = await _db;
    if (db == null) return const [];
    return db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
  }

  /// فاتورة رفضها السيرفر نهائيًا: بتخرج من الحساب (الوردية/التقارير/الدرج)
  /// والكميات اللي اتخصمت من التشغيلات بترجع، وسطر الطابور بيتعلّم فشل.
  Future<void> markRejected(int saleId, {String reason = ''}) async {
    final db = await _db;
    if (db == null) return;
    try {
      final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
      for (final item in items) {
        final batchId = (item['batch_id'] as num?)?.toInt();
        final qty = (item['qty_strips'] as num?)?.toDouble() ?? 0;
        if (batchId == null || qty <= 0) continue;
        await db.rawUpdate(
          'UPDATE batches SET qty_strips = ROUND(qty_strips + ?, 3) WHERE id = ?',
          [qty, batchId],
        );
      }
      await db.update('sales', {'status': 'rejected'}, where: 'id = ?', whereArgs: [saleId]);
      await db.update('outbox', {
        'status': 'failed',
        if (reason.isNotEmpty) 'last_error': reason,
      }, where: "entity = 'sale' AND local_id = ?", whereArgs: [saleId]);
    } catch (_) {
      // القاعدة مش متاحة — الفاتورة هتفضل زي ما هي.
    }
  }

  /// «حاول تاني»: سطر الطابور يرجع pending والفاتورة ترجع مكتملة قبل الرفع.
  /// بيرجّع true لو بقت مؤكدة على السيرفر.
  Future<bool> retryRejected(int saleId, {ApiClient? api}) async {
    final db = await _db;
    if (db == null) return false;
    try {
      // الرفض رجّع الكميات للمخزون — لازم نخصمها تاني قبل ما الفاتورة ترجع سارية،
      // وإلا المخزون يبقى زايد بمقدار الفاتورة.
      final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
      for (final item in items) {
        final batchId = (item['batch_id'] as num?)?.toInt();
        final qty = (item['qty_strips'] as num?)?.toDouble() ?? 0;
        if (batchId == null || qty <= 0) continue;
        await db.rawUpdate(
          'UPDATE batches SET qty_strips = ROUND(qty_strips - ?, 3) WHERE id = ?',
          [qty, batchId],
        );
      }
      await db.update('sales', {'status': 'completed'}, where: 'id = ?', whereArgs: [saleId]);
      await db.update('outbox', {'status': 'pending', 'attempts': 0},
          where: "entity = 'sale' AND local_id = ?", whereArgs: [saleId]);
    } catch (_) {
      return false;
    }
    if (api == null) return false;
    try {
      await SyncEngine(api: api, db: db).push();
    } catch (_) {
      return false;
    }
    final state = await syncState(saleId);
    if (state.status != SaleSyncStatus.synced) {
      // لسه مرفوضة — نرجّعها rejected تاني عشان ماتتحسبش.
      await markRejected(saleId, reason: state.error ?? '');
      return false;
    }
    return true;
  }

  /// «احذف البند»: الفاتورة المرفوضة بتتشال من الجهاز (وسطورها).
  Future<void> deleteRejected(int saleId) async {
    final db = await _db;
    if (db == null) return;
    try {
      await db.delete('sale_items', where: 'sale_id = ?', whereArgs: [saleId]);
      await db.delete('sales', where: 'id = ?', whereArgs: [saleId]);
      await db.delete('outbox', where: "entity = 'sale' AND local_id = ?", whereArgs: [saleId]);
    } catch (_) {
      // مش موجودة — تمام.
    }
  }

  /// حالة مزامنة فاتورة بعينها مع السيرفر: اترفعت واتأكدت، ولا مستنية،
  /// ولا السيرفر رفضها. الفحص ده بعد محاولة رفع حقيقية — مش حالة ابتدائية.
  Future<SaleSyncState> syncState(int saleId) async {
    final db = await _db;
    if (db == null) return const SaleSyncState(status: SaleSyncStatus.queued);
    final sales = await db.query('sales',
        columns: ['invoice_no'], where: 'id = ?', whereArgs: [saleId], limit: 1);
    final invoiceNo =
        sales.isEmpty ? null : (sales.first['invoice_no'] ?? '').toString();
    final rows = await db.query('outbox',
        where: "entity = 'sale' AND local_id = ?",
        whereArgs: [saleId],
        orderBy: 'id DESC',
        limit: 1);
    if (rows.isEmpty) {
      return SaleSyncState(status: SaleSyncStatus.synced, invoiceNo: invoiceNo);
    }
    final status = (rows.first['status'] ?? '').toString();
    final error = (rows.first['last_error'] ?? '').toString();
    if (status == 'done') {
      return SaleSyncState(status: SaleSyncStatus.synced, invoiceNo: invoiceNo);
    }
    if (status == 'conflict' || status == 'failed') {
      return SaleSyncState(
        status: SaleSyncStatus.rejected,
        invoiceNo: invoiceNo,
        error: error.isEmpty ? null : error,
      );
    }
    return SaleSyncState(
      status: SaleSyncStatus.queued,
      invoiceNo: invoiceNo,
      error: error.isEmpty ? null : error,
    );
  }

  /// رقم مختصر من غير كسور زيادة (٤ بدل ٤.٠، و٤.٥ زي ما هي).

  /// قيمة طريقة دفع واحدة: من التوزيع لو موجود، وإلا الإجمالي على الطريقة المختارة.
  static double _paidPart(
      Map<String, double>? parts, String key, String method, double applied) {
    if (parts != null) {
      final v = parts[key] ?? 0;
      return v <= 0 ? 0 : v;
    }
    return method == key ? applied : 0;
  }

  /// رصيد الصنف المسحوب من السيرفر (شرائط) — صفر لو مش معروف.
  static Future<double> _serverStockOf(DatabaseExecutor txn, int productId) async {
    try {
      final rows = await txn.query('products',
          columns: ['stock_strips'], where: 'id = ?', whereArgs: [productId], limit: 1);
      if (rows.isEmpty) return 0;
      return (rows.first['stock_strips'] as num?)?.toDouble() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// نفس شكل الكارت: «8 علبة + 1 شريط».
  static String _packsLabel(double strips, CartLine line) => formatPacks(
        strips,
        stripsPerBox: line.unitsPerBox.toDouble(),
        unitsPerStrip: line.unitsPerStrip.toDouble(),
        unitLabel: line.unitLabel.isEmpty ? tr('قرص') : line.unitLabel,
      );

  static String _uuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

}

/// خطأ نقص مخزون — بيوقف الفاتورة كلها.
class SaleException implements Exception {
  SaleException(this.shortages);

  final List<String> shortages;

  String get message => trf('مخزون غير كافي: {list}', {'list': shortages.join(' · ')});

  @override
  String toString() => message;
}

/// حالة مزامنة فاتورة مع السيرفر.
enum SaleSyncStatus { synced, queued, rejected }

class SaleSyncState {
  const SaleSyncState({required this.status, this.invoiceNo, this.error});

  final SaleSyncStatus status;

  /// رقم الفاتورة الرسمي بعد المزامنة (أو المؤقت قبلها).
  final String? invoiceNo;

  /// سبب الرفض من السيرفر، لو اترفضت.
  final String? error;

  bool get synced => status == SaleSyncStatus.synced;
}
