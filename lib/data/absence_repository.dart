import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'auto_sync.dart';

import 'api_client.dart';
import 'local_db.dart';
import '../app/i18n.dart';

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

int _int(dynamic v) => _num(v).toInt();
String _str(dynamic v) => v == null ? '' : v.toString();

/// نوع الغياب.
enum AbsenceKind { absent, leave, permission }

String absenceKindCode(AbsenceKind kind) => switch (kind) {
      AbsenceKind.absent => 'absent',
      AbsenceKind.leave => 'leave',
      AbsenceKind.permission => 'permission',
    };

String absenceKindLabel(AbsenceKind kind) => switch (kind) {
      AbsenceKind.absent => tr('غياب'),
      AbsenceKind.leave => tr('إجازة'),
      AbsenceKind.permission => tr('إذن'),
    };

AbsenceKind absenceKindOf(String code) => switch (code) {
      'leave' => AbsenceKind.leave,
      'permission' => AbsenceKind.permission,
      _ => AbsenceKind.absent,
    };

/// صف غياب/إجازة.
class AbsenceRow {
  const AbsenceRow({
    required this.id,
    required this.userId,
    required this.userName,
    required this.fromDate,
    required this.toDate,
    required this.kind,
    required this.paid,
    this.note = '',
    this.days = 0,
    this.localId = 0,
    this.pending = false,
  });

  final int id;
  final int userId;
  final String userName;
  final String fromDate;
  final String toDate;
  final AbsenceKind kind;

  /// مدفوع (إجازة مدفوعة) — غير المدفوع بيتخصم في المرتب.
  final bool paid;
  final String note;
  final double days;

  /// الصف المحلي (لللتعديل والحذف أوفلاين) وهل مستني المزامنة.
  final int localId;
  final bool pending;

  String get kindLabel => absenceKindLabel(kind);
  String get rangeLabel => fromDate == toDate ? fromDate : '$fromDate → $toDate';

  factory AbsenceRow.fromJson(Map<String, dynamic> j) => AbsenceRow(
        id: _int(j['id']),
        userId: _int(j['user_id']),
        userName: _str(j['user_name'] ?? j['name']),
        fromDate: _str(j['from_date']),
        toDate: _str(j['to_date']),
        kind: absenceKindOf(_str(j['kind'])),
        paid: _num(j['paid']) == 1,
        note: _str(j['note']),
        days: _num(j['days']),
      );
}

/// الغياب والإجازات: الكتابة للمالك/المدير، والموظف بيشوف غيابه بس (السيرفر بيرفض غيره).
class AbsenceRepository {
  AbsenceRepository({this.api, this.db});

  ApiClient? api;

  /// قاعدة بيانات محلية جاهزة (في الاختبارات) — وإلا بيستخدم قاعدة التطبيق.
  Database? db;

  Future<Database?> _database() async => db ?? await LocalDb.instance();

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  /// القائمة من الكاش المحلي دايمًا، وبنحدّثها من السيرفر لو النت موجود.
  /// كده الشاشة بتفتح أوفلاين بآخر بيانات معروفة.
  Future<List<AbsenceRow>> list({String? from, String? to, int? userId, bool refresh = true}) async {
    if (refresh) {
      try {
        await _pull();
      } catch (_) {
        // أوفلاين: بنكمل بالكاش.
      }
    }
    final db = await _database();
    if (db == null) return const [];
    final where = <String>["status <> 'deleted'"];
    final args = <Object?>[];
    if (from != null && from.isNotEmpty) {
      where.add('to_date >= ?');
      args.add(from);
    }
    if (to != null && to.isNotEmpty) {
      where.add('from_date <= ?');
      args.add(to);
    }
    if (userId != null) {
      where.add('user_id = ?');
      args.add(userId);
    }
    final rows = await db.query('absences', where: where.join(' AND '), whereArgs: args, orderBy: 'from_date DESC');
    return rows.map(_fromRow).toList();
  }

  AbsenceRow _fromRow(Map<String, Object?> r) => AbsenceRow(
        id: ((r['server_id'] as num?)?.toInt()) ?? 0,
        localId: (r['id'] as num).toInt(),
        userId: (r['user_id'] as num?)?.toInt() ?? 0,
        userName: (r['user_name'] ?? '').toString(),
        fromDate: (r['from_date'] ?? '').toString(),
        toDate: (r['to_date'] ?? '').toString(),
        kind: absenceKindOf((r['kind'] ?? '').toString()),
        paid: ((r['paid'] as num?)?.toInt() ?? 0) == 1,
        note: (r['note'] ?? '').toString(),
        days: _num(r['days']),
        pending: (r['status'] ?? 'synced').toString() != 'synced',
      );

  /// سحب الغياب من السيرفر ودمجه مع المحلي (المعلّق ما يتمسحش).
  Future<void> _pull() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/absences');
    final rows = ((res['rows'] as List?) ?? const []).whereType<Map>().toList();
    final db = await _database();
    if (db == null) return;
    await db.transaction((txn) async {
      for (final row in rows) {
        final json = Map<String, dynamic>.from(row);
        final serverId = _int(json['id']);
        if (serverId == 0) continue;
        final existing = await txn.query('absences',
            where: 'server_id = ?', whereArgs: [serverId], limit: 1);
        final values = <String, Object?>{
          'server_id': serverId,
          'user_id': _int(json['user_id']),
          'user_name': _str(json['user_name'] ?? json['name']),
          'from_date': _str(json['from_date']),
          'to_date': _str(json['to_date']),
          'kind': _str(json['kind']),
          'paid': _num(json['paid']) == 1 ? 1 : 0,
          'note': _str(json['note']),
          'days': _num(json['days']),
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (existing.isEmpty) {
          await txn.insert('absences', {...values, 'status': 'synced'});
        } else if ((existing.first['status'] ?? 'synced') == 'synced') {
          await txn.update('absences', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        }
      }
    });
  }

  /// الموظفون (لاختيار الموظف في الغياب).
  Future<List<({int id, String name})>> users() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/users');
    return ((res['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => (id: _int(e['id']), name: _str(e['name'])))
        .where((e) => e.id > 0)
        .toList();
  }

  Future<void> create({
    required int userId,
    required String fromDate,
    required String toDate,
    required AbsenceKind kind,
    required bool paid,
    String note = '',
    String userName = '',
  }) async {
    final payload = {
      'user_id': userId,
      'from_date': fromDate,
      'to_date': toDate,
      'kind': absenceKindCode(kind),
      'paid': paid ? 1 : 0,
      'note': note,
    };
    final db = await _database();
    if (db == null) {
      final client = await _client();
      await client.raw('POST', '/api/absences', body: payload);
      return;
    }
    final localId = await db.insert('absences', {
      'user_id': userId,
      'user_name': userName,
      'from_date': fromDate,
      'to_date': toDate,
      'kind': absenceKindCode(kind),
      'paid': paid ? 1 : 0,
      'note': note,
      'days': _daysBetween(fromDate, toDate),
      'status': 'pending',
      'updated_at': DateTime.now().toIso8601String(),
    });
    await _enqueue(db, 'absence_create', 'create', localId, payload);
    AutoSync.instance.kick();
  }

  Future<void> update(
    int id, {
    required int userId,
    required String fromDate,
    required String toDate,
    required AbsenceKind kind,
    required bool paid,
    String note = '',
    int localId = 0,
  }) async {
    final payload = {
      'user_id': userId,
      'from_date': fromDate,
      'to_date': toDate,
      'kind': absenceKindCode(kind),
      'paid': paid ? 1 : 0,
      'note': note,
    };
    final db = await _database();
    if (db == null) {
      final client = await _client();
      await client.raw('PUT', '/api/absences/$id', body: payload);
      return;
    }
    final target = localId > 0 ? localId : await _localIdOf(db, id);
    if (target == 0) {
      final client = await _client();
      await client.raw('PUT', '/api/absences/$id', body: payload);
      return;
    }
    await db.update(
      'absences',
      {
        ...payload,
        'days': _daysBetween(fromDate, toDate),
        'status': 'pending',
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [target],
    );
    await _enqueue(db, 'absence_update', 'update', target, {...payload, 'server_id': id});
    AutoSync.instance.kick();
  }

  /// إلغاء غياب — الخصم بيتشال من المرتب.
  Future<void> remove(int id, {int localId = 0}) async {
    final db = await _database();
    if (db == null) {
      final client = await _client();
      await client.raw('DELETE', '/api/absences/$id');
      return;
    }
    final target = localId > 0 ? localId : await _localIdOf(db, id);
    if (target == 0) {
      final client = await _client();
      await client.raw('DELETE', '/api/absences/$id');
      return;
    }
    await db.update('absences', {'status': 'deleted', 'updated_at': DateTime.now().toIso8601String()},
        where: 'id = ?', whereArgs: [target]);
    await _enqueue(db, 'absence_delete', 'delete', target, {'server_id': id});
    AutoSync.instance.kick();
  }

  Future<int> _localIdOf(Database db, int serverId) async {
    final rows = await db.query('absences', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
    return rows.isEmpty ? 0 : (rows.first['id'] as num).toInt();
  }

  static double _daysBetween(String from, String to) {
    final a = DateTime.tryParse(from);
    final b = DateTime.tryParse(to);
    if (a == null || b == null) return 0;
    final diff = b.difference(a).inDays;
    return diff < 0 ? 0 : diff + 1;
  }

  static Future<void> _enqueue(
      DatabaseExecutor txn, String entity, String op, int localId, Map<String, Object?> payload) async {
    await txn.insert('outbox', {
      'entity': entity,
      'op': op,
      'local_id': localId,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }
}
