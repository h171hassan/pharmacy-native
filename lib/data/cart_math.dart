import 'stock_math.dart';
import '../app/i18n.dart';

/// وحدة البيع: علبة، شريط، أو وحدة مفردة (قرص/كبسولة/فيال/أمبول/زجاجة…).
enum SellUnit { strip, box, unit }

/// الاسم اللي بيتبعت للسيرفر لكل وحدة.
String sellUnitCode(SellUnit unit) => switch (unit) {
      SellUnit.box => 'box',
      SellUnit.strip => 'strip',
      SellUnit.unit => 'unit',
    };

/// سطر في سلة الكاشير.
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

  double get total => (gross - discount).clamp(0, double.infinity);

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

  /// إضافة صنف — لو موجود بيزود الكمية.
  Cart add(CartLine line) {
    final index = lines.indexWhere((l) => l.productId == line.productId && l.unit == line.unit);
    if (index < 0) return copyWith(lines: [...lines, line]);
    final existing = lines[index];
    final updated = existing.copyWith(qty: existing.qty + line.qty);
    final newLines = [...lines];
    newLines[index] = updated;
    return copyWith(lines: newLines);
  }

  Cart updateQty(int productId, SellUnit unit, int qty) {
    if (qty <= 0) return remove(productId, unit);
    return copyWith(
      lines: lines
          .map((l) => l.productId == productId && l.unit == unit ? l.copyWith(qty: qty) : l)
          .toList(),
    );
  }

  Cart remove(int productId, SellUnit unit) =>
      copyWith(lines: lines.where((l) => !(l.productId == productId && l.unit == unit)).toList());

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
