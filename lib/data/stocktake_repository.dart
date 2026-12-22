import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'auto_sync.dart';
import 'local_db.dart';

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

String _str(dynamic v) => v == null ? '' : v.toString();

/// بند جرد: صنف/تشغيلة مع كمية النظام والكمية اللي اتعدت فعليًا.
class StocktakeLine {
  const StocktakeLine({
    required this.id,
    required this.productName,
    required this.batchNo,
    required this.expiryDate,
    required this.systemQty,
    this.countedQty,
  });

  final int id;
  final String productName;
  final String batchNo;
  final String expiryDate;
  final double systemQty;
  final double? countedQty;

  double get counted => countedQty ?? systemQty;
  double get difference => counted - systemQty;
  bool get changed => (difference).abs() > 0.0001;

  StocktakeLine withCount(double? value) => StocktakeLine(
        id: id,
        productName: productName,
        batchNo: batchNo,
        expiryDate: expiryDate,
        systemQty: systemQty,
        countedQty: value,
      );

  factory StocktakeLine.fromJson(Map<String, dynamic> j) => StocktakeLine(
        id: _num(j['id']).toInt(),
        productName: _str(j['product_name']),
        batchNo: _str(j['batch_no']),
        expiryDate: _str(j['expiry_date']),
        systemQty: _num(j['system_qty']),
        countedQty: j['counted_qty'] == null ? null : _num(j['counted_qty']),
      );
}

/// الجرد: بيبدأ جلسة على السيرفر، بيجيب بنودها، بيحفظ العد محليًا (عشان لو
/// النت قطع مايضيعش)، وبعدين بيعتمد الجرد ويسوّي المخزون.
class StocktakeRepository {
  StocktakeRepository({this.db, this.api});

  Database? db;
  ApiClient? api;

  Future<Database> _database() async {
    final existing = db ?? await LocalDb.instance();
    if (existing == null) throw StateError('قاعدة البيانات المحلية مش متاحة');
    db = existing;
    return existing;
  }

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  /// بيبدأ جلسة جرد جديدة على السيرفر وبيرجّع رقمها.
  Future<int> start() async {
    final api = await _client();
    final res = await api.raw('POST', '/api/stocktake/start', body: const {});
    final id = _num(res['id']).toInt();
    if (id == 0) throw StateError('السيرفر مرجّعش رقم جلسة الجرد');
    return id;
  }

  Future<List<StocktakeLine>> items(int sessionId) async {
    final api = await _client();
    final res = await api.raw('GET', '/api/stocktake/items?id=$sessionId');
    final rows = (res['rows'] as List?) ?? const [];
    final lines = rows
        .whereType<Map>()
        .map((r) => StocktakeLine.fromJson(Map<String, dynamic>.from(r)))
        .toList();
    final saved = await savedCounts(sessionId);
    return lines.map((l) => saved.containsKey(l.id) ? l.withCount(saved[l.id]) : l).toList();
  }

  /// بيحفظ العد محليًا — من غير أي نداء للسيرفر.
  Future<void> saveCounts(int sessionId, List<StocktakeLine> lines) async {
    final db = await _database();
    final batch = db.batch();
    for (final line in lines.where((l) => l.countedQty != null)) {
      batch.insert(
        'stocktake_drafts',
        {
          'session_id': sessionId,
          'line_id': line.id,
          'product_name': line.productName,
          'batch_no': line.batchNo,
          'system_qty': line.systemQty,
          'counted_qty': line.counted,
          'saved_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<Map<int, double>> savedCounts(int sessionId) async {
    final db = await _database();
    final rows = await db.query('stocktake_drafts', where: 'session_id = ?', whereArgs: [sessionId]);
    return {
      for (final r in rows) _num(r['line_id']).toInt(): _num(r['counted_qty']),
    };
  }

  /// اعتماد الجرد: بيبعت العد للسيرفر ويسوّي المخزون، وبعد النجاح بيمسح المسودة.
  ///
  /// لو الشبكة قطعت وقت الاعتماد، العد بيفضل محفوظ كمسودة وبيتحفظ في الطابور
  /// وبينعاد تلقائيًا أول ما النت يرجع — بنفس جلسة الجرد اللي اتفتحت أونلاين.
  Future<bool> apply(int sessionId, List<StocktakeLine> lines) async {
    final api = await _client();
    // اعتماد الجرد على السيرفر بطيء (مقيس: ١١٩ بند بياخد من ٦٠ لـ١٢٠ ثانية)،
    // فبنستنى لحد ٣ دقايق بدل ٢٥ ثانية — وإلا الشاشة تقول «تعذر الاتصال»
    // والمخزون يكون اتسوّى فعلًا على السيرفر.
    final body = {
      'id': sessionId,
      'items': lines.map((l) => {'id': l.id, 'counted_qty': l.counted}).toList(),
    };
    try {
      await api.raw('POST', '/api/stocktake/apply', body: body, timeout: const Duration(minutes: 3));
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      final db = await _database();
      await db.insert('outbox', {
        'entity': 'stocktake_apply',
        'op': 'create',
        'local_id': sessionId,
        'payload': jsonEncode(body),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      AutoSync.instance.kick();
      return false;
    }
    final db = await _database();
    await db.delete('stocktake_drafts', where: 'session_id = ?', whereArgs: [sessionId]);
    return true;
  }

  Future<int> draftCount(int sessionId) async {
    final db = await _database();
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM stocktake_drafts WHERE session_id = ?', [sessionId]);
    return _num(rows.first['c']).toInt();
  }
}
