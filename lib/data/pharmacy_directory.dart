import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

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
  const PharmacySearchResult({this.items = const [], this.error, this.rateLimited = false});

  final List<PharmacyOption> items;
  final String? error;
  final bool rateLimited;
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

  static const int minQueryLength = 3;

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
      return const PharmacySearchResult(error: 'تعذر الاتصال بالخادم. حاول تاني.');
    }

    if (res.statusCode == 429) {
      return const PharmacySearchResult(
        rateLimited: true,
        error: 'بحثت كتير بسرعة. استنى لحظة وحاول تاني.',
      );
    }
    if (res.statusCode != 200) {
      return const PharmacySearchResult(error: 'تعذر تحميل قائمة الصيدليات.');
    }

    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final raw = decoded is Map ? decoded['pharmacies'] ?? decoded['rows'] ?? decoded['items'] : decoded;
      final list = (raw as List? ?? const [])
          .whereType<Map>()
          .map((m) => PharmacyOption.fromJson(m.cast<String, dynamic>()))
          .where((p) => p.slug.isNotEmpty)
          .take(20)
          .toList();
      return PharmacySearchResult(items: list);
    } catch (_) {
      return const PharmacySearchResult(error: 'رد غير متوقع من الخادم.');
    }
  }

  /// تطبيع نص البحث: شيل المسافات الزيادة ووحّد الشكل.
  static String normalizeQuery(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  void dispose() => _http.close();
}
