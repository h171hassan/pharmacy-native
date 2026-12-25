import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/dashboard_repository.dart';
import '../../widgets/common.dart';

/// لوحة المؤشرات — نفس أرقام `/api/dashboard` اللي الموقع بيعرضها، بتصميم التطبيق.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.repository});

  final DashboardRepository? repository;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final DashboardRepository _repo = widget.repository ?? DashboardRepository();
  DashboardData? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.fetch();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _short(e);
        _loading = false;
      });
    }
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  String _money(double v) => trf('{amount} ج.م', {'amount': v.toStringAsFixed(2)});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('لوحة المؤشرات')),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (_loading && _data == null) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_error != null && _data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
                  ],
                ),
              ),
            );
          }
          final data = _data;
          if (data == null) return const SizedBox.shrink();
          return RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 10)],
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = (constraints.maxWidth - 10) / 2;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final card in _cards(data))
                          SizedBox(width: width, child: card),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 14),
                _weekCard(data),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _cards(DashboardData d) {
    return [
      _stat(tr('مبيعات اليوم'), _money(d.today.total), trf('{count} فاتورة', {'count': d.today.invoices}), accent: true),
      if (d.profit != null) _stat(tr('ربح اليوم'), _money(d.profit!), ''),
      if (d.profit != null) _stat(tr('قيمة المخزون'), _money(d.stockValue), trf('{count} تشغيلة', {'count': d.stockBatches})),
      _stat(tr('تنبيهات صلاحية'), '${d.expiryAlerts}', tr('قربت تنتهي')),
      _stat(tr('نواقص'), '${d.lowStockAlerts}', tr('صنف عند حد الطلب')),
      _stat(tr('صرف مزمن قريب'), '${d.chronicAlerts}', tr('خلال ٧ أيام')),
      _stat(tr('مطالبات تأمين'), '${d.pendingClaims}', tr('معلقة')),
      _stat(
        tr('تحصيل اليوم'),
        _money(d.today.cash),
        trf('كارت {card} · محفظة {wallet}', {'card': _money(d.today.card), 'wallet': _money(d.today.wallet)}),
      ),
    ];
  }

  Widget _stat(String label, String value, String note, {bool accent = false}) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: accent ? PharmColors.primaryOf(context) : PharmColors.inkOf(context),
            ),
          ),
          if (note.isNotEmpty)
            Text(note,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
        ],
      ),
    );
  }

  Widget _weekCard(DashboardData d) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('مبيعات آخر ٧ أيام'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 8),
          if (d.week.isEmpty)
            Text(tr('مفيش مبيعات في آخر ٧ أيام'),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)))
          else
            for (final day in d.week)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text(day.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    Text(trf('{count} فاتورة', {'count': day.invoices}),
                        style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
                    const SizedBox(width: 10),
                    Text(_money(day.total),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
