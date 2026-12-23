import '../app/i18n.dart';

/// سطر فاتورة قابل للمرتجع.
class ReturnableLine {
  ReturnableLine({
    required this.productId,
    required this.productName,
    required num soldStrips,
    required num returnedStrips,
    required this.pricePerStrip,
    this.batchId,
    this.unit = '',
    this.unitFactor = 1,
    this.stripsPerBox = 0,
    this.unitsPerStrip = 0,
    this.unitKind = '',
  })  : soldStrips = soldStrips.toDouble(),
        returnedStrips = returnedStrips.toDouble();

  final int productId;
  final String productName;
  final double soldStrips;
  final double returnedStrips;
  final double pricePerStrip;
  final int? batchId;

  /// الوحدة اللي اتباع بيها السطر (box/strip/unit) ومعاملها بالشرائط.
  final String unit;
  final double unitFactor;

  /// تحويل الوحدات: كام شريط في العلبة وكام وحدة في الشريط — عشان المرتجع
  /// يقدر يختار الوحدة اللي العميل رجّع بيها.
  final double stripsPerBox;
  final double unitsPerStrip;

  /// اسم الوحدة المفردة (قرص/كبسولة/فيال…) من ملف الصنف.
  final String unitKind;

  /// اسم الوحدة المفردة للعرض.
  String get singleUnitLabel => unitKind.trim().isEmpty ? tr('وحدة') : unitKind.trim();

  /// الكمية بالوحدة اللي اتباعت بيها (لو مش شريط).
  double get soldUnits => unitFactor <= 0 ? soldStrips.toDouble() : soldStrips / unitFactor;

  String get unitLabel => switch (unit) {
        'box' => tr('علبة'),
        'unit' => tr('وحدة'),
        _ => tr('شريط'),
      };

  /// رقم مختصر من غير كسور زيادة.
  static String _qtyText(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    final text = v.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  /// نص العرض: «١٠ شريط» أو «١٠ شريط (١٠٠ قرص)».
  String get display {
    if (unit.isEmpty || unit == 'strip' || unitFactor <= 0 || unitFactor == 1) {
      return trf('{count} شريط', {'count': _qtyText(soldStrips)});
    }
    return trf('{strips} شريط ({units} {unit})', {
      'strips': _qtyText(soldStrips),
      'units': _qtyText(soldUnits),
      'unit': unitLabel,
    });
  }

  double get remaining {
    final r = soldStrips - returnedStrips;
    return r < 0 ? 0 : (r > soldStrips ? soldStrips : r);
  }

  /// الكمية المتبقية بالوحدة اللي اتباع بيها السطر.
  double get remainingUnits => unitFactor <= 0 ? remaining : remaining / unitFactor;
}

/// سطر مرتجع بعد الحساب.
class ReturnLine {
  ReturnLine({
    required this.productId,
    required this.productName,
    required num qtyStrips,
    required this.total,
    this.batchId,
  }) : qtyStrips = qtyStrips.toDouble();

  final int productId;
  final String productName;
  final double qtyStrips;
  final double total;
  final int? batchId;
}

class ReturnPlan {
  const ReturnPlan({required this.lines, required this.errors});

  final List<ReturnLine> lines;
  final List<String> errors;

  double get total => lines.fold(0, (sum, l) => sum + l.total);

  double get strips => lines.fold<double>(0, (sum, l) => sum + l.qtyStrips);

  bool get ok => errors.isEmpty && lines.isNotEmpty;

  bool get isFullReturn =>
      ok && lines.every((l) => true);
}

class ReturnMath {
  /// يبني خطة مرتجع من الكميات المطلوبة لكل صنف.
  static ReturnPlan plan(Map<int, num> requestedByProduct, List<ReturnableLine> sold) {
    final lines = <ReturnLine>[];
    final errors = <String>[];

    requestedByProduct.forEach((productId, qty) {
      final line = sold.where((l) => l.productId == productId).toList();
      if (line.isEmpty) {
        errors.add(tr('الصنف مش في الفاتورة'));
        return;
      }
      final merged = line.first;
      final qtyValue = qty.toDouble();
      if (qtyValue <= 0) return;
      if (qtyValue > merged.remaining + 0.0001) {
        errors.add(trf('{name}: الكمية المطلوبة أكبر من المتبقي ({left})',
            {'name': merged.productName, 'left': merged.remaining}));
        return;
      }
      final total = _round2(merged.pricePerStrip * qtyValue);
      lines.add(ReturnLine(
        productId: productId,
        productName: merged.productName,
        qtyStrips: qtyValue,
        total: total,
        batchId: merged.batchId,
      ));
    });

    if (lines.isEmpty && errors.isEmpty) errors.add(tr('اختار كمية واحدة على الأقل'));
    return ReturnPlan(lines: lines, errors: errors);
  }

  /// هل المرتجع ده كامل الفاتورة؟
  static bool isFullReturn(ReturnPlan plan, List<ReturnableLine> sold) {
    if (!plan.ok) return false;
    for (final line in sold) {
      final planned = plan.lines
          .where((l) => l.productId == line.productId)
          .fold<double>(0, (s, l) => s + l.qtyStrips);
      if ((line.remaining - planned).abs() > 0.0001) return false;
    }
    return true;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
