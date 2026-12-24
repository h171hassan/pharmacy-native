// مقارنة حساب فاتورة حقيقية بين التطبيق والسيرفر.
//
// التشغيل (بيحتاج بيانات صيدلية، وبتتخطى نفسها لو مش موجودة):
//   flutter test integration/live_invoice_math_test.dart \
//     --dart-define=SERVER_URL=... --dart-define=PHARM_TENANT=... \
//     --dart-define=PHARM_DEVICE=... --dart-define=PHARM_EMAIL=... \
//     --dart-define=PHARM_PASSWORD=... \
//     --dart-define=PHARM_INVOICE=TT03-000075
//
// بيطبع رد السيرفر الخام للفاتورة (list + detail) بين `=== INVOICE` و`=== END`
// عشان نقارن الحقول واحد واحد، وبيحسب نفس أرقام الفاتورة في التطبيق من سطورها.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/pricing_math.dart';

const _base = String.fromEnvironment('SERVER_URL',
    defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
const _invoice = String.fromEnvironment('PHARM_INVOICE', defaultValue: 'TT03-000075');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty && _email.isNotEmpty;

double _n(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim().replaceAll(',', '')) ?? 0;
}

void main() {
  if (!_configured) {
    test('حساب فاتورة حقيقية (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('فاتورة $_invoice: رد السيرفر الخام + حساب التطبيق', timeout: const Timeout(Duration(minutes: 2)),
      () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);

    final list = await api.raw('GET', '/api/sales?limit=100');
    final rows = ((list['rows'] as List?) ?? (list['sales'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    final match = rows.where((r) => '${r['invoice_no'] ?? r['invoiceNo'] ?? ''}' == _invoice).toList();
    final target = match.isNotEmpty ? match.first : (rows.isNotEmpty ? rows.first : <String, dynamic>{});

    // ignore: avoid_print
    print('=== INVOICE list\n${const JsonEncoder.withIndent('  ').convert(target)}\n=== END');

    final id = target['id'];
    Map<String, dynamic> detail = Map<String, dynamic>.from(target);
    if (id != null) {
      detail = await api.raw('GET', '/api/sales/$id');
      // ignore: avoid_print
      print('=== INVOICE detail\n${const JsonEncoder.withIndent('  ').convert(detail)}\n=== END');
    }

    // حساب التطبيق من سطور الفاتورة زي ما رجعوا من السيرفر.
    final rawLines = ((detail['lines'] as List?) ?? (detail['items'] as List?) ?? const [])
        .whereType<Map>()
        .toList();
    final pricing = <PricingLine>[
      for (final l in rawLines)
        PricingLine(
          productId: (l['product_id'] as num?)?.toInt() ?? 0,
          category: '${l['category'] ?? ''}',
          unitPrice: _n(l['price'] ?? l['unit_price']),
          qty: _n(l['qty']),
        ),
    ];
    if (pricing.isNotEmpty) {
      final totals = computeTotals(
        pricing,
        manualDiscount: _n(detail['discount']),
        taxRate: _n(detail['tax_rate']),
        taxIncluded: detail['tax_included'] == true,
        roundingStep: _n(detail['rounding_step']),
      );
      // ignore: avoid_print
      print('APP  subtotal=${totals.subtotal} discount=${totals.discountApplied} '
          'tax=${totals.taxAmount} rounding=${totals.roundingAmount} total=${totals.total}');
    }
    // ignore: avoid_print
    print('SRV  subtotal=${detail['subtotal']} discount=${detail['discount']} '
        'offer=${detail['offer_discount']} rounding=${detail['rounding_amount']} '
        'total=${detail['total']} paid=${detail['paid']}');
  });
}
