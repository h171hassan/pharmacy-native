import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/pricing_math.dart';

/// خصم العرض = قيمة البند الفعلية × النسبة (وحدات × سعر الوحدة)،
/// مش عدد الشرائط × سعر الوحدة المباعة — نفس قاعدة السيرفر بعد إصلاحه.
void main() {
  test('السلة المرجعية: 2 شريط × 16.50 + 1 علبة 123.00 بخصم عرض 10%', () {
    final cart = const Cart()
        .add(const CartLine(
          productId: 1,
          name: 'بانادول ٥٠٠ مجم أقراص',
          unitPrice: 16.50,
          qty: 2,
          unit: SellUnit.strip,
          unitsPerBox: 3,
          unitsPerStrip: 10,
        ))
        .add(const CartLine(
          productId: 2,
          name: 'أوجمنتين ١ جم أقراص مغلفة',
          unitPrice: 123.00,
          qty: 1,
          unit: SellUnit.box,
          unitsPerBox: 3,
          unitsPerStrip: 10,
        ));

    final totals = computeTotals(
      pricingLinesOf(cart),
      offers: const [Offer(id: 1, title: 'خصم عرض', discountPercent: 10, productId: 2)],
      taxRate: 14,
      taxIncluded: true,
      roundingStep: 0.25,
    );

    // القيم اللي السيرفر بيرجّعها للسلة دي.
    expect(totals.subtotal, 156.00);
    expect(totals.offerDiscount, 12.30, reason: 'خصم ١٠٪ من ١٢٣.٠٠ — مش من ٣ شرائط');
    expect(totals.discountApplied, 12.30);
    expect(totals.roundingAmount, 0.05);
    expect(totals.taxAmount, 17.65);
    expect(totals.total, 143.75);
    expect(round2(150 - totals.total), 6.25);

    // الحساب القديم الغلط كان بيدي 36.90 و119.00 — لازم مايتكررش.
    expect(totals.offerDiscount, isNot(36.90));
    expect(totals.total, isNot(119.00));
  });

  test('البيع بالعلبة والبيع بالشريط بيدّوا نفس خصم قيمة البند', () {
    final byStrip = const Cart().add(const CartLine(
        productId: 2, name: 'صنف', unitPrice: 41.00, qty: 3, unit: SellUnit.strip, unitsPerBox: 3));
    final byBox = const Cart().add(const CartLine(
        productId: 2, name: 'صنف', unitPrice: 123.00, qty: 1, unit: SellUnit.box, unitsPerBox: 3));
    const offers = [Offer(id: 1, discountPercent: 10, productId: 2)];

    final a = computeTotals(pricingLinesOf(byStrip), offers: offers);
    final b = computeTotals(pricingLinesOf(byBox), offers: offers);

    expect(a.subtotal, 123.00);
    expect(b.subtotal, 123.00);
    expect(a.offerDiscount, 12.30);
    expect(b.offerDiscount, 12.30);
    expect(a.total, b.total);
  });

  test('خصم السطر في الإيصال = قيمة البند × النسبة (نفس القاعدة)', () {
    final cart = const Cart()
        .add(const CartLine(
            productId: 2, name: 'أوجمنتين', unitPrice: 123.00, qty: 1, unit: SellUnit.box, unitsPerBox: 3));
    final line = cart.lines.first;
    final offer = bestOfferFor(
      PricingLine(productId: 2, category: line.category, unitPrice: line.unitPrice, qty: line.qty.toDouble()),
      const [Offer(id: 1, discountPercent: 10, productId: 2)],
    );
    expect(offer?.amount, 12.30);
    // والكمية المعروضة في الفاتورة هي عدد العلب مش الشرائط.
    expect(line.qty, 1);
    expect(line.unitPrice, 123.00);
  });

  test('سعر علبة مش قابل للقسمة على الشرائط: الخصم لسه على قيمة البند', () {
    // علبة بـ100.00 و٣ شرائط → 33.3333 للشريط، لكن قيمة البند 100.00.
    final cart = const Cart().add(const CartLine(
        productId: 2, name: 'صنف', unitPrice: 100.00, qty: 1, unit: SellUnit.box, unitsPerBox: 3));
    final totals = computeTotals(pricingLinesOf(cart),
        offers: const [Offer(id: 1, discountPercent: 10, productId: 2)]);
    expect(totals.subtotal, 100.00);
    expect(totals.offerDiscount, 10.00);
    expect(totals.total, 90.00);
  });
}
