// تكامل حقيقي: كوبون + نقاط ولاء في فاتورة واحدة على test-pharmacy.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/pricing_math.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty && _email.isNotEmpty;

double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('كوبون (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('فاتورة بكود خصم + نقاط ولاء بتتقبل من السيرفر', timeout: const Timeout(Duration(minutes: 2)), () async {
    final api = ApiClient(
      baseUrl: _base,
      tenantSlug: _tenant,
      deviceId: _device,
    );
    await api.loginPassword(email: _email, password: _password);
    final boot = await api.bootstrap();
    final settings = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final offers = ((boot['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final coupons = await api.raw('GET', '/api/coupons');
    final couponRows = ((coupons['rows'] as List?) ?? const []).whereType<Map>().toList();
    final customers = await api.raw('GET', '/api/customers');
    final customerRows = ((customers['rows'] as List?) ?? const []).whereType<Map>().toList();
    final withPoints = customerRows.where((c) => _num(c['loyalty_points']) >= 10).toList();
    final products = ((boot['products'] as List?) ?? const []).whereType<Map>().toList();
    final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();
    final available = stock.where((s) => _num(s['stock']) >= 2).map((s) => (s['product_id'] as num).toInt()).toSet();
    // الكوبون ليه حد أدنى ١٠٠ جنيه، فبنجيب صنف سعره يكفي (وبضاعف لو محتاج)
    final product = products.firstWhere(
      (p) => available.contains((p['id'] as num).toInt()) && _num(p['price_strip']) >= 100,
      orElse: () => <String, dynamic>{},
    );
    expect(product, isNotEmpty, reason: 'محتاج صنف سعره ١٠٠+ للكوبون');
    final productId = (product['id'] as num).toInt();
    final price = _num(product['price_strip']);

    final code = couponRows.isEmpty ? '' : '${couponRows.first['code']}';
    final customerId = withPoints.isEmpty ? null : (withPoints.first['id'] as num).toInt();
    final points = withPoints.isEmpty ? 0 : 10;
    double couponDiscount = 0;
    if (code.isNotEmpty) {
      final preview = await api.raw('POST', '/api/coupon/preview', body: {'code': code, 'subtotal': price});
      couponDiscount = _num(preview['discount']);
    }
    final totals = computeTotals(
      [PricingLine(productId: productId, category: '${product['category']}', unitPrice: price, qty: 1)],
      offers: offers,
      couponDiscount: couponDiscount,
      loyaltyDiscount: points * 0.5,
      taxRate: _num(settings['tax_rate']),
      taxIncluded: '${settings['tax_included']}' == '1',
      roundingStep: _num(settings['price_rounding']),
    );
    // ignore: avoid_print
    print('COUPON+POINTS: code=$code couponDiscount=$couponDiscount customer=$customerId points=$points '
        'offer=${totals.offerDiscount} total=${totals.total}');

    final sale = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'coupon-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1003,
      'customer_id': customerId,
      'items': [
        {
          'product_id': productId,
          'qty_strips': 1,
          'unit_price': price,
          'price_box': _num(product['price_box']),
          'strips_per_box': (product['strips_per_box'] as num?)?.toInt() ?? 1,
        },
      ],
      'discount': 0,
      'coupon_code': code,
      'loyalty_points': points,
      'paid_cash': totals.total,
      'paid_card': 0,
      'paid_wallet': 0,
    });
    // ignore: avoid_print
    print('COUPON CHECKOUT: ok=${sale['ok']} code=${sale['code'] ?? sale['sale']?['code']} '
        'appTotal=${totals.total} serverTotal=${sale['total'] ?? sale['sale']?['total']}');
    expect(sale['ok'], isTrue);
  });
}
