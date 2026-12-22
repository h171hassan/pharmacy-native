// تجربة نظيفة: قاعدة فاضية → سحب → مقارنة الأعداد مع السيرفر.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/insurance_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

Future<int> _serverCount(ApiClient api, String path) async {
  final res = await api.raw('GET', path);
  return ((res['rows'] as List?) ?? const []).whereType<Map>().length;
}

void main() {
  if (!_configured) {
    test('تجربة نظيفة (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('تثبيت من الصفر: كل حاجة على السيرفر بتظهر في التطبيق', timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);

    // قاعدة فاضية تمامًا قبل السحب
    for (final table in ['products', 'batches', 'customers', 'suppliers', 'offers', 'branch_prices', 'sales', 'outbox']) {
      expect(await db.query(table), isEmpty, reason: '$table لازم تبقى فاضية في البداية');
    }

    final pull = await CatalogSync(api: api, db: db).pullAll();
    final insuranceError = await InsuranceRepository(db: db, api: api).pullAll();

    final local = {
      'products': (await db.query('products')).length,
      'batches': (await db.query('batches')).length,
      'customers': (await db.query('customers')).length,
      'suppliers': (await db.query('suppliers')).length,
      'offers': (await db.query('offers')).length,
      'branch_prices': (await db.query('branch_prices')).length,
      'insurance_companies': (await db.query('insurance_companies')).length,
      'claims': (await db.query('claims')).length,
      'chronic_meds': (await db.query('chronic_meds')).length,
      'controlled_log': (await db.query('controlled_log')).length,
    };
    final server = {
      'products': await _serverCount(api, '/api/products'),
      'batches': await _serverCount(api, '/api/batches'),
      'customers': await _serverCount(api, '/api/customers'),
      'suppliers': await _serverCount(api, '/api/suppliers'),
      'offers': await _serverCount(api, '/api/offers'),
      'claims': await _serverCount(api, '/api/claims'),
      'chronic_meds': await _serverCount(api, '/api/chronic_meds'),
      'controlled_log': await _serverCount(api, '/api/controlled'),
    };
    final boot = await api.bootstrap();
    server['branch_prices'] = ((boot['branch_prices'] as List?) ?? const []).length;

    // ignore: avoid_print
    print('CLEAN INSTALL: pull=$pull insuranceError=$insuranceError');
    for (final key in server.keys) {
      // ignore: avoid_print
      print('  $key: app=${local[key]} server=${server[key]}');
    }

    expect(pull.error, isNull);
    expect(local['products'], server['products'], reason: 'كل أصناف السيرفر لازم تنزل');
    expect(local['batches'], server['batches'], reason: 'كل التشغيلات لازم تنزل');
    expect(local['customers'], server['customers']);
    expect(local['suppliers'], server['suppliers']);
    expect(local['offers'], server['offers']);
    expect(local['branch_prices'], server['branch_prices']);
    expect(local['claims'], server['claims']);
    expect(local['chronic_meds'], server['chronic_meds']);

    // الشاشات بتعرض البيانات
    final productRows = await ProductRepository(db: db).list();
    final partyRepo = PartyRepository(db: db);
    final customers = await partyRepo.customers();
    final suppliers = await partyRepo.suppliers();
    // ignore: avoid_print
    print('SCREENS: أصناف=${productRows.length} عملاء=${customers.length} موردين=${suppliers.length}');

    final sales = await api.raw('GET', '/api/sales');
    final saleRows = ((sales['rows'] as List?) ?? const []).whereType<Map>().toList();
    final testInvoices = saleRows.where((s) => '${s['code']}'.startsWith('TESTPHARMA-')).length;
    // ignore: avoid_print
    print('INVOICES: إجمالي=${saleRows.length} فواتير اختبار TESTPHARMA=$testInvoices');
    expect(testInvoices, greaterThan(0), reason: 'فواتير الاختبار لازم تظهر على السيرفر');

    await db.close();
  });
}
