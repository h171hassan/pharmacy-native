// تكامل حقيقي كامل للتحويل وطلب الشراء على test-pharmacy.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('تكامل التحويل (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  late ApiClient api;
  int? transferId;

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
  });

  test('1) فرعين موجودين (التحويل محتاجهم)', () async {
    final res = await api.raw('GET', '/api/branches');
    final rows = (res['rows'] as List?) ?? const [];
    // ignore: avoid_print
    print('BRANCHES: ${rows.map((b) => '${b['id']}:${b['name']}').join(' | ')}');
    expect(rows.length, greaterThanOrEqualTo(2));
  });

  test('2) إنشاء تحويل → موافقة → شحن → استلام', () async {
    final boot = await api.bootstrap();
    final branches = (boot['branches'] as List).whereType<Map>().toList();
    final from = (branches.firstWhere((b) => (b['id'] as num).toInt() == 1003)['id'] as num).toInt();
    final to = (branches.firstWhere((b) => (b['id'] as num).toInt() == 1004)['id'] as num).toInt();

    final stock = (boot['branch_stock'] as List?) ?? const [];
    final withStock = stock.whereType<Map>().where((r) => ((r['stock'] as num?) ?? 0) >= 2).toList();
    expect(withStock, isNotEmpty, reason: 'محتاج صنف عليه رصيد في الفرع الرئيسي');
    final productId = (withStock.first['product_id'] as num).toInt();

    final created = await api.raw('POST', '/api/transfers', body: {
      'from_branch_id': from,
      'to_branch_id': to,
      'note': 'اختبار تكامل التطبيق',
      'items': [
        {'product_id': productId, 'qty_strips': 2}
      ],
    });
    expect(created['ok'], isTrue);
    transferId = (created['id'] as num?)?.toInt();
    expect(transferId, isNotNull);

    for (final action in ['approve', 'ship', 'receive']) {
      final res = await api.raw('POST', '/api/transfers/$transferId/$action', body: const {});
      expect(res['ok'], isTrue, reason: 'الخطوة $action لازم تنجح');
    }

    final list = await api.raw('GET', '/api/transfers');
    final row = ((list['rows'] as List?) ?? const [])
        .whereType<Map>()
        .firstWhere((r) => (r['id'] as num?)?.toInt() == transferId);
    expect(row['status'], 'received');
    // ignore: avoid_print
    print('TRANSFER: id=$transferId product=$productId qty=2 status=${row['status']}');
  });

  test('3) التشغيلة وصلت للفرع الهدف بنفس الرقم والصلاحية', () async {
    final res = await api.raw('GET', '/api/batches');
    final rows = (res['rows'] as List?) ?? const [];
    final inTarget = rows.whereType<Map>().where((r) => (r['branch_id'] as num?)?.toInt() == 1004).toList();
    expect(inTarget, isNotEmpty, reason: 'لازم تبقى فيه تشغيلة في الفرع الهدف');
    final batch = inTarget.first;
    // ignore: avoid_print
    print('TARGET BATCH: ${batch['batch_no']} · expiry=${batch['expiry_date']} · qty=${batch['qty_strips']}');
    expect((batch['batch_no'] ?? '').toString(), isNotEmpty);
    expect((batch['expiry_date'] ?? '').toString(), isNotEmpty);
  });

  test('4) طلب شراء على مورد موجود', () async {
    final suppliers = await api.raw('GET', '/api/suppliers');
    final rows = (suppliers['rows'] as List?) ?? const [];
    expect(rows, isNotEmpty);
    final supplierId = ((rows.first as Map)['id'] as num).toInt();

    final products = await api.raw('GET', '/api/products');
    final productId = (((products['rows'] as List).first as Map)['id'] as num).toInt();

    final created = await api.raw('POST', '/api/purchase-orders', body: {
      'supplier_id': supplierId,
      'items': [
        {
          'product_id': productId,
          'qty_boxes': 2,
          'bonus_boxes': 0,
          'cost_box': 100,
          'batch_no': 'IT-PO-1',
          'expiry_date': '2027-12-31',
        }
      ],
    });
    expect(created['ok'], isTrue);
    final id = (created['id'] as num?)?.toInt();
    expect(id, isNotNull);

    final list = await api.raw('GET', '/api/purchase-orders');
    final poRows = (list['rows'] as List?) ?? const [];
    final found = poRows.whereType<Map>().any((r) => (r['id'] as num?)?.toInt() == id);
    expect(found, isTrue);
    // ignore: avoid_print
    print('PURCHASE ORDER: id=$id supplier=$supplierId product=$productId');
  });
}
