// سيناريو الفروع الكامل على test-pharmacy: بيع على 1003 → تحويل لـ1004 → دخول كاشير 1004 → بيع → مطابقة.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
const _cashierEmail = String.fromEnvironment('PHARM_CASHIER_EMAIL');
const _cashierPassword = String.fromEnvironment('PHARM_CASHIER_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

double _num(Object? v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

/// رصيد كل صنف في فرع: /api/branches-stock بيرجّع {branch_name, product_name, stock}
/// من غير معرّفات، فبنطابق بالاسم على قائمة الأصناف.
Future<Map<int, double>> _stockByProduct(ApiClient api, int branchId, {Map<String, int>? nameToId}) async {
  final res = await api.raw('GET', '/api/branches-stock');
  final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
  final names = nameToId ?? await _productNames(api);
  final branchName = await _branchName(api, branchId);
  final out = <int, double>{};
  for (final r in rows) {
    if ('${r['branch_name']}' != branchName) continue;
    final pid = names['${r['product_name']}'];
    if (pid == null) continue;
    out[pid] = (out[pid] ?? 0) + _num(r['stock']);
  }
  return out;
}

Future<Map<String, int>> _productNames(ApiClient api) async {
  final res = await api.raw('GET', '/api/products');
  final out = <String, int>{};
  for (final r in ((res['rows'] as List?) ?? const []).whereType<Map>()) {
    final id = (r['id'] as num?)?.toInt();
    if (id != null) out['${r['name']}'] = id;
  }
  return out;
}

Future<String> _branchName(ApiClient api, int branchId) async {
  final boot = await api.bootstrap();
  for (final b in ((boot['branches'] as List?) ?? const []).whereType<Map>()) {
    if ((b['id'] as num?)?.toInt() == branchId) return '${b['name']}';
  }
  return '';
}

void main() {
  if (!_configured) {
    test('سيناريو الفروع (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  sqfliteFfiInit();
  late ApiClient api;
  late Database db;

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDownAll(() async => db.close());

  test('١) دخول المدير + سحب البيانات + بيع على الفرع 1003 بينقص المخزون', timeout: const Timeout(Duration(minutes: 3)), () async {
    final report = await CatalogSync(api: api, db: db).pullAll();
    final localCount = (await db.query('products')).length;
    final stock1003 = await _stockByProduct(api, 1003);
    // ignore: avoid_print
    print('PULL: products=${report.products} batches=${report.batches} local=$localCount '
        'branch1003Products=${stock1003.length}');

    final candidate = stock1003.entries.where((e) => e.value >= 2).toList()..sort((a, b) => b.value.compareTo(a.value));
    expect(candidate, isNotEmpty, reason: 'محتاج صنف عليه رصيد في 1003');
    final productId = candidate.first.key;
    final before = stock1003[productId]!;

    final products = await api.raw('GET', '/api/products');
    final p = ((products['rows'] as List?) ?? const []).whereType<Map>().firstWhere(
          (r) => (r['id'] as num?)?.toInt() == productId,
          orElse: () => <String, dynamic>{},
        );
    // السيرفر بيحاسب بسعر الفرع — لازم ندفع نفس السعر.
    final boot = await api.bootstrap();
    final branchPrices = ((boot['branch_prices'] as List?) ?? const []).whereType<Map>().toList();
    final branchPrice = branchPrices.firstWhere(
      (b) => (b['product_id'] as num?)?.toInt() == productId && (b['branch_id'] as num?)?.toInt() == 1003,
      orElse: () => <String, dynamic>{},
    );
    final priceStrip = branchPrice.isEmpty ? _num(p['price_strip']) : _num(branchPrice['price_strip']);
    final perBox = (p['strips_per_box'] as num?)?.toInt() ?? 1;

    final offers = ((boot['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final settingsMap = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final totals = computeTotals(
      [PricingLine(productId: productId, category: '${p['category']}', unitPrice: priceStrip, qty: 1)],
      offers: offers,
      taxRate: _num(settingsMap['tax_rate']),
      taxIncluded: '${settingsMap['tax_included']}' == '1',
      roundingStep: _num(settingsMap['price_rounding']),
    );

    final sale = await api.raw('POST', '/api/checkout', body: {
      'client_uuid': 'branch-test-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1003,
      'items': [
        {
          'product_id': productId,
          'qty_strips': 1,
          'unit_price': priceStrip,
          'price_box': _num(p['price_box']),
          'strips_per_box': perBox,
        },
      ],
      'paid_cash': totals.total,
      'paid_card': 0,
      'paid_wallet': 0,
      'discount': 0,
    });
    final code = (sale['code'] ?? sale['sale']?['code'] ?? '').toString();
    final after = (await _stockByProduct(api, 1003))[productId] ?? 0;
    // ignore: avoid_print
    print('SALE 1003: product=$productId code=$code before=$before after=$after');
    expect(after, before - 1, reason: 'المخزون لازم ينقص ١ في الفرع 1003');
  });

  test('٢) تحويل كامل 1003 → 1004 والتشغيلة بتوصل بنفس الرقم والصلاحية', timeout: const Timeout(Duration(minutes: 3)), () async {
    final stock1003 = await _stockByProduct(api, 1003);
    final source = stock1003.entries.where((e) => e.value >= 3).toList()..sort((a, b) => b.value.compareTo(a.value));
    expect(source, isNotEmpty);
    final productId = source.first.key;

    final batches = await api.raw('GET', '/api/batches?branch_id=1003');
    final batchRows = ((batches['rows'] as List?) ?? const []).whereType<Map>().toList();
    final batch = batchRows.firstWhere(
      (b) => (b['product_id'] as num?)?.toInt() == productId && _num(b['qty_strips']) >= 2,
      orElse: () => <String, dynamic>{},
    );
    expect(batch, isNotEmpty, reason: 'محتاج تشغيلة عليها رصيد في 1003');
    final batchNo = '${batch['batch_no']}';
    final expiry = '${batch['expiry_date']}';

    final created = await api.raw('POST', '/api/transfers', body: {
      'from_branch_id': 1003,
      'to_branch_id': 1004,
      'note': 'سيناريو الفروع',
      'items': [
        {'product_id': productId, 'qty_strips': 2},
      ],
    });
    final transferId = (created['id'] as num?)?.toInt() ?? (created['transfer']?['id'] as num?)?.toInt();
    expect(transferId, isNotNull, reason: 'التحويل لازم يتعمل');

    for (final action in ['approve', 'ship', 'receive']) {
      await api.raw('POST', '/api/transfers/$transferId/$action', body: const {});
    }

    final targetBatches = await api.raw('GET', '/api/batches?branch_id=1004');
    final arrived = ((targetBatches['rows'] as List?) ?? const []).whereType<Map>().where((b) =>
        (b['product_id'] as num?)?.toInt() == productId &&
        '${b['batch_no']}' == batchNo &&
        '${b['expiry_date']}'.substring(0, 10) == expiry.substring(0, 10));
    // ignore: avoid_print
    print('TRANSFER: id=$transferId product=$productId batch=$batchNo expiry=$expiry arrived=${arrived.length}');
    expect(arrived, isNotEmpty, reason: 'التشغيلة لازم توصل 1004 بنفس الرقم والصلاحية');
  });

  test('٣) كاشير 1004 بيدخل ويشوف فرعه وباع عليه والأرصدة اتغيرت', timeout: const Timeout(Duration(minutes: 3)), () async {
    if (_cashierEmail.isEmpty) {
      // ignore: avoid_print
      print('CASHIER: مفيش بيانات كاشير — متخطى');
      return;
    }
    final cashier = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await cashier.loginPassword(email: _cashierEmail, password: _cashierPassword);
    final boot = await cashier.bootstrap();
    final user = (boot['user'] as Map?)?.cast<String, dynamic>() ?? const {};
    final branchId = (user['branch_id'] as num?)?.toInt();
    final stock1004 = await _stockByProduct(cashier, 1004);
    // ignore: avoid_print
    print('CASHIER: branch=$branchId role=${user['role']} stock1004Products=${stock1004.length}');
    expect(branchId, 1004);

    final candidate = stock1004.entries.where((e) => e.value >= 2).toList()..sort((a, b) => b.value.compareTo(a.value));
    expect(candidate, isNotEmpty, reason: 'محتاج صنف على 1004');
    final productId = candidate.first.key;
    final before1004 = candidate.first.value;
    final before1003 = (await _stockByProduct(cashier, 1003))[productId] ?? 0;

    final products = await cashier.raw('GET', '/api/products');
    final p = ((products['rows'] as List?) ?? const []).whereType<Map>().firstWhere(
          (r) => (r['id'] as num?)?.toInt() == productId,
          orElse: () => <String, dynamic>{},
        );
    final boot2 = await cashier.bootstrap();
    final bp = ((boot2['branch_prices'] as List?) ?? const []).whereType<Map>().firstWhere(
          (b) => (b['product_id'] as num?)?.toInt() == productId && (b['branch_id'] as num?)?.toInt() == 1004,
          orElse: () => <String, dynamic>{},
        );
    final price = bp.isEmpty ? _num(p['price_strip']) : _num(bp['price_strip']);

    final offers2 = ((boot2['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final settings2 = (boot2['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final totals2 = computeTotals(
      [PricingLine(productId: productId, category: '${p['category']}', unitPrice: price, qty: 1)],
      offers: offers2,
      taxRate: _num(settings2['tax_rate']),
      taxIncluded: '${settings2['tax_included']}' == '1',
      roundingStep: _num(settings2['price_rounding']),
    );

    final sale = await cashier.raw('POST', '/api/checkout', body: {
      'client_uuid': 'branch2-test-${DateTime.now().millisecondsSinceEpoch}',
      'branch_id': 1004,
      'items': [
        {
          'product_id': productId,
          'qty_strips': 1,
          'unit_price': price,
          'price_box': _num(p['price_box']),
          'strips_per_box': (p['strips_per_box'] as num?)?.toInt() ?? 1,
        },
      ],
      'paid_cash': totals2.total,
      'paid_card': 0,
      'paid_wallet': 0,
      'discount': 0,
    });
    final code = (sale['code'] ?? '').toString();
    final after1004 = (await _stockByProduct(cashier, 1004))[productId] ?? 0;
    final after1003 = (await _stockByProduct(cashier, 1003))[productId] ?? 0;
    // ignore: avoid_print
    print('SALE 1004: product=$productId code=$code 1004:$before1004→$after1004 1003:$before1003→$after1003');
    expect(after1004, before1004 - 1, reason: 'رصيد 1004 لازم ينقص');
    expect(after1003, before1003, reason: 'رصيد 1003 مايتأثرش ببيع 1004');
    await cashier.logout();
  });

  test('٤) تقرير لكل فرع + التطبيق بيعرض مخزون الفرعين', timeout: const Timeout(Duration(minutes: 3)), () async {
    final today = DateTime.now();
    final from = '${today.year}-${today.month.toString().padLeft(2, '0')}-01';
    final to = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final all = await api.raw('GET', '/api/reports?from=$from&to=$to');
    Map<String, dynamic> branch(int id) => {};
    branch(1003);
    // فلترة بالفرع لو مدعومة
    Map<String, dynamic>? b1;
    try {
      b1 = await api.raw('GET', '/api/reports?from=$from&to=$to&branch_id=1003');
    } catch (_) {}
    Map<String, dynamic>? b2;
    try {
      b2 = await api.raw('GET', '/api/reports?from=$from&to=$to&branch_id=1004');
    } catch (_) {}
    final allCount = (all['summary']?['n'] as num?)?.toInt() ?? 0;
    final b1Count = (b1?['summary']?['n'] as num?)?.toInt() ?? -1;
    final b2Count = (b2?['summary']?['n'] as num?)?.toInt() ?? -1;
    // ignore: avoid_print
    print('REPORTS: all=$allCount branch1003=$b1Count branch1004=$b2Count '
        'totals: all=${all['summary']?['total']} b1003=${b1?['summary']?['total']} b1004=${b2?['summary']?['total']}');
    expect(b1Count, greaterThan(0), reason: 'تقرير الفرع 1003 لازم يرجع فواتير');
    expect(b2Count, greaterThan(0), reason: 'تقرير الفرع 1004 لازم يرجع فاتورة الكاشير');
    expect(b1Count + b2Count, allCount, reason: 'مجموع الفرعين = تقرير كل الفروع');

    await CatalogSync(api: api, db: db).pullAll();
    final repo = ProductRepository(db: db);
    final rows = await repo.list();
    // ignore: avoid_print
    print('LOCAL LIST: ${rows.length} صنف — أول واحد: ${rows.isEmpty ? "-" : rows.first.product.name}');
    expect(rows, isNotEmpty);
  });
}
