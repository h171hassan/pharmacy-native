import 'api_client.dart';

/// الشكاوى والتواصل — `GET/POST /api/complaints` · `PUT /api/complaints/:id`.
class ComplaintsRepository {
  ComplaintsRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final existing = api ?? await ApiClient.fromSettings();
    api = existing;
    return existing;
  }

  Future<List<Map<String, dynamic>>> list() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/complaints');
    final rows = res['rows'];
    return rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
  }

  Future<void> create({
    required String name,
    required String phone,
    required String type,
    required String message,
  }) async {
    final client = await _client();
    await client.raw('POST', '/api/complaints', body: {
      'name': name,
      'phone': phone,
      'type': type,
      'message': message,
    });
  }

  /// الرد على العميل وحل الشكوى — نفس `{status:'resolved', reply}`.
  Future<void> resolve({required int id, required String reply}) async {
    final client = await _client();
    await client.raw('PUT', '/api/complaints/$id', body: {'status': 'resolved', 'reply': reply});
  }

  static String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');
}
