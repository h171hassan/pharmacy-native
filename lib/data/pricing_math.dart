/// حساب إجمالي الفاتورة بنفس ترتيب السيرفر بالحرف.
///
/// السيرفر بيرفض أي مدفوع مش مطابق للإجمالي، فالحساب لازم يطابق:
/// مجموع البنود − خصم يدوي − خصم العروض − كود خصم − نقاط ولاء
/// ثم الضريبة (شاملة أو مضافة) ثم التقريب لمضاعف.
class PricingLine {
  const PricingLine({
    required this.productId,
    required this.category,
    required this.unitPrice,
    required this.qty,
  });

  final int productId;
  final String category;
  final double unitPrice;
  final double qty;

  double get total => unitPrice * qty;
}

class Offer {
  const Offer({
    this.id,
    this.title = '',
    this.discountPercent = 0,
    this.category = '',
    this.productId,
    this.active = true,
  });

  final int? id;
  final String title;
  final double discountPercent;
  final String category;
  final int? productId;
  final bool active;

  bool get usable => active && discountPercent > 0;

  factory Offer.fromApi(Map<String, dynamic> j) => Offer(
        id: (j['id'] as num?)?.toInt(),
        title: (j['title'] ?? '').toString(),
        discountPercent: _num(j['discount_percent']),
        category: (j['category'] ?? '').toString(),
        productId: (j['product_id'] as num?)?.toInt(),
        active: _int(j['active']) != 0,
      );

  Map<String, Object?> toDb() => {
        'server_id': id,
        'title': title,
        'discount_percent': discountPercent,
        'category': category,
        'product_id': productId,
        'active': active ? 1 : 0,
      };

  factory Offer.fromDb(Map<String, Object?> m) => Offer(
        id: (m['server_id'] as num?)?.toInt(),
        title: (m['title'] ?? '').toString(),
        discountPercent: _num(m['discount_percent']),
        category: (m['category'] ?? '').toString(),
        productId: (m['product_id'] as num?)?.toInt(),
        active: _int(m['active']) != 0,
      );
}

class AppliedOffer {
  const AppliedOffer({required this.title, required this.percent, required this.amount});
  final String title;
  final double percent;
  final double amount;
}

class OfferResult {
  const OfferResult({required this.amount, required this.applied});
  final double amount;
  final List<AppliedOffer> applied;
}

class CartTotals {
  const CartTotals({
    required this.subtotal,
    required this.offerDiscount,
    required this.manualDiscount,
    required this.couponDiscount,
    required this.loyaltyDiscount,
    required this.taxAmount,
    required this.total,
    this.appliedOffers = const [],
    this.roundingAmount = 0,
    this.discountTotal2,
  });

  final double subtotal;
  final double offerDiscount;
  final double manualDiscount;
  final double couponDiscount;
  final double loyaltyDiscount;
  final double taxAmount;
  final double total;
  final List<AppliedOffer> appliedOffers;

  /// فرق التقريب (ممكن يكون سالب).
  final double roundingAmount;

  /// إجمالي الخصم المحسوب زي السيرفر (تقريب لقرشين وبحد أقصى الإجمالي).
  final double? discountTotal2;

  double get discountTotal => offerDiscount + manualDiscount + couponDiscount + loyaltyDiscount;

  /// إجمالي الخصم المحسوب زي السيرفر (بعد التقريب لقرشين وبحد أقصى الإجمالي).
  double get discountApplied => discountTotal2 ?? discountTotal;
}

/// أفضل عرض مطابق لسطر واحد (أعلى نسبة) — للعرض في الفاتورة.
AppliedOffer? bestOfferFor(PricingLine line, List<Offer> offers) {
  Offer? best;
  for (final offer in offers) {
    if (!offer.usable) continue;
    final matches = (offer.productId != null && offer.productId == line.productId) ||
        (offer.category.isNotEmpty && offer.category == line.category);
    if (!matches) continue;
    if (best == null || offer.discountPercent > best.discountPercent) best = offer;
  }
  if (best == null) return null;
  final amount = round2(line.qty * line.unitPrice * best.discountPercent / 100);
  return AppliedOffer(title: best.title, percent: best.discountPercent, amount: amount);
}

/// نفس معادلة السيرفر: لكل بند، أفضل عرض مطابق (صنف أو فئة) بيتحسب على البند.
OfferResult offerDiscountFor(List<PricingLine> lines, List<Offer> offers) {
  var total = 0.0;
  final applied = <AppliedOffer>[];
  for (final line in lines) {
    Offer? best;
    for (final offer in offers) {
      if (!offer.usable) continue;
      final matches = (offer.productId != null && offer.productId == line.productId) ||
          (offer.category.isNotEmpty && offer.category == line.category);
      if (!matches) continue;
      if (best == null || offer.discountPercent > best.discountPercent) best = offer;
    }
    if (best == null) continue;
    final amount = line.qty * line.unitPrice * best.discountPercent / 100;
    total += amount;
    applied.add(AppliedOffer(title: best.title, percent: best.discountPercent, amount: amount));
  }
  return OfferResult(amount: round2(total), applied: applied);
}

/// تقريب زي السيرفر: Math.round(x*100)/100.
double round2(double value) => (value * 100).roundToDouble() / 100;

/// الإجمالي النهائي بنفس ترتيب السيرفر بالحرف:
/// 1) subtotal = مجموع (كمية × سعر)
/// 2) الخصومات: عرض لكل سطر (أعلى نسبة مطابقة) + يدوي + كوبون + نقاط
/// 3) discount = تقريب لقرشين لمجموع الخصومات، وبحد أقصى subtotal
/// 4) preTotal = subtotal − discount
/// 5) tax = preTotal × rate ÷ (100+rate) لو شامل، وإلا preTotal × rate ÷ 100
/// 6) total = preTotal (شامل) أو preTotal + tax
/// 7) تقريب لمضاعف الخطوة، والفرق بيتسجل في roundingAmount
CartTotals computeTotals(
  List<PricingLine> lines, {
  List<Offer> offers = const [],
  double manualDiscount = 0,
  double couponDiscount = 0,
  double loyaltyDiscount = 0,
  double taxRate = 0,
  bool taxIncluded = false,
  double roundingStep = 0,
}) {
  final subtotal = round2(lines.fold(0.0, (sum, l) => sum + l.total));
  final offer = offerDiscountFor(lines, offers);
  final rawDiscounts = offer.amount + manualDiscount + couponDiscount + loyaltyDiscount;
  final discount = rawDiscounts > subtotal ? subtotal : round2(rawDiscounts);
  final preTotal = round2(subtotal - discount);
  final taxAmount = taxRate > 0
      ? round2(taxIncluded ? preTotal * taxRate / (100 + taxRate) : preTotal * taxRate / 100)
      : 0.0;
  var total = taxIncluded ? preTotal : round2(preTotal + taxAmount);
  var roundingAmount = 0.0;
  if (roundingStep > 0) {
    final rounded = (total / roundingStep).roundToDouble() * roundingStep;
    roundingAmount = round2(rounded - total);
    total = round2(rounded);
  }
  return CartTotals(
    subtotal: subtotal,
    offerDiscount: offer.amount,
    manualDiscount: manualDiscount,
    couponDiscount: couponDiscount,
    loyaltyDiscount: loyaltyDiscount,
    taxAmount: taxAmount,
    total: total,
    appliedOffers: offer.applied,
    roundingAmount: roundingAmount,
    discountTotal2: discount,
  );
}

double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

int _int(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim()) ?? 0;
}
