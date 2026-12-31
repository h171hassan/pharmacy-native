import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart' show ConflictAlgorithm, Database;

import 'api_client.dart';
import 'local_db.dart';
import 'update_service.dart';

/// كاش/إعدادات محلية مربوطة بإصدار السيرفر.
///
/// لما السيرفر ينشر إصدار أحدث، أي إعداد محفوظ على الجهاز ممكن يبقى من سلوك
/// قديم. عشان كده بنمسح الكاش والإعدادات القديمة (الإعدادات اللي جاية من
/// السيرفر، كاش المستخدمين، كاش الفروع، كاش الشاشات) ونسيب **بيانات المستخدم
/// الحقيقية** زي ما هي: الأصناف، الفواتير، العملاء، التشغيلات، الجلسة،
/// الترخيص، ومؤشرات المزامنة.
class ConfigCache {
  const ConfigCache._();

  /// آخر إصدار سيرفر اتزامنّا معاه (نسخة الإعدادات).
  static const String versionKey = 'config_server_version';

  /// مفاتيح كاش/إعدادات بس — مفيش أي بيانات مستخدم هنا.
  static const List<String> cacheKeys = [
    'settings_cache',
    'users_cache',
    'branch_stock_cache_v2',
    'dash_cache',
    'dashboard_cache',
    'update_dismissed_version',
  ];

  /// بيمسح الكاش لو إصدار السيرفر اتغيّر. بيرجّع true لو حصل مسح.
  ///
  /// [db] للتست؛ في التطبيق بياخد قاعدة البيانات المحلية.
  static Future<bool> resetIfNewVersion(int serverCode, {Database? db}) async {
    if (serverCode <= 0) return false;
    final local = db ?? await LocalDb.instance();
    if (local == null) return false;
    final rows = await local.query('app_meta',
        columns: ['value'], where: 'key = ?', whereArgs: [versionKey], limit: 1);
    final stored = rows.isEmpty ? 0 : (int.tryParse('${rows.first['value']}') ?? 0);
    if (stored == serverCode) return false;
    var cleared = 0;
    for (final key in cacheKeys) {
      cleared += await local.delete('app_meta', where: 'key = ?', whereArgs: [key]);
    }
    // أي كاش تاني مخزّن بمفتاح فيه «cache» (زي كاش التقارير) بيتشال كمان.
    cleared += await local.delete('app_meta', where: "key LIKE '%cache%'");
    await local.insert(
      'app_meta',
      {'key': versionKey, 'value': '$serverCode', 'updated_at': DateTime.now().toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    debugPrint('ConfigCache: نسخة السيرفر $stored → $serverCode، اتمسح $cleared مفتاح كاش');
    return cleared > 0 || stored != serverCode;
  }

  /// بيقرا إصدار السيرفر الحالي ويزامن الكاش معاه. بيرجّع إصدار السيرفر (أو 0).
  static Future<int> syncWithServer(ApiClient api, {String? platform}) async {
    try {
      final res = await api.raw('GET', '/api/app/version');
      final os = platform ?? Platform.operatingSystem;
      final key = os == 'windows' ? 'windows' : 'android';
      final block = res[key] is Map ? Map<String, dynamic>.from(res[key] as Map) : res;
      final code = UpdateService.parseCode('${block['version_code'] ?? block['build'] ?? ''}');
      if (code <= 0) return 0;
      await resetIfNewVersion(code);
      return code;
    } catch (_) {
      // مفيش نت — بنكمل بالكاش الحالي.
      return 0;
    }
  }
}
