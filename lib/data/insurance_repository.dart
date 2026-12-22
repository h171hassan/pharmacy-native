import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'insurance_models.dart';
import 'local_db.dart';

/// مستودع التأمين والمزمنة والمراقبة — سحب من السيرفر + أوامر أوفلاين-فرست.
class InsuranceRepository {
  InsuranceRepository({Database? db, ApiClient? api}) : _injected = db, api = api;

  final Database? _injected;
  final ApiClient? api;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  /// سحب الشركات والمطالبات والمزمنة وسجل المراقبة.
  Future<String?> pullAll() async {
    final db = await _db;
    if (db == null || api == null) return 'المستودع مش جاهز';
    try {
      // شركات التأمين بتيجي من bootstrap (مسار /api/insurance مش موجود).
      final boot = await api!.bootstrap();
      await _upsertCompanies(db, (boot['insurance'] as List?) ?? const []);
      final claims = await api!.raw('GET', '/api/claims');
      await _upsertClaims(db, (claims['rows'] as List?) ?? const []);
      final chronic = await api!.raw('GET', '/api/chronic_meds');
      await _upsertChronic(db, (chronic['rows'] as List?) ?? const []);
      final controlled = await api!.raw('GET', '/api/controlled');
      await _upsertControlled(db, (controlled['rows'] as List?) ?? const []);
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<void> _upsertCompanies(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final c = InsuranceCompany.fromApi(raw.cast<String, dynamic>());
      if (c.serverId == null) continue;
      final existing = await db.query('insurance_companies', where: 'server_id = ?', whereArgs: [c.serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('insurance_companies', c.toDb());
      } else {
        await db.update('insurance_companies', c.toDb(), where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _upsertClaims(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final claim = Claim.fromApi(raw.cast<String, dynamic>());
      if (claim.serverId == null) continue;
      final existing = await db.query('claims', where: 'server_id = ?', whereArgs: [claim.serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('claims', claim.toDb());
      } else {
        final localId = existing.first['id'];
        final pending = await db.query('outbox',
            where: "entity = 'claim_settle' AND local_id = ? AND status = 'pending'", whereArgs: [localId], limit: 1);
        if (pending.isNotEmpty) continue;
        await db.update('claims', claim.toDb(), where: 'id = ?', whereArgs: [localId]);
      }
    }
  }

  Future<void> _upsertChronic(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final med = ChronicMed.fromApi(raw.cast<String, dynamic>());
      if (med.serverId == null) continue;
      final existing = await db.query('chronic_meds', where: 'server_id = ?', whereArgs: [med.serverId], limit: 1);
      if (existing.isEmpty) {
        await db.insert('chronic_meds', med.toDb());
      } else {
        await db.update('chronic_meds', med.toDb(), where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _upsertControlled(Database db, List<dynamic> rows) async {
    for (final raw in rows) {
      if (raw is! Map) continue;
      final entry = ControlledEntry.fromApi(raw.cast<String, dynamic>());
      if (entry.serverId == null) continue;
      final existing = await db.query('controlled_log', where: 'server_id = ?', whereArgs: [entry.serverId], limit: 1);
      if (existing.isEmpty) await db.insert('controlled_log', entry.toDb());
    }
  }

  Future<List<InsuranceCompany>> companies() async {
    final db = await _db;
    if (db == null) return const [];
    final rows = await db.query('insurance_companies', orderBy: 'name');
    return rows.map(InsuranceCompany.fromDb).toList();
  }

  Future<List<Claim>> claims({String status = ''}) async {
    final db = await _db;
    if (db == null) return const [];
    final rows = status.isEmpty
        ? await db.query('claims', orderBy: 'created_at DESC')
        : await db.query('claims', where: 'status = ?', whereArgs: [status], orderBy: 'created_at DESC');
    return rows.map(Claim.fromDb).toList();
  }

  Future<List<ChronicMed>> chronicMeds({bool dueOnly = false}) async {
    final db = await _db;
    if (db == null) return const [];
    final rows = await db.query('chronic_meds', where: 'active = 1', orderBy: 'next_refill ASC');
    final list = rows.map(ChronicMed.fromDb).toList();
    return dueOnly ? list.where((m) => m.isDue()).toList() : list;
  }

  Future<List<ControlledEntry>> controlledLog() async {
    final db = await _db;
    if (db == null) return const [];
    final rows = await db.query('controlled_log', orderBy: 'created_at DESC', limit: 200);
    return rows.map(ControlledEntry.fromDb).toList();
  }

  /// تسوية مطالبة (settled/rejected) — محليًا + طابور.
  Future<void> settleClaim(Claim claim, String status) async {
    final db = await _db;
    if (db == null) return;
    await db.transaction((txn) async {
      await txn.update('claims', {'status': status}, where: 'id = ?', whereArgs: [claim.id]);
      if (claim.serverId != null) {
        await txn.insert('outbox', {
          'entity': 'claim_settle',
          'op': 'create',
          'local_id': claim.id,
          'payload': jsonEncode({'id': claim.serverId, 'status': status}),
          'status': 'pending',
          'attempts': 0,
          'created_at': DateTime.now().toIso8601String(),
        });
      }
    });
  }

  /// صرف دواء مزمن: تقديم الموعد بمقدار أيام التكرار — محليًا + طابور.
  Future<void> dispenseChronic(ChronicMed med, {DateTime? today}) async {
    final db = await _db;
    if (db == null) return;
    final base = med.nextRefillDate ?? (today ?? DateTime.now());
    final next = base.add(Duration(days: med.refillDays));
    final nextText = '${next.year}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
    await db.transaction((txn) async {
      await txn.update('chronic_meds', {'next_refill': nextText}, where: 'id = ?', whereArgs: [med.id]);
      if (med.serverId != null) {
        await txn.insert('outbox', {
          'entity': 'chronic_dispense',
          'op': 'create',
          'local_id': med.id,
          'payload': jsonEncode({'id': med.serverId}),
          'status': 'pending',
          'attempts': 0,
          'created_at': DateTime.now().toIso8601String(),
        });
      }
    });
  }

  /// قيد يدوي في سجل المراقبة (استلام/جرد/إتلاف).
  Future<void> addControlledEntry(ControlledEntry entry) async {
    final db = await _db;
    if (db == null) return;
    await db.transaction((txn) async {
      final id = await txn.insert('controlled_log', {
        ...entry.toDb(),
        'created_at': DateTime.now().toIso8601String(),
      });
      await txn.insert('outbox', {
        'entity': 'controlled',
        'op': 'create',
        'local_id': id,
        'payload': jsonEncode({
          'product_id': entry.serverId,
          'type': entry.type,
          'qty_strips': entry.qtyStrips,
          'note': entry.note,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
    });
  }

  /// إجمالي المطالبات المعلقة (للتنبيه).
  Future<double> pendingClaimsTotal() async {
    final db = await _db;
    if (db == null) return 0;
    final rows = await db.rawQuery("SELECT COALESCE(SUM(amount),0) AS s FROM claims WHERE status = 'pending'");
    return (rows.first['s'] as num?)?.toDouble() ?? 0;
  }
}
