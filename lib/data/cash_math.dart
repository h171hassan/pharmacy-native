import '../app/i18n.dart';

/// حسابات الخزنة والوردية — دوال خالصة.
class CashMath {
  /// المتوقع في الخزنة = عهدة الفتح + مبيعات كاش − مصروفات كاش.
  static double expectedCash({
    required double openingCash,
    required double cashSales,
    required double cashExpenses,
  }) =>
      _round2(openingCash + cashSales - cashExpenses);

  /// الفرق بين العد الفعلي والمتوقع (موجب = زيادة، سالب = عجز).
  static double difference({required double counted, required double expected}) =>
      _round2(counted - expected);

  /// حالة الفرق للعرض.
  static String differenceLabel(double difference) {
    if (difference.abs() < 0.01) return tr('مطابق');
    return difference > 0
        ? trf('زيادة {amount} ج.م', {'amount': difference.toStringAsFixed(2)})
        : trf('عجز {amount} ج.م', {'amount': (-difference).toStringAsFixed(2)});
  }

  /// تحقق من مبلغ مصروف.
  static String? validateExpense(double amount) {
    if (amount <= 0) return tr('المبلغ لازم يكون أكبر من صفر');
    if (amount.isNaN || amount.isInfinite) return tr('مبلغ غير صحيح');
    return null;
  }

  /// تحقق من العد الفعلي.
  static String? validateCounted(double counted) {
    if (counted < 0) return tr('العد الفعلي مش ممكن يكون سالب');
    if (counted.isNaN || counted.isInfinite) return tr('مبلغ غير صحيح');
    return null;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
