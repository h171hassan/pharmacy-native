import 'package:shared_preferences/shared_preferences.dart';

/// نوع التنبيه — كل نوع ليه مفتاح ثابت عشان مايتكررش.
enum AlertKind { lowStock, nearExpiry, shiftDifference, syncFailed }

class AppAlert {
  const AppAlert({
    required this.key,
    required this.kind,
    required this.title,
    required this.detail,
    this.severity = 1,
  });

  /// مفتاح ثابت للتنبيه (النوع + العنصر + اليوم) — بيمنع التكرار.
  final String key;
  final AlertKind kind;
  final String title;
  final String detail;

  /// ١ = عادي، ٢ = مهم.
  final int severity;
}

/// مدخلات حساب التنبيهات (بتتجمّع من القاعدة المحلية).
class AlertInput {
  const AlertInput({
    this.lowStock = const [],
    this.nearExpiry = const [],
    this.shiftDifference,
    this.syncFailures = 0,
    this.expiryAlertDays = 30,
  });

  /// (اسم الصنف، الرصيد، حد الطلب)
  final List<({String name, double stock, int minStock})> lowStock;

  /// (اسم الصنف، رقم التشغيلة، تاريخ الصلاحية، عدد الأيام المتبقية)
  final List<({String name, String batch, String expiry, int daysLeft})> nearExpiry;

  final ({String cashier, double difference})? shiftDifference;
  final int syncFailures;
  final int expiryAlertDays;
}

/// بيحسب التنبيهات اللي تستحق إشعار.
List<AppAlert> computeAlerts(AlertInput input, {DateTime? today}) {
  final day = _dayKey(today ?? DateTime.now());
  final alerts = <AppAlert>[];

  for (final item in input.lowStock) {
    if (item.stock > item.minStock) continue;
    alerts.add(AppAlert(
      key: 'low:${item.name}:$day',
      kind: AlertKind.lowStock,
      title: 'نواقص: ${item.name}',
      detail: 'الرصيد ${item.stock} شريط وحد الطلب ${item.minStock}',
      severity: item.stock == 0 ? 2 : 1,
    ));
  }

  for (final batch in input.nearExpiry) {
    if (batch.daysLeft < 0 || batch.daysLeft > input.expiryAlertDays) continue;
    alerts.add(AppAlert(
      key: 'exp:${batch.name}:${batch.batch}:$day',
      kind: AlertKind.nearExpiry,
      title: 'صلاحية قريبة: ${batch.name}',
      detail: 'تشغيلة ${batch.batch} تنتهي ${batch.expiry} (باقي ${batch.daysLeft} يوم)',
      severity: batch.daysLeft <= 7 ? 2 : 1,
    ));
  }

  final diff = input.shiftDifference;
  if (diff != null && diff.difference.abs() >= 0.01) {
    final kind = diff.difference > 0 ? 'زيادة' : 'عجز';
    alerts.add(AppAlert(
      key: 'shift:${diff.cashier}:$day',
      kind: AlertKind.shiftDifference,
      title: 'فرق عهدة الوردية ($kind)',
      detail: '${diff.cashier}: الفرق ${diff.difference.toStringAsFixed(2)} ج.م',
      severity: 2,
    ));
  }

  if (input.syncFailures > 0) {
    alerts.add(AppAlert(
      key: 'sync:$day',
      kind: AlertKind.syncFailed,
      title: 'فشل مزامنة',
      detail: '${input.syncFailures} عملية مش اتبعتت للسيرفر — هيعيد المحاولة تلقائيًا',
      severity: 2,
    ));
  }

  return alerts;
}

String _dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// بيحتفظ بالتنبيهات اللي اتقالت خلاص عشان ما تتكررش.
class AlertStore {
  AlertStore(this._prefs);

  final SharedPreferences _prefs;
  static const _kSeen = 'alerts_seen_keys';

  static Future<AlertStore> load() async => AlertStore(await SharedPreferences.getInstance());

  List<String> get seen => _prefs.getStringList(_kSeen) ?? const [];

  /// التنبيهات الجديدة اللي لسه ما اتبعتتش.
  List<AppAlert> unseen(List<AppAlert> alerts) {
    final seenSet = seen.toSet();
    return alerts.where((a) => !seenSet.contains(a.key)).toList();
  }

  Future<void> markSeen(List<AppAlert> alerts) async {
    final merged = {...seen, ...alerts.map((a) => a.key)}.toList();
    // بنحتفظ بآخر ٤٠٠ مفتاح بس عشان الملف مايكبرش
    final trimmed = merged.length > 400 ? merged.sublist(merged.length - 400) : merged;
    await _prefs.setStringList(_kSeen, trimmed);
  }
}
