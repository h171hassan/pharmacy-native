import '../app/i18n.dart';

/// حساب النواقص واقتراح الشراء — دوال خالصة قابلة للاختبار.
class ShortageInput {
  ShortageInput({
    required this.productId,
    required this.name,
    required num stockStrips,
    required num minStockStrips,
    this.stripsPerBox = 1,
    this.sold30 = 0,
  })  : stockStrips = stockStrips.toDouble(),
        minStockStrips = minStockStrips.toDouble();

  final int productId;
  final String name;
  final double stockStrips;
  final double minStockStrips;
  final int stripsPerBox;
  final int sold30;

  bool get isShortage => stockStrips <= minStockStrips;

  /// اقتراح الشراء بالعلب: يكفي ضعف حد الطلب، ومش أقل من علبة.
  int get suggestedBoxes {
    final perBox = stripsPerBox <= 0 ? 1 : stripsPerBox;
    final needed = (minStockStrips * 2) - stockStrips;
    if (needed <= 0) return 1;
    return (needed / perBox).ceil();
  }

  /// الأولوية: الأشد نقصًا والأكثر مبيعًا الأول.
  double get priorityScore {
    final gap = minStockStrips - stockStrips;
    return gap * 10 + sold30;
  }

  /// الرصيد بالعلب (زي ما السيرفر بيعرضها).
  double get stockBoxes => stripsPerBox <= 0 ? stockStrips : stockStrips / stripsPerBox;

  /// حد الطلب بالعلب.
  double get minStockBoxes => stripsPerBox <= 0 ? minStockStrips : minStockStrips / stripsPerBox;
}

class InventoryMath {
  /// النواقص مرتبة بالأهمية.
  static List<ShortageInput> shortages(Iterable<ShortageInput> items) {
    final list = items.where((i) => i.isShortage).toList();
    list.sort((a, b) {
      final c = b.priorityScore.compareTo(a.priorityScore);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return list;
  }

  /// إجمالي العلب المقترحة لطلب شراء من قائمة نواقص.
  static int totalBoxes(Iterable<ShortageInput> items) =>
      items.fold(0, (sum, i) => sum + i.suggestedBoxes);

  /// تنفيذ تحويل على الأرصدة: (فرع المصدر، فرع الهدف، الكمية).
  /// بيرجع خطأ لو المصدر مالوش رصيد كفاية.
  static String? validateTransfer({required int available, required int qty}) {
    if (qty <= 0) return tr('الكمية لازم تكون أكبر من صفر');
    if (qty > available) {
      return trf('المتوفر في الفرع المصدر {count} شريط بس', {'count': available});
    }
    return null;
  }
}
