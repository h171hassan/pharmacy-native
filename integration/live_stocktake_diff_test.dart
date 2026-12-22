// جرد حقيقي بفرق: عدّ تشغيلة بفرق +١ → اعتماد → التأكد إن السيرفر طبّق الفرق
// وإن مخزون التشغيلة زاد، وبعدين إرجاع الرصيد لأصله بجلسة تانية.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/stocktake_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

Future<List<Map>> _items(ApiClient api, int sessionId) async {
  final res = await api.raw('GET', '/api/stocktake/items?id=$sessionId');
  return ((res['rows'] as List?) ?? const []).whereType<Map>().toList();
}

Future<double?> _batchQty(ApiClient api, int batchId) async {
  final res = await api.raw('GET', '/api/batches');
  for (final row in ((res['rows'] as List?) ?? const []).whereType<Map>()) {
    if ('${row['id']}' == '$batchId') {
      return double.tryParse('${row['qty_strips']}') ?? 0;
    }
  }
  return null;
}

void main() {
  if (!_configured) {
    test('جرد بفرق (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('جرد بفرق حقيقي: الفرق يوصل للسيرفر والمخزون يتسوى', timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = StocktakeRepository(db: db, api: api);

    final id = await repo.start();
    final lines = await repo.items(id);
    expect(lines, isNotEmpty);
    // بنجيب صفوف الجلسة من السيرفر عشان نعرف batch_id لكل بند
    final serverRows = await _items(api, id);
    final pick = serverRows.firstWhere((r) => r['batch_id'] != null, orElse: () => const {});
    expect(pick, isNotEmpty, reason: 'لازم يكون فيه بند بتشغيلة');
    final batchId = (pick['batch_id'] as num).toInt();
    final itemId = (pick['id'] as num).toInt();
    final target = lines.firstWhere((l) => l.id == itemId, orElse: () => lines.first);
    final original = target.systemQty;
    final before = await _batchQty(api, batchId);
    // ignore: avoid_print
    print('DIFF START: session=$id batch=$batchId product=${target.productName} system=$original serverBefore=$before');

    final counted = lines
        .map((l) => l.id == itemId ? l.withCount(l.systemQty + 1) : l.withCount(l.systemQty))
        .toList();
    await repo.saveCounts(id, counted);
    await repo.apply(id, counted);

    final after = await _batchQty(api, batchId);
    final rows = await _items(api, id);
    final row = rows.firstWhere((r) => '${r['id']}' == '$itemId', orElse: () => const {});
    final diff = (double.tryParse('${row['counted_qty']}') ?? 0) - (double.tryParse('${row['system_qty']}') ?? 0);
    // ignore: avoid_print
    print('DIFF APPLIED: serverAfter=$after reportedDiff=$diff');
    expect(diff, closeTo(1, 0.001), reason: 'السيرفر لازم يشوف فرق +١');
    expect((after! - (before ?? 0)), closeTo(1, 0.001), reason: 'المخزون لازم يزيد ١');

    // إرجاع الرصيد لأصله بجلسة تانية
    final id2 = await repo.start();
    final lines2 = await repo.items(id2);
    final counted2 = lines2
        .map((l) => l.id == itemId ? l.withCount(l.systemQty - 1) : l.withCount(l.systemQty))
        .toList();
    await repo.saveCounts(id2, counted2);
    await repo.apply(id2, counted2);
    final restored = await _batchQty(api, batchId);
    // ignore: avoid_print
    print('RESTORED: session=$id2 batch=$batchId qty=$restored (كان $before)');
    expect(restored, closeTo(before ?? 0, 0.001), reason: 'الرصيد رجع لأصله');

    await db.close();
  });
}
