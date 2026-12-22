import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/pricing_math.dart';

void main() {
  group('خصم العروض زي السيرفر', () {
    test('عرض على الصنف بيخصم من البند', () {
      final lines = [const PricingLine(productId: 1, category: 'مسكنات', unitPrice: 22, qty: 1)];
      final offers = [const Offer(title: 'عرض', discountPercent: 10, productId: 1)];
      final result = offerDiscountFor(lines, offers);
      expect(result.amount, 2.2);
      expect(result.applied.single.title, 'عرض');
    });

    test('عرض على الفئة، والأعلى نسبة بيفوز', () {
      final lines = [const PricingLine(productId: 5, category: 'أدوية مزمنة', unitPrice: 100, qty: 2)];
      final offers = [
        const Offer(title: 'فئة ٥٪', discountPercent: 5, category: 'أدوية مزمنة'),
        const Offer(title: 'فئة ١٢٪', discountPercent: 12, category: 'أدوية مزمنة'),
        const Offer(title: 'صنف تاني', discountPercent: 50, productId: 9),
      ];
      final result = offerDiscountFor(lines, offers);
      expect(result.amount, 24); // 200 × 12%
      expect(result.applied.single.title, 'فئة ١٢٪');
    });

    test('عرض متوقف أو بصفر نسبة مبيتحسبش', () {
      final lines = [const PricingLine(productId: 1, category: 'x', unitPrice: 50, qty: 1)];
      final offers = [
        const Offer(title: 'متوقف', discountPercent: 20, productId: 1, active: false),
        const Offer(title: 'صفر', discountPercent: 0, productId: 1),
      ];
      expect(offerDiscountFor(lines, offers).amount, 0);
    });
  });

  group('الإجمالي بنفس ترتيب السيرفر', () {
    test('الحالة اللي فشلت على السيرفر: 22 وعرض ١٠٪ = 19.8', () {
      final totals = computeTotals(
        [const PricingLine(productId: 2012, category: 'مستلزمات', unitPrice: 22, qty: 1)],
        offers: [const Offer(title: 'خصم ١٠٪', discountPercent: 10, category: 'مستلزمات')],
      );
      expect(totals.subtotal, 22);
      expect(totals.offerDiscount, 2.2);
      expect(totals.total, 19.8);
    });

    test('مثال السيرفر بالحرف: ٢ جاست ريج × ٣٢ = 64، خصم 5.10، ضريبة شاملة 14٪، تقريب 0.25 → 59.00', () {
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: '', unitPrice: 32, qty: 2)],
        manualDiscount: 5.10,
        taxRate: 14,
        taxIncluded: true,
        roundingStep: 0.25,
      );
      expect(totals.subtotal, 64);
      expect(totals.discountApplied, 5.10);
      expect(totals.taxAmount, 7.23);
      expect(totals.total, 59.00);
      expect(totals.roundingAmount, 0.10);
    });

    test('ضريبة مضافة ١٤٪ بتتزود بعد الخصومات', () {
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: '', unitPrice: 100, qty: 1)],
        manualDiscount: 10,
        taxRate: 14,
      );
      expect(totals.total, 102.6); // (100−10) × 1.14
      expect(totals.taxAmount, 12.6);
    });

    test('ضريبة شاملة بتتستخرج من الإجمالي من غير ما تزوده', () {
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: '', unitPrice: 114, qty: 1)],
        taxRate: 14,
        taxIncluded: true,
      );
      expect(totals.total, 114);
      expect(totals.taxAmount, 14);
    });

    test('التقريب لأقرب جنيه بعد الضريبة', () {
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: '', unitPrice: 19.8, qty: 1)],
        roundingStep: 1,
      );
      expect(totals.total, 20);
    });

    test('الخصومات ماتنزلش تحت الصفر', () {
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: '', unitPrice: 10, qty: 1)],
        manualDiscount: 50,
      );
      expect(totals.total, 0);
    });

    test('كل الخصومات مع بعض: عرض + يدوي + كود + ولاء', () {
      final totals = computeTotals(
        [const PricingLine(productId: 1, category: 'مسكنات', unitPrice: 100, qty: 2)],
        offers: [const Offer(title: 'عرض', discountPercent: 10, category: 'مسكنات')],
        manualDiscount: 5,
        couponDiscount: 10,
        loyaltyDiscount: 3,
      );
      // 200 − 20 − 5 − 10 − 3 = 162
      expect(totals.total, 162);
      expect(totals.offerDiscount, 20);
    });
  });
}
