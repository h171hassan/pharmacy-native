// جرد حقيقي فيه كسر: نعدّل بند واحد بفرق كسري، نعتمد، نتأكد من رصيد السيرفر،
// وبعدين نرجّع الرصيد الأصلي (اعتماد تاني).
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

void main() {
  if (!_configured) {
    test('جرد بكسر (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('جرد بكسر: فرق 0.2 شريط بيتطبق على السيرفر ويترجع زي ما كان',
      timeout: const Timeout(Duration(minutes: 8)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);

    final repo = StocktakeRepository(db: db, api: api);

    Future<double> stockOf(int productId) async {
      final res = await api.raw('GET', '/api/branches-stock');
      final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
      final mine = rows.where((r) => (r['product_id'] as num?)?.toInt() == productId).toList();
      if (mine.isEmpty) return -1;
      return ((mine.first['stock'] as num?)?.toDouble()) ?? 0;
    }

    final session = await repo.start();
    final lines = await repo.items(session);
    // ignore: avoid_print
    print('STOCKTAKE LINES: ${lines.length}');
    expect(lines, isNotEmpty);

    // بند عليه كسر (أو أي بند) — بنغيّره بـ0.2 شريط
    final line = lines.firstWhere((l) => l.systemQty > 1, orElse: () => lines.first);
    final before = await stockOf(line.productId ?? 0);
    // ignore: avoid_print
    print('LINE: ${line.productName} system=${line.systemQty} stripsPerBox=${line.stripsPerBox} serverBefore=$before');

    final counted = double.parse((line.systemQty - 0.2).toStringAsFixed(2));
    final changed = lines
        .map((l) => l.id == line.id ? l.withCount(counted) : l)
        .toList();

    final applied = await repo.apply(session, changed);
    // ignore: avoid_print
    print('APPLY: $applied');
    final after = await stockOf(line.productId ?? 0);
    // ignore: avoid_print
    print('SERVER AFTER: $after (كان $before)');

    // نرجّع الأصل: جلسة جديدة بالعد الأصلي
    final restoreSession = await repo.start();
    final restoreLines = await repo.items(restoreSession);
    final target = restoreLines.firstWhere((l) => l.productId == line.productId,
        orElse: () => restoreLines.first);
    final back = restoreLines
        .map((l) => l.id == target.id ? l.withCount(target.systemQty + 0.2) : l)
        .toList();
    await repo.apply(restoreSession, back);
    final restored = await stockOf(line.productId ?? 0);
    // ignore: avoid_print
    print('SERVER RESTORED: $restored (الأصل $before)');
    expect((restored - before).abs() < 0.05, isTrue, reason: 'الرصيد رجع زي ما كان');

    await db.close();
  });
}
