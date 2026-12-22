import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';
import 'report_models.dart';

/// تقارير المبيعات والأرباح. الحساب على السيرفر، والتطبيق بيحتفظ بآخر نسخة
/// عشان لو النت قطع يشوف آخر تقرير مع وقت تحديثه.
class ReportRepository {
  ReportRepository({Database? db, ApiClient? api}) : _db = db, _api = api;

  Database? _db;
  ApiClient? _api;

  Future<Database> _database() async {
    final db = _db ?? await LocalDb.instance();
    if (db == null) throw StateError('قاعدة البيانات المحلية مش متاحة');
    _db = db;
    return db;
  }

  Future<ApiClient> _client() async {
    final api = _api ?? await ApiClient.fromSettings();
    _api = api;
    return api;
  }

  /// بيجيب تقرير من السيرفر ويحفظ نسخة محلية. لو النت قطع بيرمي الخطأ،
  /// والشاشة بتستخدم [cached] عشان تعرض آخر تقرير.
  Future<ReportData> fetch({required String from, required String to}) async {
    final api = await _client();
    final res = await api.raw('GET', '/api/reports?from=$from&to=$to');
    final now = DateTime.now();
    final data = ReportData.fromJson(res, from: from, to: to, fetchedAt: now);
    final db = await _database();
    await db.insert(
      'report_cache',
      {'key': '$from..$to', 'payload': jsonEncode(data.toJson()), 'fetched_at': now.toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return data;
  }

  Future<ReportData?> cached({required String from, required String to}) async {
    final db = await _database();
    final rows = await db.query('report_cache', where: 'key = ?', whereArgs: ['$from..$to'], limit: 1);
    if (rows.isEmpty) return null;
    try {
      final payload = jsonDecode(rows.first['payload'] as String) as Map<String, dynamic>;
      final at = DateTime.tryParse((rows.first['fetched_at'] ?? '').toString());
      return ReportData.fromJson(payload, from: from, to: to, fetchedAt: at);
    } catch (_) {
      return null;
    }
  }
}
