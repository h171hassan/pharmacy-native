// اختبار العطل الحقيقي: الشبكة مقطوعة → كل عملية تتسجل محليًا وتستنى،
// ولما ترجع بتتزامن مرة واحدة من غير أي تكرار.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/absence_repository.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/net_status.dart';
import 'package:pharmacy_native/data/party_models.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

/// عنوان مقفول: كل طلب بيرجع فشل اتصال زي النت المقطوع بالظبط.
const _deadBase = 'http://127.0.0.1:9';

double _num(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

void main() {
  if (!_configured) {
    test('أوفلاين (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('قطع الشبكة: بيع + عميل + غياب بيتسجلوا محليًا وبيتزامنوا مرة واحدة',
      timeout: const Timeout(Duration(minutes: 5)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);

    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    await CatalogSync(api: api, db: db).pullAll();
    NetStatus.instance.reset();

    final boot = await api.bootstrap();
    final settings = (boot['settings'] as Map?)?.cast<String, dynamic>() ?? const {};
    final offers = ((boot['offers'] as List?) ?? const [])
        .whereType<Map>()
        .map((o) => Offer.fromApi(Map<String, dynamic>.from(o)))
        .toList();
    final products = ((boot['products'] as List?) ?? const [])
        .whereType<Map>()
        .map((p) => Product.fromApi(Map<String, dynamic>.from(p)))
        .toList();

    final sellable = products.where((p) => p.stripPrice > 0).toList();
    final p = sellable.first;
    final local = await db.query('products', where: 'server_id = ?', whereArgs: [p.serverId], limit: 1);
    final localId = (local.first['id'] as num).toInt();

    // ===== الشبكة قطعت =====
    final dead = ApiClient(baseUrl: _deadBase, tenantSlug: _tenant, deviceId: _device);
    final suffix = DateTime.now().millisecondsSinceEpoch % 100000;

    // 1) غياب (كان بيروح للسيرفر على طول — بقى محلي + طابور)
    final absences = AbsenceRepository(api: dead, db: db);
    await absences.create(
      userId: 1007,
      fromDate: '2026-12-01',
      toDate: '2026-12-01',
      kind: AbsenceKind.absent,
      paid: false,
      note: 'غياب أوفلاين $suffix',
      userName: 'مستخدم تطوير',
    );
    final localAbsences = await absences.list(refresh: false);
    // ignore: avoid_print
    print('ABSENCE LOCAL: ${localAbsences.length} pending=${localAbsences.where((a) => a.pending).length}');
    expect(localAbsences.where((a) => a.pending).length, greaterThanOrEqualTo(1));

    // 2) عميل جديد
    final parties = PartyRepository(db: db);
    final customerId = await parties.saveCustomer(
        Customer(name: 'عميل أوفلاين $suffix', phone: '0101$suffix', address: '', notes: 'أوفلاين'));
    expect(customerId, greaterThan(0));

    // 3) بيع
    final cart = Cart(lines: [
      CartLine(
        productId: localId,
        name: p.name,
        unitPrice: p.stripPrice,
        qty: 2,
        unit: SellUnit.strip,
        unitsPerBox: p.unitsPerBox,
        unitsPerStrip: p.unitsPerStrip,
        category: p.category,
      ),
    ]);
    final totals = computeTotals(
      [PricingLine(productId: localId, category: p.category, unitPrice: p.stripPrice, qty: 2)],
      offers: offers,
      taxRate: _num(settings['tax_rate']),
      taxIncluded: '${settings['tax_included']}' == '1',
      roundingStep: _num(settings['price_rounding']),
    );
    final sale = await SaleRepository(db: db).createSale(
      cart,
      paymentMethod: 'cash',
      paid: totals.total,
      userName: 'اختبار التطبيق',
      branchId: 1003,
      totalOverride: totals.total,
      customerId: customerId,
    );
    expect(sale.saleId, greaterThan(0));

    final pendingRows = await db.rawQuery("SELECT COUNT(*) AS c FROM outbox WHERE status = 'pending'");
    final pendingBefore = (pendingRows.first['c'] as num?)?.toInt() ?? 0;
    // ignore: avoid_print
    print('PENDING BEFORE SYNC: $pendingBefore');
    expect(pendingBefore, greaterThanOrEqualTo(3));
    // أي محاولة اتصال فاشلة لازم تعرّف التطبيق إن النت مقطوع.
    try {
      await dead.raw('GET', '/api/sales');
    } catch (_) {}
    expect(NetStatus.instance.online, isFalse, reason: 'الطلبات الفاشلة لازم تعرف إن النت مقطوع');

    // ===== الشبكة رجعت =====
    final engine = SyncEngine(api: api, db: db);
    final first = await engine.push();
    // ignore: avoid_print
    print('PUSH #1: pushed=${first.pushed} failed=${first.failed} conflicts=${first.conflicts} pending=${first.pending}');
    if (first.failed > 0) {
      for (final row in await db.query('outbox', where: "status <> 'done'")) {
        // ignore: avoid_print
        print('  LEFT ${row['entity']}/${row['status']} err=${row['last_error'] ?? ''}');
      }
    }
    expect(first.failed, 0, reason: 'كل العمليات لازم تتزامن');
    expect(first.pending, 0, reason: 'الطابور لازم يفضى');

    final second = await engine.push();
    // ignore: avoid_print
    print('PUSH #2: pushed=${second.pushed} failed=${second.failed}');
    expect(second.pushed, 0, reason: 'مفيش تكرار — مفيش حاجة اتبعتت تاني');

    // ===== تأكيد على السيرفر =====
    final absRes = await api.raw('GET', '/api/absences');
    final absRows = ((absRes['rows'] as List?) ?? const []).whereType<Map>();
    final foundAbsence = absRows.where((r) => '${r['note']}'.contains('$suffix')).length;
    expect(foundAbsence, 1, reason: 'الغياب لازم يكون على السيرفر مرة واحدة');

    final custRes = await api.raw('GET', '/api/customers');
    final custRows = ((custRes['rows'] as List?) ?? const []).whereType<Map>();
    final foundCustomer = custRows.where((r) => '${r['phone']}' == '0101$suffix').length;
    expect(foundCustomer, 1, reason: 'العميل لازم يكون على السيرفر مرة واحدة');

    final saleRow = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
    final serverId = (saleRow['server_id'] as num?)?.toInt();
    expect(serverId, isNotNull, reason: 'الفاتورة لازم تاخد رقم من السيرفر');
    final saleRes = await api.raw('GET', '/api/sales/$serverId');
    final sv = (saleRes['sale'] as Map?)?.cast<String, dynamic>() ?? saleRes;
    // ignore: avoid_print
    print('SERVER SALE: code=${sv['code']} total=${sv['total']} app=${totals.total}');
    expect(_num(sv['total']), closeTo(totals.total, 0.02));

    await db.close();
  });
}
