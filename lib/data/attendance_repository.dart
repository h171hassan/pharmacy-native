import 'api_client.dart';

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
  const ClockResult({required this.action, this.time = '', this.error = ''});
  final String action; // in | out
  final String time;
  final String error;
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
      final res = await temp.raw('POST', '/api/attendance/clock', body: {
        if (branchId != null) 'branch_id': branchId,
      });
      return ClockResult(
        action: _str(res['action']).isEmpty ? 'in' : _str(res['action']),
        time: _str(res['time'] ?? res['clock_in'] ?? res['clock_out']),
      );
    } finally {
      try {
        await temp.logout();
      } catch (_) {
        // الخروج من العميل المؤقت مش مهم لو الشبكة قطعت.
      }
    }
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
