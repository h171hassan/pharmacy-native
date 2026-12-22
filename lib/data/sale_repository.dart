import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'cart_math.dart';
import 'local_db.dart';
import 'product_models.dart';
import 'stock_math.dart';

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
  final Map<int, int> deducted;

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
  }) async {
    final db = await _db;
    final when = now ?? DateTime.now();
    if (db == null) {
      return SaleResult(saleId: -1, invoiceNo: '', total: cart.total, shortages: const [], deducted: const {});
    }

    return db.transaction((txn) async {
      final shortages = <String>[];
      final deducted = <int, int>{};
      final itemRows = <Map<String, Object?>>[];

      for (final line in cart.lines) {
        final rows = await txn.query('batches', where: 'product_id = ?', whereArgs: [line.productId]);
        final batches = rows.map(Batch.fromDb).toList();
        final allocation = StockMath.allocate(batches.map((b) => b.toLike()), line.strips, today: when);
        if (!allocation.fulfilled) {
          shortages.add('${line.name} (ناقص ${allocation.shortfall} شريط)');
          continue;
        }
        for (final alloc in allocation.allocations) {
          final batch = batches.firstWhere((b) => b.id == alloc.batch.id);
          final remaining = batch.qtyStrips - alloc.qty;
          await txn.update('batches', {'qty_strips': remaining < 0 ? 0 : remaining},
              where: 'id = ?', whereArgs: [batch.id]);
          deducted[batch.id!] = (deducted[batch.id!] ?? 0) + alloc.qty;
          itemRows.add({
            'product_id': line.productId,
            'product_name': line.name,
            'batch_id': batch.id,
            'qty_strips': alloc.qty,
            'unit': line.unit.name,
            'qty': line.qty,
            'price': line.unitPrice,
            'discount': line.discount,
            'total': line.total,
          });
        }
      }

      if (shortages.isNotEmpty) {
        // نرجع الترانزاكشن كله — مفيش فاتورة ناقصة.
        throw SaleException(shortages);
      }

      final invoiceNo = _invoiceNumber(when);
      final payment = CheckoutMath.settle(cart.total, paid);
      final saleId = await txn.insert('sales', {
        'invoice_no': invoiceNo,
        'status': 'completed',
        'payment_method': paymentMethod,
        'subtotal': cart.subtotal,
        'discount': cart.linesDiscount + cart.invoiceDiscount,
        'total': payment.total,
        'paid': payment.paid,
        'change_due': payment.change,
        'user_name': userName,
        'branch_id': branchId,
        'created_at': when.toIso8601String(),
      });

      for (final item in itemRows) {
        await txn.insert('sale_items', {...item, 'sale_id': saleId});
      }

      await txn.insert('outbox', {
        'entity': 'sale',
        'op': 'create',
        'local_id': saleId,
        'payload': jsonEncode({
          'invoice_no': invoiceNo,
          'payment_method': paymentMethod,
          'subtotal': cart.subtotal,
          'discount': cart.linesDiscount + cart.invoiceDiscount,
          'total': payment.total,
          'paid': payment.paid,
          'change_due': payment.change,
          'created_at': when.toIso8601String(),
          'items': [
            for (final l in cart.lines)
              {
                'product_id': l.productId,
                'qty_strips': l.strips,
                'unit': l.unit.name,
                'qty': l.qty,
                'price': l.unitPrice,
                'discount': l.discount,
                'total': l.total,
              }
          ],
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
          unit: (m['unit'] ?? 'strip').toString() == 'box' ? SellUnit.box : SellUnit.strip,
          unitsPerBox: (m['units_per_box'] as num?)?.toInt() ?? 1,
          discount: (m['discount'] as num?)?.toDouble() ?? 0,
        ));
      }
      return Cart(lines: lines, invoiceDiscount: (json['invoice_discount'] as num?)?.toDouble() ?? 0);
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelHeld(int saleId) async {
    final db = await _db;
    if (db == null) return;
    await db.update('sales', {'status': 'cancelled'}, where: 'id = ?', whereArgs: [saleId]);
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

  static String _invoiceNumber(DateTime when) {
    final y = when.year.toString();
    final m = when.month.toString().padLeft(2, '0');
    final d = when.day.toString().padLeft(2, '0');
    final hh = when.hour.toString().padLeft(2, '0');
    final mm = when.minute.toString().padLeft(2, '0');
    final ss = when.second.toString().padLeft(2, '0');
    return 'INV-$y$m$d-$hh$mm$ss';
  }
}

/// خطأ نقص مخزون — بيوقف الفاتورة كلها.
class SaleException implements Exception {
  SaleException(this.shortages);

  final List<String> shortages;

  String get message => 'مخزون غير كافي: ${shortages.join(' · ')}';

  @override
  String toString() => message;
}
