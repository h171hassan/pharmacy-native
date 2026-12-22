import 'dart:async';

import 'pharmacy_directory.dart';
import '../app/i18n.dart';

enum PharmacySearchStatus { idle, needMore, loading, results, empty, rateLimited, error }

class PharmacySearchState {
  const PharmacySearchState({
    required this.status,
    this.items = const [],
    this.message,
    this.query = '',
  });

  final PharmacySearchStatus status;
  final List<PharmacyOption> items;
  final String? message;
  final String query;

  bool get isBusy => status == PharmacySearchStatus.loading;
}

/// بيتحكم في بحث دليل الصيدليات:
/// - debounce حقيقي (طلب واحد لكل توقف في الكتابة، مش لكل حرف)
/// - تجاهل الردود القديمة (لو رجع رد لطلب قديم بعد الأحدث بيترمي)
/// - حالات واضحة: قائمة فاضية / محتاج حروف أكتر / حد الطلبات / فشل شبكة
class PharmacySearchController {
  PharmacySearchController({
    required this.directory,
    this.debounce = const Duration(milliseconds: 350),
    this.minChars = PharmacyDirectory.minQueryLength,
  });

  final PharmacyDirectory directory;
  final Duration debounce;
  final int minChars;

  Timer? _timer;
  int _sequence = 0;
  String _lastQuery = '';

  /// عدد الطلبات اللي اتبعتت فعلًا (للاختبار والتشخيص).
  int requestCount = 0;

  void onChanged(String raw, void Function(PharmacySearchState) emit) {
    _timer?.cancel();
    final query = PharmacyDirectory.normalizeQuery(raw);

    if (query.isEmpty) {
      _sequence++; // أي رد قديم بيترمي
      _lastQuery = '';
      emit(const PharmacySearchState(status: PharmacySearchStatus.idle));
      return;
    }
    if (query.length < minChars) {
      _sequence++;
      _lastQuery = query;
      emit(PharmacySearchState(
        status: PharmacySearchStatus.needMore,
        message: tr('اكتب حرف واحد على الأقل'),
        query: query,
      ));
      return;
    }
    if (query == _lastQuery) return; // نفس النص — مفيش طلب جديد
    _lastQuery = query;

    emit(PharmacySearchState(status: PharmacySearchStatus.loading, query: query));
    _timer = Timer(debounce, () => _run(query, emit));
  }

  Future<void> _run(String query, void Function(PharmacySearchState) emit) async {
    final ticket = ++_sequence;
    requestCount++;
    final result = await directory.search(query);
    // رد قديم؟ ارميه.
    if (ticket != _sequence) return;

    if (result.needMore) {
      emit(PharmacySearchState(
        status: PharmacySearchStatus.needMore,
        message: result.error ?? tr('اكتب ٣ حروف على الأقل'),
        query: query,
      ));
      return;
    }
    if (result.rateLimited) {
      emit(PharmacySearchState(
        status: PharmacySearchStatus.rateLimited,
        message: tr('استنى شوية وجرب تاني — البحث اتبعت كتير في وقت قصير.'),
        query: query,
      ));
      return;
    }
    if (result.error != null) {
      emit(PharmacySearchState(status: PharmacySearchStatus.error, message: result.error, query: query));
      return;
    }
    if (result.items.isEmpty) {
      emit(PharmacySearchState(
        status: PharmacySearchStatus.empty,
        message: tr('مفيش صيدلية بالاسم ده. جرّب اسم تاني أو أدخل الكود يدويًا.'),
        query: query,
      ));
      return;
    }
    emit(PharmacySearchState(status: PharmacySearchStatus.results, items: result.items, query: query));
  }

  /// إلغاء أي طلب معلّق (مثلًا عند قفل الشاشة).
  void dispose() {
    _timer?.cancel();
    _sequence++;
  }
}
