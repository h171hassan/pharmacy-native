import 'api_client.dart';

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
      AbsenceKind.absent => 'غياب',
      AbsenceKind.leave => 'إجازة',
      AbsenceKind.permission => 'إذن',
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
  AbsenceRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  Future<List<AbsenceRow>> list({String? from, String? to, int? userId}) async {
    final client = await _client();
    final query = <String>[
      if (from != null && from.isNotEmpty) 'from=$from',
      if (to != null && to.isNotEmpty) 'to=$to',
      if (userId != null) 'user_id=$userId',
    ].join('&');
    final res = await client.raw('GET', '/api/absences${query.isEmpty ? '' : '?$query'}');
    return ((res['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => AbsenceRow.fromJson(Map<String, dynamic>.from(e)))
        .toList();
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
  }) async {
    final client = await _client();
    await client.raw('POST', '/api/absences', body: {
      'user_id': userId,
      'from_date': fromDate,
      'to_date': toDate,
      'kind': absenceKindCode(kind),
      'paid': paid ? 1 : 0,
      'note': note,
    });
  }

  Future<void> update(
    int id, {
    required int userId,
    required String fromDate,
    required String toDate,
    required AbsenceKind kind,
    required bool paid,
    String note = '',
  }) async {
    final client = await _client();
    await client.raw('PUT', '/api/absences/$id', body: {
      'user_id': userId,
      'from_date': fromDate,
      'to_date': toDate,
      'kind': absenceKindCode(kind),
      'paid': paid ? 1 : 0,
      'note': note,
    });
  }

  /// إلغاء غياب — الخصم بيتشال من المرتب.
  Future<void> remove(int id) async {
    final client = await _client();
    await client.raw('DELETE', '/api/absences/$id');
  }
}
