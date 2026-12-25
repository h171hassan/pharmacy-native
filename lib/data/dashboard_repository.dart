import 'api_client.dart';

/// ملخص لوحة المؤشرات — نفس مفاتيح `/api/dashboard` في الموقع:
/// `today{total,n,cash,card,wallet}` · `profit` · `stock{value,batches}` ·
/// `alerts{expiry,low,chronic,claims}` · `week[{d,n,total}]`.
class DashboardToday {
  const DashboardToday({
    required this.total,
    required this.invoices,
    required this.cash,
    required this.card,
    required this.wallet,
  });

  final double total;
  final int invoices;
  final double cash;
  final double card;
  final double wallet;

  static DashboardToday fromMap(Map<String, dynamic> m) => DashboardToday(
        total: DashboardData._n(m['total']),
        invoices: DashboardData._i(m['n']),
        cash: DashboardData._n(m['cash']),
        card: DashboardData._n(m['card']),
        wallet: DashboardData._n(m['wallet']),
      );
}

class DashboardDay {
  const DashboardDay({required this.label, required this.invoices, required this.total});
  final String label;
  final int invoices;
  final double total;

  static DashboardDay fromMap(Map<String, dynamic> m) => DashboardDay(
        label: (m['d'] ?? '').toString(),
        invoices: DashboardData._i(m['n']),
        total: DashboardData._n(m['total']),
      );
}

class DashboardData {
  const DashboardData({
    required this.today,
    required this.profit,
    required this.stockValue,
    required this.stockBatches,
    required this.expiryAlerts,
    required this.lowStockAlerts,
    required this.chronicAlerts,
    required this.pendingClaims,
    required this.week,
  });

  final DashboardToday today;

  /// `null` = السيرفر مابعتش الرقم (دور مش مالك) — بنعرض «—» مش صفر.
  final double? profit;
  final double stockValue;
  final int stockBatches;
  final int expiryAlerts;
  final int lowStockAlerts;
  final int chronicAlerts;
  final int pendingClaims;
  final List<DashboardDay> week;

  bool get isEmpty => today.invoices == 0 && week.isEmpty;

  static DashboardData fromMap(Map<String, dynamic> m) {
    final stock = (m['stock'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final alerts = (m['alerts'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
    final week = (m['week'] as List?) ?? const [];
    return DashboardData(
      today: DashboardToday.fromMap((m['today'] as Map?)?.cast<String, dynamic>() ?? const {}),
      profit: m['profit'] == null ? null : _n(m['profit']),
      stockValue: _n(stock['value']),
      stockBatches: _i(stock['batches']),
      expiryAlerts: _i(alerts['expiry']),
      lowStockAlerts: _i(alerts['low']),
      chronicAlerts: _i(alerts['chronic']),
      pendingClaims: _i(alerts['claims']),
      week: week
          .whereType<Map>()
          .map((e) => DashboardDay.fromMap(e.cast<String, dynamic>()))
          .toList(growable: false),
    );
  }

  static double _n(Object? v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  static int _i(Object? v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString().split('.').first) ?? 0;
  }
}

class DashboardRepository {
  DashboardRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async => api ?? await ApiClient.fromSettings();

  /// GET /api/dashboard → `{ok, dashboard:{...}}`
  Future<DashboardData> fetch() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/dashboard');
    final data = (res['dashboard'] as Map?)?.cast<String, dynamic>();
    if (data == null) {
      throw const FormatException('missing dashboard in response');
    }
    return DashboardData.fromMap(data);
  }
}
