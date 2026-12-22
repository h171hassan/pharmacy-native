import '../app/i18n.dart';

/// حسابات الخزنة والوردية — دوال خالصة.
class CashMath {
  /// المتوقع في الخزنة = عهدة الفتح + مبيعات كاش − مرتجعات كاش − مصروفات كاش.
  static double expectedCash({
    required double openingCash,
    required double cashSales,
    double cashRefunds = 0,
    required double cashExpenses,
  }) =>
      _round2(openingCash + cashSales - cashRefunds - cashExpenses);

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

  /// توزيع دفعة مقسّمة: مجموعه لازم يساوي الإجمالي بالظبط.
  /// الزيادة بترجع كاش للعميل، والنقص بيتحول آجل لو مسموح، وإلا كاش.
  static SplitPayment split({
    required double total,
    double cash = 0,
    double card = 0,
    double wallet = 0,
    bool allowCredit = false,
  }) {
    final t = _round2(total < 0 ? 0 : total);
    var c = _round2(cash < 0 ? 0 : cash);
    var k = _round2(card < 0 ? 0 : card);
    var w = _round2(wallet < 0 ? 0 : wallet);
    // الترتيب: كارت ثم محفظة ثم كاش، وأي زيادة بتترد للعميل باقي،
    // عشان مجموع الأجزاء يساوي الإجمالي بالظبط (شرط السيرفر).
    if (k > t) k = t;
    final afterCard = _round2(t - k);
    if (w > afterCard) w = afterCard;
    final afterWallet = _round2(t - k - w);
    if (c > afterWallet) c = afterWallet;
    final remainder = _round2(t - k - w - c);
    if (remainder <= 0) {
      return SplitPayment(cash: c, card: k, wallet: w, credit: 0);
    }
    if (allowCredit) {
      return SplitPayment(cash: c, card: k, wallet: w, credit: remainder);
    }
    return SplitPayment(cash: _round2(c + remainder), card: k, wallet: w, credit: 0);
  }

  /// الناقص من الإجمالي بعد الأجزاء المدفوعة (0 لو المدفوع غطّى الإجمالي).
  static double shortfall({required double total, required Map<String, double> parts}) {
    final covered = parts.values.fold<double>(0, (a, b) => a + (b > 0 ? b : 0));
    final missing = _round2(total - covered);
    return missing > 0.005 ? missing : 0;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}

/// نتيجة توزيع الدفع المقسّم.
class SplitPayment {
  const SplitPayment({
    required this.cash,
    required this.card,
    required this.wallet,
    required this.credit,
  });

  final double cash;
  final double card;
  final double wallet;
  final double credit;

  /// المدفوع فعليًا (بدون الآجل).
  double get paid => (cash + card + wallet);
  double get total => (paid + credit);

  Map<String, double> get parts => {
        'cash': cash,
        'card': card,
        'wallet': wallet,
        'credit': credit,
      };
}
