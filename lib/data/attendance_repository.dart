import 'dart:convert';

import 'api_client.dart';
import 'auto_sync.dart';
import 'local_db.dart';

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

String _str(dynamic v) => v == null ? '' : v.toString();

/// صف حضور موظف في يوم.
class AttendanceRow {
  const AttendanceRow({
    required this.userId,
    required this.userName,
    this.branchName = '',
    this.workDate = '',
    this.clockIn = '',
    this.clockOut = '',
  });

  final int userId;
  final String userName;
  final String branchName;
  final String workDate;
  final String clockIn;
  final String clockOut;

  bool get open => clockIn.isNotEmpty && clockOut.isEmpty;

  /// السيرفر بيرجّع التاريخ والوقت مع بعض — بنعرض الوقت بس.
  static String timeOf(String value) {
    if (value.isEmpty) return '';
    final parts = value.split(' ');
    final time = parts.length > 1 ? parts.last : value;
    return time.length >= 5 ? time.substring(0, 5) : time;
  }

  String get clockInTime => timeOf(clockIn);
  String get clockOutTime => timeOf(clockOut);

  factory AttendanceRow.fromJson(Map<String, dynamic> j) => AttendanceRow(
        userId: _num(j['user_id']).toInt(),
        userName: _str(j['user_name']),
        branchName: _str(j['branch_name']),
        workDate: _str(j['work_date']),
        clockIn: _str(j['clock_in']),
        clockOut: _str(j['clock_out']),
      );
}

/// نتيجة تسجيل حضور/انصراف.
class ClockResult {
  const ClockResult({required this.action, this.time = '', this.error = '', this.offline = false});
  final String action; // in | out
  final String time;
  final String error;

  /// اتسجل محليًا ومستني المزامنة (الشبكة كانت مقطوعة).
  final bool offline;
  bool get isIn => action == 'in';
}

/// الحضور والانصراف. التحقق من بيانات الموظف على السيرفر (مش محليًا)،
/// وبنستخدم عميل منفصل عشان جلسة الجهاز الأساسية ما تتغيرش.
class AttendanceRepository {
  AttendanceRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  /// الموظف بيسجل حضوره/انصرافه ببياناته هو (بريد + PIN أو كلمة مرور).
  Future<ClockResult> clock({
    required String email,
    required String secret,
    required bool usePin,
    int? branchId,
  }) async {
    final settings = api ?? await ApiClient.fromSettings();
    // عميل منفصل: تسجيل دخول الموظف مايلمسش جلسة الجهاز.
    final temp = ApiClient(baseUrl: settings.baseUrl, tenantSlug: settings.tenantSlug, deviceId: settings.deviceId);
    try {
      if (usePin) {
        await temp.loginPin(email: email, pin: secret);
      } else {
        await temp.loginPassword(email: email, password: secret);
      }
      final cookie = temp.sessionCookie;
      final res = await temp.raw('POST', '/api/attendance/clock', body: {
        if (branchId != null) 'branch_id': branchId,
      });
      // بنحفظ جلسة الموظف عشان نقدر نبعته في المزامنة لو الشبكة قطعت بعد كده.
      if (cookie != null && cookie.isNotEmpty) {
        await LocalDb.set('att_cookie', cookie);
      }
      return ClockResult(
        action: _str(res['action']).isEmpty ? 'in' : _str(res['action']),
        time: _str(res['time'] ?? res['clock_in'] ?? res['clock_out']),
      );
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      return _queueOfflineClock(email: email, branchId: branchId);
    } finally {
      try {
        await temp.logout();
      } catch (_) {
        // الخروج من العميل المؤقت مش مهم لو الشبكة قطعت.
      }
    }
  }

  /// الشبكة مقطوعة: بنسجل الحضور/الانصراف محليًا ونبعته أول ما ترجع.
  Future<ClockResult> _queueOfflineClock({required String email, int? branchId}) async {
    final db = await LocalDb.instance();
    final now = DateTime.now();
    final today = now.toIso8601String().substring(0, 10);
    var kind = 'in';
    if (db != null) {
      // لو فيه حضور مفتوح النهاردة لنفس الموظف → دي بصمة انصراف.
      final open = await db.query('attendance_log',
          where: "user_email = ? AND kind = 'in' AND at LIKE ?",
          whereArgs: [email, '$today%'],
          orderBy: 'id DESC',
          limit: 1);
      if (open.isNotEmpty) kind = 'out';
      await db.insert('attendance_log', {
        'user_email': email,
        'branch_id': branchId,
        'kind': kind,
        'at': now.toIso8601String(),
        'status': 'pending',
      });
      await db.insert('outbox', {
        'entity': 'attendance_clock',
        'op': 'create',
        'local_id': null,
        'payload': jsonEncode({
          'email': email,
          'branch_id': branchId,
          'kind': kind,
          'at': now.toIso8601String(),
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': now.toIso8601String(),
      });
    }
    AutoSync.instance.kick();
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final m = now.minute.toString().padLeft(2, '0');
    return ClockResult(
      action: kind,
      time: '$h:$m',
      offline: true,
    );
  }

  /// حضور اليوم (أو الشهر) من /api/hr.
  Future<List<AttendanceRow>> attendance({String? period}) async {
    final client = await _client();
    final p = period ?? DateTime.now().toIso8601String().substring(0, 7);
    final res = await client.raw('GET', '/api/hr?period=$p');
    return ((res['attendance'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => AttendanceRow.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// صف حضور مستخدم معيّن في تاريخ معيّن (لحالة اليوم في الرئيسية).
  Future<AttendanceRow?> todayFor(int userId) async {
    final rows = await attendance();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    for (final row in rows) {
      if (row.userId == userId && row.workDate.startsWith(today)) return row;
    }
    for (final row in rows) {
      if (row.userId == userId) return row;
    }
    return null;
  }
}
