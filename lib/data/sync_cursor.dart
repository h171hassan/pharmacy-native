import 'package:sqflite/sqflite.dart';

/// مؤشر السحب التفاضلي: آخر وقت سحب ناجح لكل نوع بيانات + هل السيرفر
/// بيرد بس باللي اتغير بعده.
///
/// التخزين في `app_meta` (نفس مكان إعدادات التطبيق المحلية):
/// - `sync_since_<kind>` = وقت السيرفر (`server_time`) لآخر سحب ناجح.
/// - `sync_supported_<kind>` = '1' السيرفر بيرد تفاضلي، '0' بيرد الكل.
///
/// مفيش مؤشر = أول سحب بعد التثبيت/مسح البيانات → سحب كامل.
class SyncCursor {
  SyncCursor._();

  /// المؤشر مربوط بالصيدلية (`t=<slug>`) عشان تغيير الصيدلية يبدأ سحب كامل.
  static String _scope(String? tenant) => (tenant ?? '').trim();

  static String _sinceKey(String kind, String? tenant) {
    final scope = _scope(tenant);
    return scope.isEmpty ? 'sync_since_$kind' : 'sync_since_$kind@$scope';
  }

  static String _supportedKey(String kind, String? tenant) {
    final scope = _scope(tenant);
    return scope.isEmpty ? 'sync_supported_$kind' : 'sync_supported_$kind@$scope';
  }

  /// وقت آخر سحب ناجح (نص السيرفر) — null يعني سحب كامل.
  static Future<String?> since(Database db, String kind, {String? tenant}) async {
    final supported = await isSupported(db, kind, tenant: tenant);
    if (supported == false) return null;
    final rows = await db.query('app_meta',
        where: 'key = ?', whereArgs: [_sinceKey(kind, tenant)], limit: 1);
    if (rows.isEmpty) return null;
    final value = (rows.first['value'] ?? '').toString().trim();
    return value.isEmpty ? null : value;
  }

  /// هل السيرفر بيرد تفاضلي؟ null = لسه مش عارفين (مفيش محاولة).
  static Future<bool?> isSupported(Database db, String kind, {String? tenant}) async {
    final rows = await db.query('app_meta',
        where: 'key = ?', whereArgs: [_supportedKey(kind, tenant)], limit: 1);
    if (rows.isEmpty) return null;
    return (rows.first['value'] ?? '').toString() == '1';
  }

  /// حفظ وقت السيرفر بعد سحب ناجح.
  static Future<void> save(Database db, String kind, String serverTime, {String? tenant}) async {
    final value = serverTime.trim();
    if (value.isEmpty) return;
    await _put(db, _sinceKey(kind, tenant), value);
    await _put(db, _supportedKey(kind, tenant), '1');
  }

  /// السيرفر رجّع الكل من غير `server_time` → مفيش دعم تفاضلي.
  static Future<void> markUnsupported(Database db, String kind, {String? tenant}) =>
      _put(db, _supportedKey(kind, tenant), '0');

  /// مسح المؤشرات (بيتندّه بعد «مسح البيانات» أو تغيير الصيدلية) عشان
  /// السحب الجاي يبقى كامل.
  static Future<void> clearAll(Database db, {String? tenant}) async {
    for (final kind in kinds) {
      await db.delete('app_meta',
          where: 'key IN (?, ?)',
          whereArgs: [_sinceKey(kind, tenant), _supportedKey(kind, tenant)]);
    }
  }

  /// أنواع البيانات اللي بتتسحب — مفتاح لكل نوع.
  static const List<String> kinds = ['products', 'batches', 'customers', 'suppliers', 'sales', 'returns'];

  /// مسح مؤشر نوع واحد (بدون الباقي).
  static Future<void> clearKind(Database db, String kind, {String? tenant}) async {
    await db.delete('app_meta',
        where: 'key IN (?, ?)', whereArgs: [_sinceKey(kind, tenant), _supportedKey(kind, tenant)]);
  }

  static Future<void> _put(Database db, String key, String value) => db.insert(
        'app_meta',
        {'key': key, 'value': value, 'updated_at': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
}
