import 'api_client.dart';

/// العروض وأكواد الخصم ونقاط الولاء — نفس مسارات الموقع:
/// `GET/POST /api/offers` · `GET/POST /api/coupons` · `POST /api/loyalty/adjust`.
class MarketingRepository {
  MarketingRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final existing = api ?? await ApiClient.fromSettings();
    api = existing;
    return existing;
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> res) {
    final rows = res['rows'];
    if (rows is List) {
      return rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  Future<List<Map<String, dynamic>>> offers() async {
    final client = await _client();
    return _rows(await client.raw('GET', '/api/offers'));
  }

  Future<void> createOffer({
    required String title,
    String description = '',
    double discountPercent = 0,
    String category = '',
    String endsAt = '',
    bool active = true,
  }) async {
    final client = await _client();
    await client.raw('POST', '/api/offers', body: {
      'title': title,
      'description': description,
      'discount_percent': discountPercent,
      if (category.trim().isNotEmpty) 'category': category.trim(),
      if (endsAt.trim().isNotEmpty) 'ends_at': endsAt.trim(),
      'active': active ? 1 : 0,
    });
  }

  Future<List<Map<String, dynamic>>> coupons() async {
    final client = await _client();
    return _rows(await client.raw('GET', '/api/coupons'));
  }

  Future<void> createCoupon({
    required String code,
    double discountPercent = 0,
    double discountAmount = 0,
    double minTotal = 0,
    int? maxUses,
    String expiresAt = '',
    bool active = true,
  }) async {
    final client = await _client();
    await client.raw('POST', '/api/coupons', body: {
      'code': code.trim(),
      if (discountPercent > 0) 'discount_percent': discountPercent,
      if (discountAmount > 0) 'discount_amount': discountAmount,
      if (minTotal > 0) 'min_total': minTotal,
      if (maxUses != null) 'max_uses': maxUses,
      if (expiresAt.trim().isNotEmpty) 'expires_at': expiresAt.trim(),
      'active': active ? 1 : 0,
    });
  }

  /// تعديل نقاط الولاء يدويًا (+/−) — نفس `POST /api/loyalty/adjust`.
  Future<void> adjustLoyalty({required int customerId, required int points}) async {
    final client = await _client();
    await client.raw('POST', '/api/loyalty/adjust', body: {
      'customer_id': customerId,
      'points': points,
    });
  }

  static String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');
}
