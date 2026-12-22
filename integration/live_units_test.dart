// وحدات العد على السيرفر الحقيقي: علبة + شريط + قرص في نفس الفاتورة.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/product_models.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

double _num(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('وحدات (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('بيع علبة + شريط + قرص: السيرفر يحسب الشرائط والوحدات والمخزون ينقص صح',
      timeout: const Timeout(Duration(minutes: 3)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);

    final boot = await api.bootstrap();
    final products = ((boot['products'] as List?) ?? const []).whereType<Map>().toList();
    final stock = ((boot['branch_stock'] as List?) ?? const []).whereType<Map>().toList();

    // صنف أقراص عليه سعر قرص ومقاس، وعليه رصيد كافي
    final available = {
      for (final s in stock)
        if (_num(s['stock']) >= 10) (s['product_id'] as num).toInt(): _num(s['stock']),
    };
    final candidates = products
        .map((p) => Product.fromApi(Map<String, dynamic>.from(p)))
        .where((p) => p.serverId != null && p.canSellUnit && available.containsKey(p.serverId))
        .toList();
    // ignore: avoid_print
    print('CANDIDATES: ${candidates.map((c) => "${c.serverId}:${c.unitKind}/box=${c.unitsPerBox}/strip=${c.unitsPerStrip}/stock=${available[c.serverId]}").join(" | ")}');
    expect(candidates, isNotEmpty, reason: 'محتاج صنف أقراص بسعر وحدة ورصيد');
    // محتاج رصيد يكفي علبة + شريطين + ٣ وحدات
    final p = candidates.firstWhere(
      (c) => (available[c.serverId] ?? 0) >= (c.unitsPerBox + c.unitsPerStrip + 1),
      orElse: () => candidates.first,
    );
    final productId = p.serverId!;
    final before = available[productId]!;
    // ignore: avoid_print
    print('UNIT PRODUCT: $productId ${p.name} kind=${p.unitKind} strips/box=${p.unitsPerBox} '
        'units/strip=${p.unitsPerStrip} price(strip=${p.stripPrice}, box=${p.boxPrice}, unit=${p.singleUnitPrice}) '
        'stock=$before');

    final boxQty = 1;
    final stripQty = 2;
    final unitQty = 3;
    final expectedStrips = boxQty * p.unitsPerBox + stripQty + unitQty / p.unitsPerStrip;
    // ignore: avoid_print
    print('EXPECTED strips=$expectedStrips');

    Future<double> stockOf() async {
      final res = await api.raw('GET', '/api/batches');
      return ((res['rows'] as List?) ?? const [])
          .whereType<Map>()
          .where((b) => (b['product_id'] as num?)?.toInt() == productId)
          .fold<double>(0, (sum, b) => sum + _num(b['qty_strips']));
    }

    final beforeAll = await stockOf();
    final expectedTotal = boxQty * p.boxPrice + stripQty * p.stripPrice + unitQty * p.singleUnitPrice;
    // ignore: avoid_print
    print('EXPECTED total=$expectedTotal');
    final sale = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'units-test-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1003,
      'items': [
        {
          'product_id': productId,
          'unit': 'box',
          'qty_units': boxQty,
          'qty_strips': boxQty * p.unitsPerBox,
          'unit_price': p.boxPrice,
          'price_box': p.boxPrice,
          'strips_per_box': p.unitsPerBox,
        },
        {
          'product_id': productId,
          'unit': 'strip',
          'qty_units': stripQty,
          'qty_strips': stripQty,
          'unit_price': p.stripPrice,
          'price_box': p.boxPrice,
          'strips_per_box': p.unitsPerBox,
        },
        {
          'product_id': productId,
          'unit': 'unit',
          'qty_units': unitQty,
          'qty_strips': unitQty / p.unitsPerStrip,
          'unit_price': p.singleUnitPrice,
          'price_box': p.boxPrice,
          'strips_per_box': p.unitsPerBox,
        },
      ],
      'discount': 0,
      'paid_cash': expectedTotal,
      'paid_card': 0,
      'paid_wallet': 0,
    });
    final serverTotal = _num(sale['total'] ?? sale['sale']?['total']);
    // ignore: avoid_print
    print('CHECKOUT: ok=${sale['ok']} error=${sale['error']} code=${sale['code'] ?? sale['sale']?['code']} '
        'total=$serverTotal');
    expect((serverTotal - expectedTotal).abs() < 0.01, isTrue,
        reason: 'إجمالي السيرفر ($serverTotal) لازم يساوي إجمالي التطبيق ($expectedTotal)');
    expect(sale['ok'], isTrue, reason: 'السيرفر رفض الفاتورة: ${sale['error']}');

    final saleId = _num(sale['id'] ?? sale['sale']?['id']).toInt();
    expect(saleId, greaterThan(0));

    // سطور الفاتورة زي ما السيرفر خزنها
    final detail = await api.raw('GET', '/api/sales/$saleId');
    final items = ((detail['items'] ?? detail['sale']?['items']) as List?) ?? const [];
    var stripsSum = 0.0;
    for (final item in items.whereType<Map>()) {
      final strips = _num(item['qty_strips']);
      stripsSum += strips;
      // ignore: avoid_print
      print('  ITEM: unit=${item['unit']} qty_units=${item['qty_units']} qty_strips=$strips '
          'unit_factor=${item['unit_factor']} unit_price=${item['unit_price']} total=${item['total']}');
    }
    expect((stripsSum - expectedStrips).abs() < 0.001, isTrue,
        reason: 'مجموع الشرائط في الفاتورة لازم يساوي $expectedStrips (طلع $stripsSum)');

    // المخزون نقص بالمقدار الصح
    final after = await stockOf();
    // ignore: avoid_print
    print('STOCK: before=$beforeAll after=$after diff=${beforeAll - after}');
    expect(((beforeAll - after) - expectedStrips).abs() < 0.001, isTrue,
        reason: 'المخزون لازم ينقص $expectedStrips شريط');
  });
}
