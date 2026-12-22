import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/stock_math.dart';

CartLine line(int id, {double price = 10, int qty = 1, SellUnit unit = SellUnit.strip, int perBox = 10, double discount = 0}) =>
    CartLine(
      productId: id,
      name: 'صنف $id',
      unitPrice: price,
      qty: qty,
      unit: unit,
      unitsPerBox: perBox,
      discount: discount,
    );

BatchLike batch(int id, String expiry, int qty) =>
    BatchLike(id: id, batchNo: 'B$id', expiryDate: expiry, qtyStrips: qty);

void main() {
  final today = DateTime(2026, 12, 22);

  group('السلة', () {
    test('جمع سطر جديد', () {
      final cart = const Cart().add(line(1, price: 10, qty: 2));
      expect(cart.subtotal, 20);
      expect(cart.itemCount, 2);
    });

    test('نفس الصنف ونفس الوحدة بيزيد الكمية', () {
      final cart = const Cart().add(line(1)).add(line(1));
      expect(cart.lines.length, 1);
      expect(cart.lines.first.qty, 2);
    });

    test('نفس الصنف بوحدة مختلفة = سطر واحد بالوحدة الأصغر', () {
      final cart = const Cart().add(line(1)).add(line(1, unit: SellUnit.box));
      expect(cart.lines.length, 1);
      expect(cart.lines.first.unit, SellUnit.strip);
      expect(cart.lines.first.qty, 1 + 10);
    });

    test('العلبة بتتحول شرايط صح', () {
      final cart = const Cart().add(line(1, unit: SellUnit.box, qty: 2, perBox: 10));
      expect(cart.stripsCount, 20);
    });

    test('تثبيت الكمية بالشريط بيحول للعلبة لو مضاعف كامل', () {
      final cart = const Cart()
          .add(line(1, unit: SellUnit.box, qty: 1, perBox: 3))
          .setStrips(1, 11);
      // ١١ شريط مش مضاعف للعلبة (٣) → السطر بيتحول للشريط
      expect(cart.lines.first.unit, SellUnit.strip);
      expect(cart.lines.first.qty, 11);
      final exact = const Cart().add(line(1, unit: SellUnit.box, qty: 1, perBox: 3)).setStrips(1, 9);
      expect(exact.lines.first.unit, SellUnit.box);
      expect(exact.lines.first.qty, 3);
    });

    test('الكمية صفر بتحذف السطر', () {
      final cart = const Cart().add(line(1)).updateQty(1, SellUnit.strip, 0);
      expect(cart.isEmpty, isTrue);
    });

    test('الإجمالي بعد خصم السطر والخصم العام', () {
      final cart = const Cart(invoiceDiscount: 5).add(line(1, price: 10, qty: 2, discount: 3));
      expect(cart.subtotal, 20);
      expect(cart.total, 12);
    });

    test('الخصم مش بيخلي الإجمالي سالب', () {
      final cart = const Cart(invoiceDiscount: 100).add(line(1, price: 10, qty: 1));
      expect(cart.total, 0);
    });
  });

  group('الدفع', () {
    test('باقي للعميل', () {
      final p = CheckoutMath.settle(37.5, 50);
      expect(p.change, 12.5);
      expect(p.due, 0);
      expect(p.settled, isTrue);
    });

    test('متبقي على العميل', () {
      final p = CheckoutMath.settle(37.5, 20);
      expect(p.due, 17.5);
      expect(p.settled, isFalse);
    });

    test('تقريب للقرشين', () {
      final p = CheckoutMath.settle(10.005, 10.005);
      expect(p.total, 10.01);
      expect(p.settled, isTrue);
    });
  });

  group('التخصيص من التشغيلات', () {
    test('السلة بتتوزع FEFO على التشغيلات', () {
      final cart = const Cart().add(line(1, qty: 12));
      final plan = CheckoutMath.planDeduction(cart, {
        1: [batch(1, '2027-06-01', 5), batch(2, '2027-01-01', 10)]
      }, today: today);
      final r = plan[1]!;
      expect(r.fulfilled, isTrue);
      expect(r.allocations.first.batch.id, 2);
      expect(r.allocations.first.qty, 10);
      expect(r.allocations.last.qty, 2);
    });

    test('النقص بيتمسك في shortages', () {
      final cart = const Cart().add(line(1, qty: 12));
      final shortages = CheckoutMath.shortages(cart, {
        1: [batch(1, '2027-06-01', 5)]
      }, today: today);
      expect(shortages.length, 1);
      expect(shortages.first, contains('ناقص 7'));
    });

    test('صنف منتهي الصلاحية مش بيتصرف', () {
      final cart = const Cart().add(line(1, qty: 1));
      final shortages = CheckoutMath.shortages(cart, {
        1: [batch(1, '2025-01-01', 50)]
      }, today: today);
      expect(shortages, isNotEmpty);
    });
  });
}
