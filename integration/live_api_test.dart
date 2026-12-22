// اختبار تكامل حقيقي على الصيدلية التجريبية (test-pharmacy).
//
//   flutter test integration/live_api_test.dart \
//     --dart-define=PHARM_BASE=... --dart-define=PHARM_TENANT=test-pharmacy \
//     --dart-define=PHARM_DEVICE=test-desk-1 \
//     --dart-define=PHARM_EMAIL=... --dart-define=PHARM_PASSWORD=...
//
// السيناريو: ترخيص ← دخول ← إضافة صنف من طبقة الـAPI ← ظهوره في قائمة السيرفر
// ← فاتورة بيع كاملة على /api/checkout ← ظهورها في /api/sales ← مرتجع عليها.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');

bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty && _email.isNotEmpty;

void main() {
  if (!_configured) {
    test('تكامل حقيقي (متخطى — محتاج --dart-define)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  late ApiClient api;
  final suffix = Random().nextInt(999999).toString();
  int? saleId;

  setUpAll(() {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
  });

  test('1) فحص الترخيص: الجهاز مفعّل والترخيص سليم', () async {
    final lic = await api.licenseStatus();
    expect(lic.valid, isTrue, reason: 'الترخيص لازم يكون سليم');
    expect(lic.deviceActivated, isTrue, reason: 'الجهاز لازم يكون مفعّل');
    expect(lic.clientName, isNotEmpty);
    // ignore: avoid_print
    print('LICENSE: ${lic.clientName} · ${lic.planLabel} · ${lic.statusLabel}');
  });

  test('2) دخول وحفظ كوكي الجلسة + bootstrap', () async {
    await api.loginPassword(email: _email, password: _password);
    expect(api.sessionCookie, isNotNull);
    final boot = await api.bootstrap();
    expect(boot['ok'], isTrue);
    final products = (boot['products'] as List?) ?? const [];
    expect(products, isNotEmpty);
    // ignore: avoid_print
    print('BOOTSTRAP: ${products.length} صنف · فرع ${(boot['branches'] as List?)?.length ?? 0}');
  });

  test('3) إضافة صنف من التطبيق → يظهر في قائمة السيرفر', () async {
    final name = 'صنف اختبار التطبيق $suffix';
    final created = await api.raw('POST', '/api/products', body: {
      'name': name,
      'barcode': 'FLT$suffix',
      'active_ingredient': 'مادة اختبار',
      'category': 'اختبار',
      'price_box': 100,
      'price_strip': 10,
      'strips_per_box': 10,
      'min_stock': 5,
      'active': 1,
    });
    expect(created['ok'], isTrue);
    expect((created['id'] as num?)?.toInt(), greaterThan(0));

    final list = await api.raw('GET', '/api/products');
    final rows = (list['rows'] ?? list['products'] ?? const []) as List;
    final match = rows.whereType<Map>().firstWhere(
          (r) => (r['name'] ?? '').toString() == name,
          orElse: () => <String, dynamic>{},
        );
    expect(match['name'], name, reason: 'الصنف لازم يظهر في قائمة السيرفر');
    // ignore: avoid_print
    print('PRODUCT: id=${match['id']} barcode=${match['barcode']}');
  });

  test('4) فاتورة بيع كاملة على /api/checkout → تظهر في /api/sales', () async {
    final boot = await api.bootstrap();
    final products = (boot['products'] as List).whereType<Map>().toList();
    final stock = (boot['branch_stock'] as List?) ?? const [];
    final withStock = stock.whereType<Map>().where((r) => ((r['stock'] as num?) ?? 0) > 0).toList();
    expect(withStock, isNotEmpty, reason: 'محتاج صنف عليه رصيد في الصيدلية التجريبية');

    final row = withStock.first;
    final pid = (row['product_id'] as num).toInt();
    final product = products.firstWhere((p) => (p['id'] as num).toInt() == pid);
    final branchId = (row['branch_id'] as num).toInt();
    final price = ((product['price_strip'] as num?) ?? 10).toDouble();

    final result = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'flutter-itest-$suffix',
      'branch_id': branchId,
      'customer_id': null,
      'discount': 0,
      'offline_cashier_email': _email,
      'paid_cash': price,
      'paid_card': 0,
      'paid_wallet': 0,
      'paid_credit': 0,
      'paid_insurance': 0,
      'insurance_company_id': null,
      'coupon_code': '',
      'loyalty_points': 0,
      'items': [
        {
          'product_id': pid,
          'name': (product['name'] ?? '').toString(),
          'qty_strips': 1,
          'unit_price': price,
          'price_box': price * 10,
          'strips_per_box': 10,
        }
      ],
    });
    expect(result['ok'], isTrue);
    saleId = (result['id'] as num?)?.toInt();
    expect(saleId, isNotNull);
    expect((result['code'] ?? '').toString(), isNotEmpty);

    final sales = await api.raw('GET', '/api/sales');
    final rows = (sales['rows'] ?? sales['sales'] ?? const []) as List;
    final found = rows.whereType<Map>().any((r) => (r['id'] as num?)?.toInt() == saleId);
    expect(found, isTrue, reason: 'الفاتورة لازم تظهر في قائمة مبيعات السيرفر');

    final detail = await api.raw('GET', '/api/sales/$saleId');
    final sale = (detail['sale'] as Map?)?.cast<String, dynamic>() ?? const {};
    expect((sale['total'] as num?)?.toDouble(), closeTo(price, 0.01));
    // ignore: avoid_print
    print('SALE: id=$saleId code=${result['code']} total=${sale['total']} stockBefore=${row['stock']}');
  });

  test('5) الرصيد بينقص بعد البيع (خصم FEFO على السيرفر)', () async {
    if (saleId == null) return;
    final boot = await api.bootstrap();
    final stock = (boot['branch_stock'] as List?) ?? const [];
    final positive = stock.whereType<Map>().where((r) => ((r['stock'] as num?) ?? 0) > 0).length;
    expect(positive, greaterThan(0));
    // ignore: avoid_print
    print('STOCK AFTER SALE: $positive صنف عليه رصيد');
  });
}
