import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/return_math.dart';

void main() {
  returnDisplayTests();
  returnPlanTests();
  cartTotalsWithUnitsTests();
  group('أسعار الوحدات', () {
    test('سعر الشريط والعلبة والوحدة بيتحسبوا من بعض لو ناقصين', () {
      const p = Product(
        name: 'بانادول',
        priceStrip: 45,
        unitsPerBox: 24,
        unitsPerStrip: 10,
        unitKind: 'tablet',
      );
      expect(p.stripPrice, 45);
      expect(p.boxPrice, 45 * 24);
      expect(p.singleUnitPrice, 4.5);
      expect(p.canSellUnit, isTrue);
      expect(p.unitKindLabel, 'قرص');
    });

    test('لو السيرفر باعت سعر العلبة بس، الشريط يتقسم عليها', () {
      const p = Product(name: 'x', priceBox: 240, unitsPerBox: 24);
      expect(p.stripPrice, 10);
    });

    test('من غير مقاس أقراص/شريط مفيش بيع بالقرص', () {
      const p = Product(name: 'x', priceStrip: 30, unitsPerBox: 10, unitKind: 'tablet');
      expect(p.singleUnitPrice, 0);
      expect(p.canSellUnit, isFalse);
    });

    test('القطعة (piece) مش بتتباع بالوحدة المفردة', () {
      const p = Product(name: 'شاش', priceStrip: 10, unitsPerBox: 1, priceUnit: 10, unitKind: 'piece');
      expect(p.canSellUnit, isFalse);
    });
  });

  group('التحويل لشرائط', () {
    test('علبة = عدد الشرايط، شريط = ١، قرص = ١÷أقراص الشريط', () {
      const box = CartLine(productId: 1, name: 'x', unitPrice: 1080, qty: 2, unit: SellUnit.box, unitsPerBox: 24);
      const strip = CartLine(productId: 1, name: 'x', unitPrice: 45, qty: 3, unit: SellUnit.strip);
      const unit = CartLine(
          productId: 1, name: 'x', unitPrice: 4.5, qty: 5, unit: SellUnit.unit, unitsPerStrip: 10, unitLabel: 'قرص');
      expect(box.strips, 48);
      expect(strip.strips, 3);
      expect(unit.strips, 0.5);
      expect(box.unitName, 'علبة');
      expect(unit.unitName, 'قرص');
    });

    test('إجمالي السلة بمختلط الوحدات = سعر كل وحدة × كميتها', () {
      const cart = Cart(lines: [
        CartLine(productId: 1, name: 'x', unitPrice: 1080, qty: 1, unit: SellUnit.box, unitsPerBox: 24),
        CartLine(productId: 1, name: 'x', unitPrice: 45, qty: 2, unit: SellUnit.strip),
        CartLine(productId: 1, name: 'x', unitPrice: 4.5, qty: 3, unit: SellUnit.unit, unitsPerStrip: 10),
      ]);
      expect(cart.subtotal, 1080 + 90 + 13.5);
      expect(cart.stripsCount, closeTo(26.3, 0.0001));
    });

    test('سعر الشريط المبعوت للسيرفر = سعر الوحدة ÷ معاملها', () {
      const box = CartLine(productId: 1, name: 'x', unitPrice: 1080, qty: 1, unit: SellUnit.box, unitsPerBox: 24);
      const unit = CartLine(
          productId: 1, name: 'x', unitPrice: 4.5, qty: 3, unit: SellUnit.unit, unitsPerStrip: 10);
      expect(box.stripUnitPrice, closeTo(45, 0.0001));
      expect(unit.stripUnitPrice, closeTo(45, 0.0001));
    });
  });

  group('قراءة الصنف من السيرفر', () {
    test('strips_per_box هو شرايط العلبة، وunits_per_box عدد الوحدات', () {
      final p = Product.fromApi({
        'id': 2001,
        'name': 'بانادول',
        'unit_kind': 'tablet',
        'units_per_box': 240,
        'strips_per_box': 24,
        'tablets_per_strip': 10,
        'price_strip': 45,
        'price_unit': 4.5,
      });
      expect(p.unitsPerBox, 24, reason: 'شرايط العلبة مش ٢٤٠');
      expect(p.unitsPerStrip, 10);
      expect(p.priceUnit, 4.5);
      expect(p.unitKind, 'tablet');
      expect(p.boxPrice, closeTo(1080, 0.001));
    });

    test('price_tablet بيشتغل كبديل لـprice_unit', () {
      final p = Product.fromApi({'name': 'x', 'price_strip': 45, 'price_tablet': 4.5, 'tablets_per_strip': 10});
      expect(p.priceUnit, 4.5);
      expect(p.singleUnitPrice, 4.5);
    });
  });
}

// ===== عرض الوحدة في المرتجع =====
void returnDisplayTests() {
  group('عرض سطر المرتجع بالوحدة', () {
    test('سطر اتباع بالعلبة بيظهر الشريط والعلب', () {
      final line = ReturnableLine(
          productId: 1, productName: 'x', soldStrips: 24, returnedStrips: 0, pricePerStrip: 45,
          unit: 'box', unitFactor: 24);
      expect(line.display, '24 شريط (1 علبة)');
    });

    test('سطر اتباع بالقرص بيظهر القرص', () {
      final line = ReturnableLine(
          productId: 1, productName: 'x', soldStrips: 3, returnedStrips: 0, pricePerStrip: 45,
          unit: 'unit', unitFactor: 0.1);
      expect(line.display, '3 شريط (30 وحدة)');
    });

    test('السطر العادي بيفضل بالشريط', () {
      final line = ReturnableLine(
          productId: 1, productName: 'x', soldStrips: 5, returnedStrips: 1, pricePerStrip: 45);
      expect(line.display, '5 شريط');
      expect(line.remaining, 4);
    });
  });
}


// ===== مرتجع بكميات بالوحدة =====
void returnPlanTests() {
  group('خطة المرتجع بالوحدات', () {
    ReturnableLine line() => ReturnableLine(
          productId: 1,
          productName: 'بانادول',
          soldStrips: 24,
          returnedStrips: 0,
          pricePerStrip: 45,
          unit: 'box',
          unitFactor: 24,
        );

    test('إرجاع ٣ أقراص = ٠.٣ شريط والخصم ١٣.٥', () {
      final plan = ReturnMath.plan({1: 3 * 0.1}, [line()]);
      expect(plan.ok, isTrue);
      expect(plan.lines.first.qtyStrips, closeTo(0.3, 0.0001));
      expect(plan.lines.first.total, closeTo(13.5, 0.01));
      expect(plan.strips, closeTo(0.3, 0.0001));
    });

    test('إرجاع علبة كاملة = ٢٤ شريط', () {
      final plan = ReturnMath.plan({1: 24}, [line()]);
      expect(plan.ok, isTrue);
      expect(plan.lines.first.total, closeTo(24 * 45, 0.01));
    });

    test('أكتر من المتبقي بيترفض', () {
      final plan = ReturnMath.plan({1: 25}, [line()]);
      expect(plan.ok, isFalse);
      expect(plan.errors.first, contains('أكبر من المتبقي'));
    });

    test('المتبقي بالوحدات = المتبقي بالشرائط ÷ معامل الوحدة', () {
      final l = line();
      expect(l.remaining, 24);
      expect(l.remainingUnits, 1);
    });
  });
}


// ===== إجمالي السلة والضريبة مع الوحدات (عيب 1260 × 30) =====
void cartTotalsWithUnitsTests() {
  group('إجمالي السلة بالوحدات', () {
    test('علبة واحدة بسعر 1260 = 1260 مش 37800', () {
      const line = CartLine(
        productId: 2009,
        name: 'أتورفاستاتين',
        unitPrice: 1260,
        qty: 1,
        unit: SellUnit.box,
        unitsPerBox: 30,
        unitsPerStrip: 10,
      );
      const cart = Cart(lines: [line]);
      expect(line.strips, 30);
      // السعر لكل شريط = 1260 ÷ 30 = 42
      expect(line.stripUnitPrice, closeTo(42, 0.0001));
      // الإجمالي الحقيقي = سعر الوحدة × الكمية
      expect(line.total, closeTo(1260, 0.0001));
      expect(cart.subtotal, closeTo(1260, 0.0001));
    });

    test('٣ أقراص بسعر 4.2 = 12.6 (مش 0.3 × 4.2)', () {
      const line = CartLine(
        productId: 2009,
        name: 'أتورفاستاتين',
        unitPrice: 4.2,
        qty: 3,
        unit: SellUnit.unit,
        unitsPerBox: 30,
        unitsPerStrip: 10,
      );
      expect(line.strips, closeTo(0.3, 0.0001));
      expect(line.stripUnitPrice, closeTo(42, 0.0001));
      expect(line.total, closeTo(12.6, 0.0001));
    });

    test('شريطين بسعر 42 = 84', () {
      const line = CartLine(productId: 1, name: 'x', unitPrice: 42, qty: 2, unit: SellUnit.strip);
      expect(line.strips, 2);
      expect(line.stripUnitPrice, closeTo(42, 0.0001));
      expect(line.total, closeTo(84, 0.0001));
    });

    test('الضريبة والتقريب على الإجمالي الصح مش على المضروب غلط', () {
      const line = CartLine(
        productId: 2009,
        name: 'أتورفاستاتين',
        unitPrice: 1260,
        qty: 1,
        unit: SellUnit.box,
        unitsPerBox: 30,
        unitsPerStrip: 10,
      );
      final totals = computeTotals(
        [PricingLine(productId: 2009, category: '', unitPrice: line.stripUnitPrice, qty: line.strips)],
        taxRate: 14,
        taxIncluded: true,
        roundingStep: 0.25,
      );
      // الإجمالي 1260 والضريبة جوّاه (شامل) = 1260 × 14/114 ≈ 154.74
      expect(totals.total, closeTo(1260, 0.5));
      expect(totals.taxAmount, closeTo(1260 * 14 / 114, 1.5));
    });
  });
}
