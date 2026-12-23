import 'local_db.dart';

/// الفرع اللي الكاشير شغال عليه دلوقتي.
///
/// السيرفر بيحسب `stock` على الفرع اللي في `?branch_id=`، ولو مش مبعوت
/// بيرجع للفرع الافتراضي بتاع الحساب — فسحب الأصناف لازم يبعت نفس الفرع
/// اللي الشاشة بتعرضه، وإلا الرصيد يبقى بتاع فرع تاني.
class ActiveBranch {
  ActiveBranch._();

  static const _key = 'active_branch_id';
  static int? _cached;

  static int? get currentSync => _cached;

  static Future<int?> current() async {
    if (_cached != null) return _cached;
    try {
      final raw = await LocalDb.get(_key);
      final parsed = int.tryParse((raw ?? '').trim());
      if (parsed != null && parsed > 0) _cached = parsed;
      return _cached;
    } catch (_) {
      return _cached;
    }
  }

  static Future<void> save(int? branchId) async {
    if (branchId == null || branchId <= 0) return;
    if (_cached == branchId) return;
    _cached = branchId;
    try {
      await LocalDb.set(_key, '$branchId');
    } catch (_) {
      // التخزين مش متاح (اختبارات) — الكاش كفاية.
    }
  }

  /// للاختبارات.
  static void resetForTests() => _cached = null;
}
