/// حسابات المخزون والتشغيلات — دوال خالصة (بدون قاعدة بيانات) عشان تتختبر لوحدها.
class BatchLike {
  BatchLike({
    required this.id,
    required this.batchNo,
    required this.expiryDate,
    required num qtyStrips,
    this.costStrip = 0,
    this.bonusQty = 0,
    this.branchId,
  }) : qtyStrips = qtyStrips.toDouble();

  final int id;
  final String batchNo;

  /// تاريخ الصلاحية بصيغة yyyy-MM-dd (أو ISO كامل).
  final String expiryDate;
  final double qtyStrips;
  final double costStrip;
  final int bonusQty;
  final int? branchId;

  DateTime? get expiry {
    if (expiryDate.isEmpty) return null;
    return DateTime.tryParse(expiryDate.length <= 10 ? expiryDate : expiryDate.substring(0, 10));
  }

  double get availableStrips => qtyStrips < 0 ? 0 : qtyStrips;
}

/// تخصيص كمية من التشغيلات بترتيب FEFO (الأقرب انتهاءً أولًا).
class FefoAllocation {
  FefoAllocation({required this.batch, required num qty}) : qty = qty.toDouble();

  final BatchLike batch;
  final double qty;
}

class FefoResult {
  FefoResult({
    required this.allocations,
    required num shortfall,
    required num expiredStrips,
  })  : shortfall = shortfall.toDouble(),
        expiredStrips = expiredStrips.toDouble();

  final List<FefoAllocation> allocations;

  /// الكمية اللي مفيش لها رصيد صالح.
  final double shortfall;

  /// رصيد موجود بس منتهي الصلاحية (مش بيتصرف).
  final double expiredStrips;

  bool get fulfilled => shortfall == 0;
}

class StockMath {
  /// إجمالي الرصيد (كل التشغيلات، بما فيها المنتهي).
  static double totalStrips(Iterable<BatchLike> batches) =>
      batches.fold(0.0, (sum, b) => sum + b.availableStrips);

  /// الرصيد الصالح للصرف: غير منتهي وبه كمية.
  static double sellableStrips(Iterable<BatchLike> batches, {DateTime? now}) {
    final today = _dayOnly(now ?? DateTime.now());
    return batches
        .where((b) => !isExpired(b, today: today) && b.availableStrips > 0)
        .fold<double>(0, (sum, b) => sum + b.availableStrips);
  }

  static bool isExpired(BatchLike b, {DateTime? today}) {
    final e = b.expiry;
    if (e == null) return false;
    return e.isBefore(_dayOnly(today ?? DateTime.now()));
  }

  /// تنبيه قرب الانتهاء (افتراضيًا ٩٠ يوم زي النظام الحالي).
  static bool isNearExpiry(BatchLike b, {DateTime? today, int days = 90}) {
    final e = b.expiry;
    if (e == null) return false;
    final t = _dayOnly(today ?? DateTime.now());
    if (e.isBefore(t)) return false;
    return e.difference(t).inDays <= days;
  }

  /// ترتيب FEFO: الأقرب انتهاءً الأول، والتشغيلات من غير تاريخ في الآخر.
  static List<BatchLike> fefoOrder(Iterable<BatchLike> batches, {DateTime? today}) {
    final todayOnly = _dayOnly(today ?? DateTime.now());
    final list = batches.where((b) => !isExpired(b, today: todayOnly) && b.availableStrips > 0).toList();
    list.sort((a, b) {
      final ea = a.expiry;
      final eb = b.expiry;
      if (ea == null && eb == null) return a.id.compareTo(b.id);
      if (ea == null) return 1;
      if (eb == null) return -1;
      final c = ea.compareTo(eb);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return list;
  }

  /// توزيع كمية مطلوبة على التشغيلات بترتيب FEFO.
  static FefoResult allocate(Iterable<BatchLike> batches, num requestedNum, {DateTime? today}) {
    final ordered = fefoOrder(batches, today: today);
    final allocations = <FefoAllocation>[];
    var remaining = requestedNum < 0 ? 0.0 : requestedNum.toDouble();
    for (final b in ordered) {
      if (remaining <= 0) break;
      final take = b.availableStrips >= remaining ? remaining : b.availableStrips;
      allocations.add(FefoAllocation(batch: b, qty: take));
      remaining -= take;
    }
    final expired = batches
        .where((b) => isExpired(b, today: today) && b.availableStrips > 0)
        .fold<double>(0, (sum, b) => sum + b.availableStrips);
    return FefoResult(allocations: allocations, shortfall: remaining, expiredStrips: expired);
  }

  /// متوسط تكلفة الشريط من التشغيلات الصالحة (مرجّح بالكمية).
  static double averageCost(Iterable<BatchLike> batches, {DateTime? today}) {
    final valid = fefoOrder(batches, today: today);
    final qty = valid.fold<double>(0, (sum, b) => sum + b.availableStrips);
    if (qty == 0) return 0;
    final value = valid.fold<double>(0, (sum, b) => sum + b.costStrip * b.availableStrips);
    return value / qty;
  }

  /// الحالة اللي تتعرض في القائمة.
  static StockState stateOf(Iterable<BatchLike> batches, {num minStrips = 0, DateTime? today}) {
    final sellable = sellableStrips(batches, now: today);
    if (sellable <= 0) {
      final total = totalStrips(batches);
      return total > 0 ? StockState.expiredOnly : StockState.out;
    }
    if (sellable <= minStrips) return StockState.low;
    return StockState.available;
  }

  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

enum StockState { available, low, out, expiredOnly }
