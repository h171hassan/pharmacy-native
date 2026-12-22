import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// قاعدة البيانات المحلية (SQLite) — بتتفتح أول مرة التطبيق يشتغل.
///
/// المرحلة الأولى بتستخدمها لتسجيل التفعيل والجلسة؛ جداول الأصناف والفواتير
/// بتتضاف في المراحل الجاية على نفس القاعدة.
class LocalDb {
  static Database? _db;
  static bool _tried = false;

  static Future<Database?> instance() async {
    if (_db != null) return _db;
    if (_tried) return null;
    _tried = true;
    try {
      final path = '${await getDatabasesPath()}/pharmacy_native.db';
      _db = await openDatabase(
        path,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE app_meta (
              key TEXT PRIMARY KEY,
              value TEXT,
              updated_at TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE license_state (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              client_name TEXT,
              plan TEXT,
              expires_at TEXT,
              effective_status TEXT,
              device_name TEXT,
              tenant_slug TEXT,
              raw_json TEXT,
              saved_at TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE session_log (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              user_email TEXT,
              user_name TEXT,
              role TEXT,
              saved_at TEXT
            )
          ''');
        },
      );
      return _db;
    } catch (_) {
      // لو القاعدة مش متاحة (مثلًا نسخة الويب) التطبيق يكمل من غيرها.
      _db = null;
      return null;
    }
  }

  static Future<void> saveLicense(
    LicenseStatus status, {
    String deviceName = '',
    String tenantSlug = '',
  }) async {
    final db = await instance();
    if (db == null) return;
    try {
      await db.insert('license_state', {
        'client_name': status.clientName,
        'plan': status.plan,
        'expires_at': status.expiresAt,
        'effective_status': status.effectiveStatus,
        'device_name': deviceName,
        'tenant_slug': tenantSlug,
        'raw_json': status.raw.toString(),
        'saved_at': DateTime.now().toIso8601String(),
      });
      await _put(db, 'last_license_check', DateTime.now().toIso8601String());
    } catch (_) {}
  }

  static Future<void> logSession(SessionUser user) async {
    final db = await instance();
    if (db == null) return;
    try {
      await db.insert('session_log', {
        'user_email': user.email,
        'user_name': user.name,
        'role': user.role,
        'saved_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  static Future<String?> get(String key) async {
    final db = await instance();
    if (db == null) return null;
    try {
      final rows = await db.query('app_meta', where: 'key = ?', whereArgs: [key], limit: 1);
      return rows.isEmpty ? null : rows.first['value'] as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _put(Database db, String key, String value) async {
    await db.insert('app_meta', {
      'key': key,
      'value': value,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}
