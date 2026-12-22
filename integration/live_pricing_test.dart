// تكامل حقيقي: حساب الإجمالي في التطبيق (عروض + ضريبة + تقريب) لازم يطابق السيرفر.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/pricing_math.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('تكامل التسعير (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  late ApiClient api;
  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
  });

  test('الإجمالي المحسوب في التطبيق = إجمالي السيرفر (بيع بيتقبل)', () async {
    final boot = await api.bootstrap();
    final settings = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final offers = ((boot['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final branchPrices = ((boot['branch_prices'] as List?) ?? const []).whereType<Map>().toList();
    final products = ((boot['products'] as List?) ?? const []).whereType<Map>().toList();
    final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();

    // صنف عليه رصيد في 1003
    final available = stock
        .where((s) => ((s['stock'] as num?) ?? 0) >= 2)
        .map((s) => (s['product_id'] as num).toInt())
        .toSet();
    final product = products.firstWhere(
      (p) => available.contains((p['id'] as num).toInt()),
      orElse: () => <String, dynamic>{},
    );
    expect(product, isNotEmpty, reason: 'محتاج صنف عليه رصيد');
    final productId = (product['id'] as num).toInt();
    final branchPrice = branchPrices.firstWhere(
      (b) => (b['product_id'] as num?)?.toInt() == productId && (b['branch_id'] as num?)?.toInt() == 1003,
      orElse: () => <String, dynamic>{},
    );
    final unitPrice = branchPrice.isEmpty ? _num(product['price_strip']) : _num(branchPrice['price_strip']);

    final totals = computeTotals(
      [PricingLine(productId: productId, category: '${product['category']}', unitPrice: unitPrice, qty: 1)],
      offers: offers,
      taxRate: _num(settings['tax_rate']),
      taxIncluded: '${settings['tax_included']}' == '1',
      roundingStep: _num(settings['price_rounding']),
    );
    // ignore: avoid_print
    print('PRICING: product=$productId unit=$unitPrice offers=${offers.length} '
        'offerDiscount=${totals.offerDiscount} tax=${totals.taxAmount} total=${totals.total} '
        'settings(tax=${settings['tax_rate']}, included=${settings['tax_included']}, round=${settings['price_rounding']})');

    final sale = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'pricing-test-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1003,
      'items': [
        {
          'product_id': productId,
          'qty_strips': 1,
          'unit_price': unitPrice,
          'price_box': _num(product['price_box']),
          'strips_per_box': (product['strips_per_box'] as num?)?.toInt() ?? 1,
        },
      ],
      'discount': 0,
      'paid_cash': totals.total,
      'paid_card': 0,
      'paid_wallet': 0,
    });
    final serverTotal = _num(sale['total'] ?? sale['sale']?['total']);
    // ignore: avoid_print
    print('CHECKOUT: ok=${sale['ok']} code=${sale['code'] ?? sale['sale']?['code']} serverTotal=$serverTotal appTotal=${totals.total}');
    expect(sale['ok'], isTrue);
    if (serverTotal > 0) {
      expect((serverTotal - totals.total).abs() < 0.01, isTrue,
          reason: 'إجمالي التطبيق لازم يطابق السيرفر: app=${totals.total} server=$serverTotal');
    }
  });

  test('صنف داخل عرض (١٠٪ على فئة مستلزمات) — التطبيق بيحسب الخصم والسيرفر بيقبل', () async {
    final boot = await api.bootstrap();
    final settings = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final offers = ((boot['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final products = ((boot['products'] as List?) ?? const []).whereType<Map>().toList();
    final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();
    final branchPrices = ((boot['branch_prices'] as List?) ?? const []).whereType<Map>().toList();
    final available = stock
        .where((s) => ((s['stock'] as num?) ?? 0) >= 2)
        .map((s) => (s['product_id'] as num).toInt())
        .toSet();

    Map<String, dynamic> product = <String, dynamic>{};
    for (final o in offers.where((o) => o.usable)) {
      for (final p in products) {
        final id = (p['id'] as num).toInt();
        if (!available.contains(id)) continue;
        final matches = (o.productId != null && o.productId == id) ||
            (o.category.isNotEmpty && o.category == '${p['category']}');
        if (matches) {
          product = Map<String, dynamic>.from(p);
          break;
        }
      }
      if (product.isNotEmpty) break;
    }
    expect(product, isNotEmpty, reason: 'محتاج صنف داخل عرض عليه رصيد');

    final productId = (product['id'] as num).toInt();
    final bp = branchPrices.firstWhere(
      (b) => (b['product_id'] as num?)?.toInt() == productId && (b['branch_id'] as num?)?.toInt() == 1003,
      orElse: () => <String, dynamic>{},
    );
    final unitPrice = bp.isEmpty ? _num(product['price_strip']) : _num(bp['price_strip']);
    final totals = computeTotals(
      [PricingLine(productId: productId, category: '${product['category']}', unitPrice: unitPrice, qty: 1)],
      offers: offers,
      taxRate: _num(settings['tax_rate']),
      taxIncluded: '${settings['tax_included']}' == '1',
      roundingStep: _num(settings['price_rounding']),
    );
    // ignore: avoid_print
    print('OFFER SALE: product=$productId (${product['category']}) unit=$unitPrice '
        'offerDiscount=${totals.offerDiscount} total=${totals.total} '
        'applied=${totals.appliedOffers.map((a) => '${a.title}:${a.percent}%').join(',')}');
    expect(totals.offerDiscount, greaterThan(0), reason: 'لازم يكون فيه خصم عرض');

    final sale = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'offer-test-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1003,
      'items': [
        {
          'product_id': productId,
          'qty_strips': 1,
          'unit_price': unitPrice,
          'price_box': _num(product['price_box']),
          'strips_per_box': (product['strips_per_box'] as num?)?.toInt() ?? 1,
        },
      ],
      'discount': 0,
      'paid_cash': totals.total,
      'paid_card': 0,
      'paid_wallet': 0,
    });
    // ignore: avoid_print
    print('OFFER CHECKOUT: ok=${sale['ok']} code=${sale['code'] ?? sale['sale']?['code']} '
        'appTotal=${totals.total}');
    expect(sale['ok'], isTrue, reason: 'السيرفر لازم يقبل الإجمالي بعد خصم العرض');
  });
}
