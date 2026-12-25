import 'api_client.dart';

/// لوحة الفروع المركزية — `GET /api/branches/central?days=N`.
class CentralRepository {
  CentralRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final existing = api ?? await ApiClient.fromSettings();
    api = existing;
    return existing;
  }

  Future<List<Map<String, dynamic>>> fetch({int days = 30}) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/branches/central?days=$days');
    final rows = res['rows'];
    return rows is List ? rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
  }

  static String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');
}
