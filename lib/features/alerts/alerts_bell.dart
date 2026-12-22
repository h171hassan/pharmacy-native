import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/app_prefs.dart';
import '../../app/theme.dart';
import '../../data/alert_service.dart';
import '../../data/alerts.dart';
import '../../widgets/common.dart';

/// جرس التنبيهات: عدد التنبيهات + قائمة التفاصيل، وإرسال إشعارات النظام لو مفعّلة.
class AlertsBell extends StatefulWidget {
  const AlertsBell({super.key, required this.prefs});

  final AppPrefs prefs;

  @override
  State<AlertsBell> createState() => _AlertsBellState();
}

class _AlertsBellState extends State<AlertsBell> {
  List<AppAlert> _alerts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final service = AlertService(notificationsEnabled: widget.prefs.notificationsEnabled);
    final alerts = await service.refresh();
    if (!mounted) return;
    setState(() {
      _alerts = alerts;
      _loading = false;
    });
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
    final count = _alerts.length;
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

  void _show() {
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
                        style: TextStyle(color: PharmColors.muted, fontSize: 13)),
                  ),
                ),
              for (final alert in _alerts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PharmCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(_icon(alert.kind),
                            size: 20,
                            color: alert.severity >= 2 ? PharmColors.danger : PharmColors.warn),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(alert.title,
                                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              const SizedBox(height: 2),
                              Text(alert.detail,
                                  style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (!widget.prefs.notificationsEnabled)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr('فعّل «إشعارات التطبيق» من إعدادات التطبيق عشان التنبيهات توصلك كإشعار على الموبايل.'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.muted.withValues(alpha: 0.9)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
