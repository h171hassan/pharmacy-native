// تكامل حقيقي للمرحلة ٩: التقارير والجرد على test-pharmacy.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/report_repository.dart';
import 'package:pharmacy_native/data/stocktake_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('تكامل التقارير (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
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

  test('1) تقرير الشهر بييجي بأرقام حقيقية وبيتحفظ أوفلاين', () async {
    final repo = ReportRepository(db: db, api: api);
    final data = await repo.fetch(from: '2026-12-01', to: '2026-12-22');
    // ignore: avoid_print
    print('REPORT: invoices=${data.summary.invoices} total=${data.summary.total} '
        'profit=${data.grossProfit} cogs=${data.cogs} expenses=${data.expenses} '
        'top=${data.top.length} dead=${data.dead.length} expiry=${data.expiry.length} '
        'movements=${data.movements.length}');
    expect(data.summary.invoices, greaterThan(0));
    expect(data.summary.total, greaterThan(0));
    expect(data.top, isNotEmpty);
    expect(data.top.first.cls, 'A');

    final cached = await repo.cached(from: '2026-12-01', to: '2026-12-22');
    expect(cached, isNotNull);
    expect(cached!.summary.total, data.summary.total);
    // ignore: avoid_print
    print('CACHE: total=${cached.summary.total} net=${cached.net} at=${cached.fetchedAt}');
  });

  test('2) جرد حقيقي: بدء جلسة + عدّ = النظام (مفيش تغيير مخزون) + اعتماد', () async {
    final repo = StocktakeRepository(db: db, api: api);
    final id = await repo.start();
    expect(id, greaterThan(0));

    final lines = await repo.items(id);
    // ignore: avoid_print
    print('STOCKTAKE: session=$id lines=${lines.length} '
        'first=${lines.isEmpty ? "-" : lines.first.productName}/${lines.first.systemQty}');
    expect(lines, isNotEmpty);

    // عدّ مطابق للنظام على كل البنود → تسوية بصفر فرق
    final counted = lines.map((l) => l.withCount(l.systemQty)).toList();
    await repo.saveCounts(id, counted);
    expect(await repo.draftCount(id), counted.length);

    await repo.apply(id, counted);
    expect(await repo.draftCount(id), 0);

    // السيرفر لازم يبقى شايف الجلسة معتمدة
    final res = await api.raw('GET', '/api/stocktake/items?id=$id');
    final rows = (res['rows'] as List?) ?? const [];
    final mismatched = rows.whereType<Map>().where((r) {
      final sys = double.tryParse('${r['system_qty']}') ?? 0;
      final cnt = r['counted_qty'] == null ? null : double.tryParse('${r['counted_qty']}');
      return cnt == null || (cnt - sys).abs() > 0.001;
    }).length;
    // ignore: avoid_print
    print('STOCKTAKE APPLIED: serverRows=${rows.length} mismatched=$mismatched');
    expect(rows, isNotEmpty);
    expect(mismatched, 0);
  });
}
