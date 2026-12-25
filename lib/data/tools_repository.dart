import 'api_client.dart';

/// أدوات: بحث شامل، نسخ احتياطي، توليد باركود، المخازن.
class ToolsRepository {
  ToolsRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final existing = api ?? await ApiClient.fromSettings();
    api = existing;
    return existing;
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> res) {
    final rows = res['rows'];
    if (rows is List) {
      return rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  /// `GET /api/search?q=` — أصناف، عملاء، فواتير، طلبات توصيل، موردون.
  Future<Map<String, dynamic>> search(String query) async {
    final client = await _client();
    return client.raw('GET', '/api/search?q=${Uri.encodeQueryComponent(query)}');
  }

  /// `GET /api/backups` — نسخ السيرفر (يومية/يدوية).
  Future<List<Map<String, dynamic>>> backups() async {
    final client = await _client();
    return _rows(await client.raw('GET', '/api/backups'));
  }

  /// `POST /api/backups` — إنشاء نسخة يدوية، بيرجّع معرّفها.
  Future<int?> createBackup() async {
    final client = await _client();
    final res = await client.raw('POST', '/api/backups', body: const {});
    final id = res['id'];
    return id is num ? id.toInt() : int.tryParse('${id ?? ''}'.trim());
  }

  /// `POST /api/backups/:id/restore` — تأكيد صريح بكلمة RESTORE.
  Future<Map<String, dynamic>> restore(int id) async {
    final client = await _client();
    return client.raw('POST', '/api/backups/$id/restore', body: const {'confirm': 'RESTORE'});
  }

  /// `POST /api/barcodes/generate` — بيرجّع عدد الباركودات اللي اتولّدت.
  Future<int> generateBarcodes() async {
    final client = await _client();
    final res = await client.raw('POST', '/api/barcodes/generate', body: const {});
    final generated = res['generated'];
    return generated is num ? generated.toInt() : int.tryParse('${generated ?? ''}'.trim()) ?? 0;
  }

  /// `POST /api/warehouses` — إضافة مخزن لفرع.
  Future<void> addWarehouse({required String name, required int branchId}) async {
    final client = await _client();
    await client.raw('POST', '/api/warehouses', body: {'name': name, 'branch_id': branchId});
  }

  /// رابط تنزيل نسخة — بيتفتح في المتصفح (`/api/backups/:id/download`).
  String downloadUrl(ApiClient client, int id) => '${client.baseUrl}/api/backups/$id/download';

  static String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');
}
