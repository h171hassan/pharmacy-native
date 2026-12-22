import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/app_prefs.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../data/alert_service.dart';
import '../../data/alerts.dart';
import '../../data/notifications_bridge.dart';
import '../../widgets/common.dart';

/// جرس التنبيهات: عدد التنبيهات + قائمة التفاصيل، وإرسال إشعارات النظام لو مفعّلة.
class AlertsBell extends StatefulWidget {
  const AlertsBell({super.key, required this.prefs, this.onOpen});

  final AppPrefs prefs;

  /// بيتنادى لما المستخدم يضغط تنبيه — الشاشة الأب بتفتح المكان المناسب.
  final void Function(AppAlert alert)? onOpen;

  @override
  State<AlertsBell> createState() => _AlertsBellState();
}

class _AlertsBellState extends State<AlertsBell> {
  List<AppAlert> _alerts = const [];
  Set<String> _read = const {};
  bool _loading = true;

  /// إشعارات السيرفر (مفلترة بالفرع هناك) — بتتجاب مع التنبيهات المحلية.
  List<Map<String, dynamic>> _server = const [];

  @override
  void initState() {
    super.initState();
    _refresh();
    // الضغط على إشعار النظام بيفتح نفس الشاشة اللي التنبيه بيودي عليها.
    const NotificationsBridge().setTapHandler(_handlePayload);
    const NotificationsBridge().initialPayload().then((payload) {
      if (payload != null && payload.isNotEmpty) _handlePayload(payload);
    });
  }

  /// payload زي low:2001 أو shiftFailed: — بنحوّله لتنبيه ونفتح مكانه.
  void _handlePayload(String payload) {
    final parts = payload.split(':');
    final kindName = parts.first;
    final productId = parts.length > 1 && parts[1].isNotEmpty ? int.tryParse(parts[1]) : null;
    final kind = AlertKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => AlertKind.syncFailed,
    );
    if (!mounted) return;
    widget.onOpen?.call(AppAlert(
      key: 'push:$payload',
      kind: kind,
      title: '',
      detail: '',
      productId: productId,
    ));
  }

  Future<void> _refresh() async {
    final service = AlertService(notificationsEnabled: widget.prefs.notificationsEnabled);
    final alerts = await service.refresh();
    final store = await AlertStore.load();
    if (!mounted) return;
    // إشعارات السيرفر — لو الشبكة مقطوعة بنكمل بالتنبيهات المحلية.
    try {
      final api = await ApiClient.fromSettings();
      final res = await api.raw('GET', '/api/notifications');
      _server = ((res['rows'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      _server = const [];
    }
    setState(() {
      _alerts = alerts;
      _read = store.read.toSet();
      _loading = false;
    });
  }

  Future<void> _markAllRead() async {
    final store = await AlertStore.load();
    await store.markAllRead(_alerts);
    if (!mounted) return;
    setState(() => _read = store.read.toSet());
  }

  Future<void> _openAlert(AppAlert alert) async {
    final store = await AlertStore.load();
    await store.markRead([alert]);
    if (!mounted) return;
    setState(() => _read = {..._read, alert.key});
    Navigator.of(context).pop();
    widget.onOpen?.call(alert);
  }

  IconData _icon(AlertKind kind) {
    switch (kind) {
      case AlertKind.lowStock:
        return Icons.inventory_2_outlined;
      case AlertKind.nearExpiry:
        return Icons.event_busy_outlined;
      case AlertKind.shiftDifference:
        return Icons.account_balance_wallet_outlined;
      case AlertKind.syncFailed:
        return Icons.cloud_off_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    // العداد بيعد الجديد بس — المقروء بيفضل في القايمة بعلامة مقروء.
    final count = _alerts.where((a) => !_read.contains(a.key)).length;
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          tooltip: tr('التنبيهات'),
          onPressed: _loading ? null : _show,
          icon: Icon(count > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded),
        ),
        if (count > 0)
          Positioned(
            top: 6,
            right: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: PharmColors.danger, borderRadius: BorderRadius.circular(10)),
              child: Text('$count',
                  style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
            ),
          ),
      ],
    );
  }

  int get _serverUnread =>
      _server.where((n) => (n['is_read'] as num?)?.toInt() == 0 || (n['is_read_user'] as num?)?.toInt() == 0).length;

  Future<void> _markServerRead(Map<String, dynamic> n) async {
    try {
      final api = await ApiClient.fromSettings();
      await api.raw('POST', '/api/notifications', body: {'id': (n['id'] as num?)?.toInt()});
      await _refresh();
    } catch (_) {
      // أوفلاين — هيفضل غير مقروء.
    }
  }

  void _show() {
    final unread = _alerts.where((a) => !_read.contains(a.key)).length + _serverUnread;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: widget.prefs.direction,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          builder: (ctx, controller) => ListView(
            controller: controller,
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  const Icon(Icons.notifications_active_rounded, color: PharmColors.primary),
                  const SizedBox(width: 8),
                  Text('التنبيهات (${_alerts.length})',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const Spacer(),
                  if (unread > 0)
                    TextButton(
                      onPressed: _markAllRead,
                      child: const Text('تحديد الكل كمقروء', style: TextStyle(fontSize: 12)),
                    ),
                  TextButton(
                    onPressed: () async {
                      await _refresh();
                    },
                    child: Text(tr('تحديث')),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_alerts.isEmpty)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text(tr('مفيش تنبيهات دلوقتي — المخزون والصلاحيات تمام.'),
                        style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 13)),
                  ),
                ),
              if (_server.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(tr('إشعارات النظام'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                for (final n in _server.take(20))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _markServerRead(n),
                      child: PharmCard(
                        padding: const EdgeInsets.all(10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              (n['is_read'] as num?)?.toInt() == 0
                                  ? Icons.notifications_rounded
                                  : Icons.notifications_none_rounded,
                              size: 18,
                              color: '${n['type']}' == 'danger' ? PharmColors.danger : PharmColors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${n['title'] ?? ''}',
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: (n['is_read'] as num?)?.toInt() == 0
                                              ? FontWeight.w700
                                              : FontWeight.w500)),
                                  if ('${n['body'] ?? ''}'.isNotEmpty)
                                    Text('${n['body']}',
                                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                                  Text('${n['created_at'] ?? ''}',
                                      style: TextStyle(fontSize: 10, color: PharmColors.mutedOf(context))),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
              for (final alert in _alerts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _openAlert(alert),
                    child: PharmCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(_icon(alert.kind),
                              size: 20,
                              color: _read.contains(alert.key)
                                  ? PharmColors.mutedOf(context)
                                  : (alert.severity >= 2 ? PharmColors.danger : PharmColors.warn)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(alert.title,
                                          style: TextStyle(
                                              fontWeight: _read.contains(alert.key)
                                                  ? FontWeight.w500
                                                  : FontWeight.w700,
                                              fontSize: 13.5)),
                                    ),
                                    if (_read.contains(alert.key))
                                      Icon(Icons.done_all, size: 14, color: PharmColors.mutedOf(context)),
                                  ],
                                ),
                                SizedBox(height: 2),
                                Text(alert.detail,
                                    style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_left, size: 18, color: PharmColors.mutedOf(context)),
                        ],
                      ),
                    ),
                  ),
                ),
              if (!widget.prefs.notificationsEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr('فعّل «إشعارات التطبيق» من إعدادات التطبيق عشان التنبيهات توصلك كإشعار على الموبايل.'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context).withValues(alpha: 0.9)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
