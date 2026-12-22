import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import '../app/i18n.dart';

/// صيدلية واحدة زي ما بترجع من دليل الصيدليات العام (slug + name بس).
class PharmacyOption {
  const PharmacyOption({required this.slug, required this.name});

  final String slug;
  final String name;

  factory PharmacyOption.fromJson(Map<String, dynamic> j) => PharmacyOption(
        slug: (j['slug'] ?? '').toString(),
        name: (j['name'] ?? j['client_name'] ?? '').toString(),
      );
}

/// نتيجة بحث الدليل.
class PharmacySearchResult {
  const PharmacySearchResult({
    this.items = const [],
    this.error,
    this.rateLimited = false,
    this.needMore = false,
  });

  final List<PharmacyOption> items;
  final String? error;
  final bool rateLimited;

  /// السيرفر طلب حروف أكتر (need_more).
  final bool needMore;
}

/// دليل الصيدليات — مسار واحد بس: GET /api/public/pharmacies?q=
///
/// القواعد من السيرفر: ٣ حروف على الأقل، ٢٠ نتيجة كحد أقصى، و429 لو الطلبات زادت.
/// البحث محلي على اللي اترجع، والـdebounce مسؤولية الشاشة.
class PharmacyDirectory {
  PharmacyDirectory({required this.baseUrl, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  /// البحث بيبدأ من أول حرف (قرار المستخدم) — السيرفر لو رجّع need_more بنعرض رسالته.
  static const int minQueryLength = 1;

  Future<PharmacySearchResult> search(String query) async {
    final q = normalizeQuery(query);
    if (q.length < minQueryLength) {
      return const PharmacySearchResult(items: []);
    }
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/api/public/pharmacies').replace(queryParameters: {'q': q});
    http.Response res;
    try {
      res = await _http
          .get(uri, headers: const {'accept': 'application/json'})
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      return PharmacySearchResult(error: tr('تعذر الاتصال بالخادم. حاول تاني.'));
    }

    if (res.statusCode == 429) {
      return PharmacySearchResult(
        rateLimited: true,
        error: tr('بحثت كتير بسرعة. استنى لحظة وحاول تاني.'),
      );
    }
    if (res.statusCode == 401) {
      // مشكلة صلاحيات/مسار — مش «مفيش نتايج».
      return PharmacySearchResult(
        error: tr('السيرفر رفض الطلب (401). حدّث التطبيق أو كلّم الدعم.'),
      );
    }
    if (res.statusCode >= 500) {
      return PharmacySearchResult(error: tr('السيرفر مش متاح دلوقتي. حاول تاني بعد شوية.'));
    }
    if (res.statusCode != 200) {
      return PharmacySearchResult(
          error: trf('تعذر تحميل قائمة الصيدليات ({code}).', {'code': res.statusCode}));
    }

    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map && decoded['need_more'] == true) {
        return PharmacySearchResult(
          needMore: true,
          error: (decoded['message'] ?? tr('اكتب ٣ حروف على الأقل')).toString(),
        );
      }
      // السيرفر بيرجّع {"ok":true,"results":[{slug,name}],"count":N}
      final raw = decoded is Map
          ? decoded['results'] ?? decoded['pharmacies'] ?? decoded['rows'] ?? decoded['items']
          : decoded;
      final list = (raw as List? ?? const [])
          .whereType<Map>()
          .map((m) => PharmacyOption.fromJson(m.cast<String, dynamic>()))
          .where((p) => p.slug.isNotEmpty)
          .take(20)
          .toList();
      return PharmacySearchResult(items: list);
    } catch (_) {
      return PharmacySearchResult(error: tr('رد غير متوقع من الخادم.'));
    }
  }

  /// تطبيع نص البحث: شيل المسافات الزيادة ووحّد الشكل.
  static String normalizeQuery(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  void dispose() => _http.close();
}
