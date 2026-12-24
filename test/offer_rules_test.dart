import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/pricing_math.dart';

/// خصم العروض زي السيرفر (قواعد tenant 6 الحقيقية): نسبة مئوية فقط، **أعلى نسبة لكل سطر** (مش تجميع)،
/// وتطابق بـproduct_id أو category، والخصم النهائي = عرض + يدوي + كوبون + نقاط.
void main() {
  const offers = [
    Offer(id: 1, title: '10%', discountPercent: 10, productId: 1),
    Offer(id: 2, title: '5%', discountPercent: 5, productId: 2),
    Offer(id: 3, title: 'فئة 7%', discountPercent: 7, category: 'أجهزة'),
  ];

  test('DREMAN-000024: 55 بخصم 10% + 30 بخصم 5% = خصم عرض 7.00', () {
    final result = offerDiscountFor(const [
      PricingLine(productId: 1, category: '', unitPrice: 55, qty: 1),
      PricingLine(productId: 2, category: '', unitPrice: 30, qty: 1),
    ], offers);
    expect(result.amount, 7.0);
    expect(result.applied.length, 2);
    expect(result.applied[0].amount, 5.5);
    expect(result.applied[1].amount, 1.5);
  });

  test('DREMAN-000024 كامل: 123 − (15 يدوي + 7 عرض) = 101.00', () {
    final totals = computeTotals(
      const [
        PricingLine(productId: 1, category: '', unitPrice: 55, qty: 1),
        PricingLine(productId: 2, category: '', unitPrice: 30, qty: 1),
        PricingLine(productId: 3, category: '', unitPrice: 38, qty: 1),
      ],
      offers: offers,
      manualDiscount: 15,
      taxRate: 14,
      taxIncluded: true,
    );
    expect(totals.subtotal, 123);
    expect(totals.offerDiscount, 7);
    expect(totals.manualDiscount, 15);
    expect(totals.discountApplied, 22);
    expect(totals.total, 101);
  });

  test('أعلى نسبة لكل سطر — مفيش تجميع لعرضين على نفس السطر', () {
    final result = offerDiscountFor(const [
      PricingLine(productId: 1, category: 'أجهزة', unitPrice: 100, qty: 1),
    ], offers);
    // السطر مطابق لعرض 10% (product 1) وعرض 7% (فئة أجهزة) → 10% بس.
    expect(result.amount, 10);
    expect(result.applied.single.percent, 10);
  });

  test('مفيش عرض مطابق → صفر', () {
    final result = offerDiscountFor(
        const [PricingLine(productId: 99, category: 'أخرى', unitPrice: 50, qty: 2)], offers);
    expect(result.amount, 0);
    expect(result.applied, isEmpty);
  });

  test('الخصم الكلي أكبر من الإجمالي → بيتحدد بالإجمالي (مفيش إجمالي سالب)', () {
    final totals = computeTotals(
      const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 1)],
      offers: offers,
      manualDiscount: 500,
      taxRate: 14,
      taxIncluded: true,
    );
    expect(totals.discountApplied, 100);
    expect(totals.total, 0);
  });

  test('بدون ضريبة (tenant 1 و5): total = subtotal − discount', () {
    final totals = computeTotals(
      const [PricingLine(productId: 1, category: '', unitPrice: 189, qty: 1)],
      manualDiscount: 10,
      taxRate: 0,
      taxIncluded: true,
    );
    expect(totals.taxAmount, 0);
    expect(totals.total, 179);
  });
}
