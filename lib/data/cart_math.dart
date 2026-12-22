import 'stock_math.dart';
import '../app/i18n.dart';
import 'pricing_math.dart';

/// وحدة البيع: علبة، شريط، أو وحدة مفردة (قرص/كبسولة/فيال/أمبول/زجاجة…).
enum SellUnit { strip, box, unit }

/// الاسم اللي بيتبعت للسيرفر لكل وحدة.
String sellUnitCode(SellUnit unit) => switch (unit) {
      SellUnit.box => 'box',
      SellUnit.strip => 'strip',
      SellUnit.unit => 'unit',
    };

/// سعر الوحدة المختارة من أسعار الصنف (أو أسعار الفرع لو موجودة).
double unitPriceFor(
  SellUnit unit, {
  required double box,
  required double strip,
  required double single,
}) =>
    switch (unit) {
      SellUnit.box => box,
      SellUnit.strip => strip,
      SellUnit.unit => single,
    };

/// سطر في سلة الكاشير.
/// سطور التسعير اللي بتتحسب بيها العروض والضريبة والتقريب.
///
/// القاعدة (زي السيرفر بعد إصلاحه): خصم العرض = عدد الوحدات المباعة × سعر
/// الوحدة المباعة = قيمة البند الفعلية — **مش** عدد الشرائط × سعر الوحدة.
/// عشان كده بنحوّل كل سطر لقيمته الحقيقية: الكمية بالشرائط وسعر الشريط
/// = إجمالي السطر ÷ عدد الشرائط (بالظبط، من غير تقريب).
List<PricingLine> pricingLinesOf(Cart cart) => [
      for (final line in cart.lines)
        PricingLine(
          productId: line.productId,
          category: line.category,
          unitPrice: line.strips <= 0 ? line.unitPrice : line.gross / line.strips,
          qty: line.strips,
        ),
    ];

class CartLine {
  const CartLine({
    required this.productId,
    required this.name,
    required this.unitPrice,
    required this.qty,
    this.unit = SellUnit.strip,
    this.unitsPerBox = 1,
    this.unitsPerStrip = 0,
    this.unitLabel = '',
    this.category = '',
    this.discount = 0,
    this.availableStrips = 0,
  });

  final int productId;
  final String name;

  /// سعر الوحدة المختارة (شريط أو علبة).
  final double unitPrice;
  final int qty;
  final SellUnit unit;
  final int unitsPerBox;

  /// عدد الوحدات المفردة في الشريط (أقراص/شريط) — للتحويل لشرائط.
  final int unitsPerStrip;

  /// اسم الوحدة المفردة (قرص/فيال…) للعرض في السلة والفاتورة.
  final String unitLabel;

  /// فئة الصنف — بتستخدم في مطابقة العروض.
  final String category;

  /// خصم السطر بالجنيه.
  final double discount;

  /// الرصيد الصالح وقت الإضافة (للتحقق).
  final int availableStrips;

  /// الكمية المطلوبة أكبر من المتاح في المخزون.
  bool get overStock => availableStrips > 0 && strips > availableStrips + 0.0001;

  /// الكمية بالشريط — هي وحدة التخزين والتشغيلات (بكسور للوحدات المفردة).
  double get strips => switch (unit) {
        SellUnit.box => (qty * (unitsPerBox <= 0 ? 1 : unitsPerBox)).toDouble(),
        SellUnit.strip => qty.toDouble(),
        SellUnit.unit => unitsPerStrip <= 0 ? qty.toDouble() : qty / unitsPerStrip,
      };

  /// الاسم العربي للوحدة المختارة.
  String get unitName => switch (unit) {
        SellUnit.box => tr('علبة'),
        SellUnit.strip => tr('شريط'),
        SellUnit.unit => unitLabel.isEmpty ? tr('وحدة') : unitLabel,
      };

  /// سعر الوحدة بالشريط (اللي السيرفر بيخزنه في unit_price).
  double get stripUnitPrice => strips <= 0 ? unitPrice : unitPrice / strips * qty;

  double get gross => unitPrice * qty;

  double get total => Cart.round2((gross - discount).clamp(0, double.infinity));

  CartLine copyWith({int? qty, double? discount, SellUnit? unit, double? unitPrice}) => CartLine(
        productId: productId,
        name: name,
        unitPrice: unitPrice ?? this.unitPrice,
        qty: qty ?? this.qty,
        unit: unit ?? this.unit,
        unitsPerBox: unitsPerBox,
        unitsPerStrip: unitsPerStrip,
        unitLabel: unitLabel,
        category: category,
        discount: discount ?? this.discount,
        availableStrips: availableStrips,
      );
}

/// سلة كاملة + حساب الإجماليات.
class Cart {
  const Cart({this.lines = const [], this.invoiceDiscount = 0});

  final List<CartLine> lines;

  /// خصم على الفاتورة كلها.
  final double invoiceDiscount;

  Cart copyWith({List<CartLine>? lines, double? invoiceDiscount}) =>
      Cart(lines: lines ?? this.lines, invoiceDiscount: invoiceDiscount ?? this.invoiceDiscount);

  bool get isEmpty => lines.isEmpty;

  double get subtotal => lines.fold(0, (sum, l) => sum + l.gross);

  double get linesDiscount => lines.fold(0, (sum, l) => sum + l.discount);

  double get total {
    final t = subtotal - linesDiscount - invoiceDiscount;
    return t < 0 ? 0 : _round2(t);
  }

  int get itemCount => lines.fold(0, (sum, l) => sum + l.qty);

  double get stripsCount => lines.fold(0.0, (sum, l) => sum + l.strips);

  /// إضافة صنف — الصنف الواحد سطر واحد دايمًا:
  /// نفس الوحدة بتزوّد الكمية، ووحدة مختلفة بتتحوّل للوحدة الأصغر وتتجمّع
  /// على نفس السطر (مفيش سطر جديد لنفس الصنف أبدًا).
  Cart add(CartLine line) {
    final index = lines.indexWhere((l) => l.productId == line.productId);
    if (index < 0) return copyWith(lines: [...lines, line]);
    final existing = lines[index];
    final merged = existing.unit == line.unit
        ? existing.copyWith(qty: existing.qty + line.qty)
        : mergeUnits(existing, line);
    final newLines = [...lines];
    newLines[index] = merged;
    return copyWith(lines: newLines);
  }

  /// دمج سطرين لنفس الصنف بوحدتين مختلفتين.
  ///
  /// بنحوّل للوحدة الأصغر (علبة ← شريط ← قرص) عشان الكمية تفضل عدد صحيح،
  /// وسعر الوحدة بيتحسب من سعر الشريط اللي في السطرين.
  static CartLine mergeUnits(CartLine a, CartLine b) {
    var finer = _rank(a.unit) >= _rank(b.unit) ? a.unit : b.unit;
    // مفيش مقاس أقراص/شريط → مفيش تحويل للوحدة المفردة.
    final perStrip = a.unitsPerStrip > 0 ? a.unitsPerStrip : b.unitsPerStrip;
    if (finer == SellUnit.unit && perStrip <= 0) finer = SellUnit.strip;
    final stripsPerUnit = switch (finer) {
      SellUnit.box => (a.unitsPerBox <= 0 ? 1 : a.unitsPerBox).toDouble(),
      SellUnit.strip => 1.0,
      SellUnit.unit => 1 / perStrip,
    };
    final strips = a.strips + b.strips;
    final qty = (strips / stripsPerUnit).round();
    final stripPrice = a.stripUnitPrice > 0 ? a.stripUnitPrice : b.stripUnitPrice;
    return a.copyWith(
      unit: finer,
      qty: qty <= 0 ? 1 : qty,
      unitPrice: round2(stripPrice * stripsPerUnit),
    );
  }

  static int _rank(SellUnit unit) => switch (unit) {
        SellUnit.box => 0,
        SellUnit.strip => 1,
        SellUnit.unit => 2,
      };

  static double round2(double v) => (v * 100).roundToDouble() / 100;

  Cart updateQty(int productId, SellUnit unit, int qty) {
    if (qty <= 0) return remove(productId, unit);
    return copyWith(
      lines: lines.map((l) => l.productId == productId ? l.copyWith(qty: qty) : l).toList(),
    );
  }

  /// تثبيت الكمية بالشريط لسطر صنف (من خانات العلب/الشرايط).
  ///
  /// لو الكمية مش مضاعف كامل للعلبة، السطر بيتحول للشريط عشان الرقم يفضل صح.
  Cart setStrips(int productId, double strips) {
    if (strips <= 0) return remove(productId, SellUnit.strip);
    return copyWith(lines: lines.map((l) {
      if (l.productId != productId) return l;
      if (l.unit == SellUnit.box) {
        final perBox = l.unitsPerBox <= 0 ? 1 : l.unitsPerBox;
        final boxes = strips / perBox;
        if ((boxes - boxes.roundToDouble()).abs() < 0.0001) {
          return l.copyWith(qty: boxes.round());
        }
        return l.copyWith(unit: SellUnit.strip, qty: strips.round(), unitPrice: round2(l.stripUnitPrice));
      }
      if (l.unit == SellUnit.unit) {
        final perStrip = l.unitsPerStrip <= 0 ? 1 : l.unitsPerStrip;
        return l.copyWith(qty: (strips * perStrip).round());
      }
      return l.copyWith(qty: strips.round());
    }).toList());
  }

  Cart remove(int productId, SellUnit unit) =>
      copyWith(lines: lines.where((l) => l.productId != productId).toList());

  Cart clear() => const Cart();

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}

/// نتيجة الدفع: الباقي للعميل أو المتبقي عليه.
class PaymentResult {
  const PaymentResult({required this.total, required this.paid, required this.change, required this.due});

  final double total;
  final double paid;
  final double change;
  final double due;

  bool get settled => due <= 0.009;
}

class CheckoutMath {
  static PaymentResult settle(double total, double paid) {
    final t = Cart._round2(total);
    final p = Cart._round2(paid);
    final diff = Cart._round2(p - t);
    return PaymentResult(
      total: t,
      paid: p,
      change: diff > 0 ? diff : 0,
      due: diff < 0 ? -diff : 0,
    );
  }

  /// تخصيص السلة على التشغيلات بترتيب FEFO لكل سطر.
  static Map<int, FefoResult> planDeduction(Cart cart, Map<int, List<BatchLike>> batchesByProduct, {DateTime? today}) {
    final plan = <int, FefoResult>{};
    for (final line in cart.lines) {
      final batches = batchesByProduct[line.productId] ?? const <BatchLike>[];
      plan[line.productId] = StockMath.allocate(batches, line.strips, today: today);
    }
    return plan;
  }

  /// هل السلة قابلة للدفع؟ بترجع قائمة أصناف ناقصة.
  static List<String> shortages(Cart cart, Map<int, List<BatchLike>> batchesByProduct, {DateTime? today}) {
    final plan = planDeduction(cart, batchesByProduct, today: today);
    final result = <String>[];
    for (final line in cart.lines) {
      final r = plan[line.productId];
      if (r != null && !r.fulfilled) {
        result.add(trf('{name} (ناقص {count} شريط)',
            {'name': line.name, 'count': r.shortfall}));
      }
    }
    return result;
  }
}
