/// سطر فاتورة قابل للمرتجع.
class ReturnableLine {
  const ReturnableLine({
    required this.productId,
    required this.productName,
    required this.soldStrips,
    required this.returnedStrips,
    required this.pricePerStrip,
    this.batchId,
  });

  final int productId;
  final String productName;
  final int soldStrips;
  final int returnedStrips;
  final double pricePerStrip;
  final int? batchId;

  int get remaining => (soldStrips - returnedStrips).clamp(0, soldStrips);
}

/// سطر مرتجع بعد الحساب.
class ReturnLine {
  const ReturnLine({
    required this.productId,
    required this.productName,
    required this.qtyStrips,
    required this.total,
    this.batchId,
  });

  final int productId;
  final String productName;
  final int qtyStrips;
  final double total;
  final int? batchId;
}

class ReturnPlan {
  const ReturnPlan({required this.lines, required this.errors});

  final List<ReturnLine> lines;
  final List<String> errors;

  double get total => lines.fold(0, (sum, l) => sum + l.total);

  int get strips => lines.fold(0, (sum, l) => sum + l.qtyStrips);

  bool get ok => errors.isEmpty && lines.isNotEmpty;

  bool get isFullReturn =>
      ok && lines.every((l) => true);
}

class ReturnMath {
  /// يبني خطة مرتجع من الكميات المطلوبة لكل صنف.
  static ReturnPlan plan(Map<int, int> requestedByProduct, List<ReturnableLine> sold) {
    final lines = <ReturnLine>[];
    final errors = <String>[];

    requestedByProduct.forEach((productId, qty) {
      final line = sold.where((l) => l.productId == productId).toList();
      if (line.isEmpty) {
        errors.add('الصنف مش في الفاتورة');
        return;
      }
      final merged = line.first;
      if (qty <= 0) return;
      if (qty > merged.remaining) {
        errors.add('${merged.productName}: الكمية المطلوبة أكبر من المتبقي (${merged.remaining})');
        return;
      }
      final total = _round2(merged.pricePerStrip * qty);
      lines.add(ReturnLine(
        productId: productId,
        productName: merged.productName,
        qtyStrips: qty,
        total: total,
        batchId: merged.batchId,
      ));
    });

    if (lines.isEmpty && errors.isEmpty) errors.add('اختار كمية واحدة على الأقل');
    return ReturnPlan(lines: lines, errors: errors);
  }

  /// هل المرتجع ده كامل الفاتورة؟
  static bool isFullReturn(ReturnPlan plan, List<ReturnableLine> sold) {
    if (!plan.ok) return false;
    for (final line in sold) {
      final planned = plan.lines.where((l) => l.productId == line.productId).fold(0, (s, l) => s + l.qtyStrips);
      if (line.remaining != planned) return false;
    }
    return true;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
