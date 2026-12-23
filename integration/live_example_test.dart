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

void main() {
  if (!_configured) {
    test('مثال السيرفر (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('مثال السيرفر الحقيقي: 2 جاست ريج × 32، خصم 5.10 → 59.00', () async {
    final api = ApiClient(
      baseUrl: _base,
      tenantSlug: _tenant,
      deviceId: _device,
    );
    await api.loginPassword(email: _email, password: _password);
    final products = await api.raw('GET', '/api/products');
    final rows = ((products['rows'] as List?) ?? const []).whereType<Map>().toList();
    final p = rows.firstWhere((r) => '${r['name']}'.contains('جاست'), orElse: () => <String, dynamic>{});
    // ignore: avoid_print
    print('PRODUCT: ${p['name']} price_strip=${p['price_strip']}');
    final id = (p['id'] as num).toInt();
    final price = double.parse('${p['price_strip']}');

    final totals = computeTotals(
      [PricingLine(productId: id, category: '${p['category']}', unitPrice: price, qty: 2)],
      manualDiscount: 5.10,
      taxRate: 14,
      taxIncluded: true,
      roundingStep: 0.25,
    );
    // ignore: avoid_print
    print('APP TOTALS: subtotal=${totals.subtotal} discount=${totals.discountApplied} '
        'tax=${totals.taxAmount} total=${totals.total} rounding=${totals.roundingAmount}');

    final sale = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'example-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1003,
      'items': [
        {
          'product_id': id,
          'qty_strips': 2,
          'unit_price': price,
          'price_box': double.tryParse('${p['price_box']}') ?? 0,
          'strips_per_box': (p['strips_per_box'] as num?)?.toInt() ?? 1,
        },
      ],
      'discount': 5.10,
      'paid_cash': totals.total,
      'paid_card': 0,
      'paid_wallet': 0,
    });
    final serverTotal = double.tryParse('${sale['total'] ?? sale['sale']?['total'] ?? ''}') ?? 0;
    // ignore: avoid_print
    print('SERVER: ok=${sale['ok']} code=${sale['code'] ?? sale['sale']?['code']} total=$serverTotal '
        'tax=${sale['tax_amount'] ?? sale['sale']?['tax_amount']} discount=${sale['discount'] ?? sale['sale']?['discount']}');
    expect(sale['ok'], isTrue);
    if (serverTotal > 0) expect((serverTotal - totals.total).abs() < 0.01, isTrue);
  });
}
