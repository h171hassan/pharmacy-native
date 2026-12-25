import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/central_repository.dart';
import '../../widgets/common.dart';

/// لوحة الفروع المركزية — نفس `GET /api/branches/central?days=N`: مقارنة
/// كل الفروع في المبيعات والمصروفات والمخزون والتنبيهات والورديات.
class CentralBranchesScreen extends StatefulWidget {
  const CentralBranchesScreen({super.key, this.repository, this.role = ''});

  final CentralRepository? repository;
  final String role;

  @override
  State<CentralBranchesScreen> createState() => _CentralBranchesScreenState();
}

class _CentralBranchesScreenState extends State<CentralBranchesScreen> {
  late final CentralRepository _repo = widget.repository ?? CentralRepository();
  List<Map<String, dynamic>>? _rows;
  String? _error;
  bool _loading = true;
  int _days = 30;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repo.fetch(days: _days);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = CentralRepository.errorText(e);
        _loading = false;
      });
    }
  }

  String _str(dynamic v) => v == null ? '' : v.toString();

  String _money(dynamic v) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim()) ?? 0;
    return n.toStringAsFixed(2);
  }

  int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}'.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الفروع المركزية')),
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
          if (_loading && _rows == null) return const Center(child: CircularProgressIndicator());
          if (_error != null && _rows == null) {
            return ListView(padding: const EdgeInsets.all(20), children: [
              ErrorBanner(_error!),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
            ]);
          }
          final q = _search.text.trim();
          final rows = (_rows ?? const <Map<String, dynamic>>[])
              .where((r) =>
                  q.isEmpty || _str(r['name']).contains(q) || _str(r['manager_name']).contains(q))
              .toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final n in const [7, 30, 90])
                    ChoiceChip(
                      label: Text(trf('آخر {days} يوم', {'days': '$n'})),
                      selected: _days == n,
                      selectedColor: PharmColors.primaryOf(context),
                      labelStyle: TextStyle(color: _days == n ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
                      showCheckmark: false,
                      onSelected: (_) {
                        setState(() => _days = n);
                        _load();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr('ابحث باسم الفرع أو المدير'),
                  prefixIcon: const Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 10),
              if (rows.isEmpty)
                Text(tr('مفيش فروع مطابقة'),
                    style: TextStyle(color: PharmColors.mutedOf(context))),
              for (final r in rows) _branchCard(r),
            ],
          );
        },
      ),
    );
  }

  Widget _branchCard(Map<String, dynamic> r) {
    final active = _int(r['active']) != 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PharmCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(_str(r['name']),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                if (!active) InfoPill(text: tr('معطل')),
              ],
            ),
            Text(
              trf('{manager} · {staff} موظف', {
                'manager': _str(r['manager_name']).isEmpty ? tr('بدون مدير') : _str(r['manager_name']),
                'staff': _str(r['staff']),
              }),
              style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                _kv(tr('مبيعات اليوم'), _money(r['sales_today'])),
                _kv(trf('مبيعات {days} يوم', {'days': '$_days'}), _money(r['sales_period'])),
                _kv(trf('فواتير {days} يوم', {'days': '$_days'}), _str(r['invoices_period'])),
                _kv(trf('مصروفات {days} يوم', {'days': '$_days'}), _money(r['expenses_period'])),
                _kv(tr('قيمة المخزون'), _money(r['stock_value'])),
                _kv(tr('شرائط في المخزون'), _str(r['stock_qty'])),
                _kv(tr('تنبيهات صلاحية'), _str(r['expiry_alerts'])),
                _kv(tr('ورديات مفتوحة'), _str(r['open_shifts'])),
                _kv(tr('طلبات توصيل مفتوحة'), _str(r['open_orders'])),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(String label, String value) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label: ', style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
          Text(value, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
        ],
      );
}
