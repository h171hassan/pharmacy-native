import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';
import 'report_models.dart';
import '../app/i18n.dart';

/// تقارير المبيعات والأرباح. الحساب على السيرفر، والتطبيق بيحتفظ بآخر نسخة
/// عشان لو النت قطع يشوف آخر تقرير مع وقت تحديثه.
class ReportRepository {
  ReportRepository({this.db, this.api});

  Database? db;
  ApiClient? api;

  Future<Database> _database() async {
    final existing = db ?? await LocalDb.instance();
    if (existing == null) throw StateError(tr('قاعدة البيانات المحلية مش متاحة'));
    db = existing;
    return existing;
  }

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  /// صافي الربح من دفتر الأستاذ (`/api/accounting/pnl`) — مصدر واحد للربح.
  /// التطبيق مابيحسبش صافي ربح تاني بنفسه.
  ///
  /// الرد فيه `branch_id` صريح (null = كل الفروع، والـID = فرع)، فبنقارنه
  /// بالفرع المطلوب بدل ما نستنتج الفلتر من تساوي المبالغ — فرع ممكن رقمه
  /// يساوي الإجمالي طبيعي.
  Future<({double? net, String? error, bool? branchFiltered})> ledgerNet({
    required String from,
    required String to,
    int? branchId,
  }) async {
    final query = branchId == null ? '' : '&branch_id=$branchId';
    final res = await _pnl('/api/accounting/pnl?from=$from&to=$to$query');
    bool? filtered;
    if (branchId != null) {
      // الحقل راجع في الرد؟ بنقارن. مش راجع خالص؟ null = مش قادر أحدد.
      if (res.branchSeen) filtered = res.branchId == branchId;
    }
    return (net: res.net, error: res.error, branchFiltered: filtered);
  }

  Future<({double? net, String? error, int? branchId, bool branchSeen})> _pnl(String path) async {
    try {
      final client = await _client();
      final res = await client.raw('GET', path);
      final raw = res['net_profit'] ?? res['net'];
      final value = raw is num ? raw.toDouble() : double.tryParse('${raw ?? ''}'.trim());
      final branchSeen = res.containsKey('branch_id');
      final branchRaw = res['branch_id'];
      final branchId = branchRaw is num
          ? branchRaw.toInt()
          : int.tryParse('${branchRaw ?? ''}'.trim());
      return (net: value, error: null, branchId: branchId, branchSeen: branchSeen);
    } catch (e) {
      return (net: null, error: '$e', branchId: null, branchSeen: false);
    }
  }

  /// بيجيب تقرير من السيرفر ويحفظ نسخة محلية. لو النت قطع بيرمي الخطأ،
  /// والشاشة بتستخدم [cached] عشان تعرض آخر تقرير.
  Future<ReportData> fetch({required String from, required String to, int? branchId}) async {
    final api = await _client();
    final branchQuery = branchId == null ? '' : '&branch_id=$branchId';
    final res = await api.raw('GET', '/api/reports?from=$from&to=$to$branchQuery');
    final now = DateTime.now();
    final data = ReportData.fromJson(res, from: from, to: to, fetchedAt: now);
    final db = await _database();
    await db.insert(
      'report_cache',
      {'key': '$from..$to..${branchId ?? 0}', 'payload': jsonEncode(data.toJson()), 'fetched_at': now.toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return data;
  }

  Future<ReportData?> cached({required String from, required String to, int? branchId}) async {
    final db = await _database();
    final rows = await db.query('report_cache',
        where: 'key = ?', whereArgs: ['$from..$to..${branchId ?? 0}'], limit: 1);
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
