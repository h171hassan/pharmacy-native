import 'api_client.dart';

/// صنف عند حد الطلب — نفس مفاتيح `/api/shortages` في الموقع:
/// `name` · `stock` · `min_stock` · `sold30` · `strips_per_box`.
class ShortageRow {
  const ShortageRow({
    required this.name,
    required this.stock,
    required this.minStock,
    required this.sold30,
    required this.stripsPerBox,
  });

  final String name;
  final double stock;
  final double minStock;
  final double sold30;
  final double stripsPerBox;

  /// نفس معادلة الموقع: أقصى (1، تقريب لبرة (min_stock×2 − stock) ÷ شرائط العلبة).
  int get suggestedBoxes {
    if (stripsPerBox <= 0) return 1;
    final raw = (minStock * 2 - stock) / stripsPerBox;
    final rounded = raw.ceil();
    return rounded < 1 ? 1 : rounded;
  }

  static ShortageRow fromMap(Map<String, dynamic> m) => ShortageRow(
        name: (m['name'] ?? '').toString(),
        stock: _n(m['stock']),
        minStock: _n(m['min_stock']),
        sold30: _n(m['sold30']),
        stripsPerBox: _n(m['strips_per_box']),
      );

  static double _n(Object? v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }
}

class ShortagesRepository {
  ShortagesRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async => api ?? await ApiClient.fromSettings();

  /// GET /api/shortages → `{ok, rows:[...]}`
  Future<List<ShortageRow>> fetch() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/shortages');
    final rows = (res['rows'] as List?) ?? const [];
    return rows
        .whereType<Map>()
        .map((e) => ShortageRow.fromMap(e.cast<String, dynamic>()))
        .toList(growable: false);
  }
}
