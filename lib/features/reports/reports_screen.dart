import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/report_models.dart';
import '../../data/report_repository.dart';
import '../../data/stocktake_repository.dart';
import '../../widgets/common.dart';
import 'stocktake_view.dart';

/// المرحلة ٩: التقارير والجرد.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.reports, this.stocktake, this.branchId, this.branchName = ''});

  final ReportRepository? reports;
  final StocktakeRepository? stocktake;

  /// فرع الموظف الحالي — التقرير بيتفلتر بيه افتراضيًا.
  final int? branchId;
  final String branchName;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  late final ReportRepository _repo = widget.reports ?? ReportRepository();
  late final StocktakeRepository _stockRepo = widget.stocktake ?? StocktakeRepository();

  late final List<DateRangePreset> _presets = rangePresets(DateTime.now());
  late String _from = _presets.last.from;
  late String _to = _presets.last.to;

  ReportData? _data;
  late bool _allBranches = widget.branchId == null;
  bool _loading = true;
  bool _stale = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.fetch(from: _from, to: _to, branchId: _allBranches ? null : widget.branchId);
      if (!mounted) return;
      setState(() {
        _data = data;
        _stale = false;
        _loading = false;
      });
    } catch (e) {
      final cached = await _repo.cached(from: _from, to: _to, branchId: _allBranches ? null : widget.branchId);
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (cached != null) {
          _data = cached;
          _stale = true;
          _error = 'مش قادر أجيب تقرير جديد (${_short(e)}). اللي تحت آخر نسخة محفوظة.';
        } else {
          _error = _short(e);
        }
      });
    }
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('التقارير والجرد'),
          bottom: TabBar(
            controller: _tabs,
            tabs: const [Tab(text: 'التقارير'), Tab(text: 'الجرد')],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _reportsTab(),
            StocktakeView(repository: _stockRepo),
          ],
        ),
      ),
    );
  }

  Widget _reportsTab() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _rangeRow(),
          const SizedBox(height: 12),
          if (_loading) const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          ),
          if (!_loading && _error != null) ...[
            ErrorBanner(_error!),
            const SizedBox(height: 8),
            if (_stale)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('حاول تجيب تقرير جديد'),
                ),
              ),
          ],
          if (!_loading && _data != null) ..._reportBody(_data!),
        ],
      ),
    );
  }

  Widget _rangeRow() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (widget.branchId != null)
          FilterChip(
            label: Text(_allBranches ? 'كل الفروع' : (widget.branchName.isEmpty ? 'فرعي' : widget.branchName)),
            selected: !_allBranches,
            onSelected: (_) {
              setState(() => _allBranches = !_allBranches);
              _load();
            },
          ),
        for (final p in _presets)
          ChoiceChip(
            label: Text(p.label),
            selected: _from == p.from && _to == p.to,
            onSelected: (_) {
              setState(() {
                _from = p.from;
                _to = p.to;
              });
              _load();
            },
          ),
        ActionChip(
          avatar: const Icon(Icons.date_range, size: 18),
          label: Text(_from == _to ? _from : '$_from ← $_to'),
          onPressed: _pickRange,
        ),
      ],
    );
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: DateTime.tryParse(_from) ?? now,
        end: DateTime.tryParse(_to) ?? now,
      ),
    );
    if (picked == null) return;
    setState(() {
      _from = reportDate(picked.start);
      _to = reportDate(picked.end);
    });
    await _load();
  }

  Widget _taxLine(ReportData d) {
    final s = d.summary;
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الضريبة والتقريب', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          _kv('الإجمالي قبل الخصم', _money(s.subtotal)),
          _kv('خصم العروض', _money(s.offers)),
          _kv('إجمالي الخصم', _money(s.discount)),
          _kv('الضريبة', _money(s.tax)),
          _kv('فرق التقريب', _money(s.rounding)),
          _kv('الإجمالي المدفوع', _money(s.total), bold: true),
        ],
      ),
    );
  }

  Widget _kv(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
          Text(value,
              style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        ],
      ),
    );
  }

  List<Widget> _reportBody(ReportData d) {
    return [
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.7,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          _stat('المبيعات', d.summary.total, '${d.summary.invoices} فاتورة'),
          _stat('مجمل الربح', d.grossProfit, 'تكلفة ${_money(d.cogs)}'),
          _stat('المصروفات', d.expenses,
              _allBranches ? '' : 'المصروفات غير المسندة لفرع مش داخلة في فلتر الفرع'),
          _stat('صافي تقريبي', d.net, '', accent: true),
        ],
      ),
      const SizedBox(height: 10),
      // الضريبة والتقريب وخصم العروض — نفس أرقام السيرفر بالظبط.
      _taxLine(d),
      const SizedBox(height: 12),
      _methodBreakdown(d.summary),
      const SizedBox(height: 12),
      _section('الأصناف وتصنيف ABC', [
        for (final p in d.top)
          _row([
            _chip(p.cls),
            Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text('${_qty(p.qty)} · ${_money(p.revenue)} · ربح ${_money(p.profit)}',
                style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
          ]),
      ], empty: 'مفيش مبيعات في الفترة دي'),
      _section('الربح بالتشغيلة', [
        for (final p in d.byBatch)
          _row([
            Expanded(child: Text('${p.name} — تشغيلة ${p.batchNo.isEmpty ? "—" : p.batchNo}',
                maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text('${_qty(p.qty)} · ربح ${_money(p.profit)}',
                style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
          ]),
      ], empty: 'مفيش بيانات تشغيلات'),
      _section('رواكد (مفيش بيع ٩٠ يوم)', [
        for (final p in d.dead)
          _row([
            Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text('مخزون ${_qty(p.stock)} · ${p.lastSale.isEmpty ? "لم يُبع" : p.lastSale}',
                style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
          ]),
      ], empty: 'مفيش رواكد'),
      _section('أقرب صلاحيات', [
        for (final p in d.expiry)
          _row([
            Expanded(child: Text('${p.name} — ${p.batchNo}', maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text('${p.expiryDate} · ${_qty(p.qty)}',
                style: const TextStyle(fontSize: 12, color: PharmColors.warn)),
          ]),
      ], empty: 'مفيش صلاحيات قريبة'),
      _section('حركة المخزون', [
        for (final m in d.movements.take(40))
          _row([
            Expanded(child: Text(m.productName, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text('${_movementLabel(m.type)} ${_qty(m.qty)} · ${m.createdAt}',
                style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
          ]),
      ], empty: 'مفيش حركة مخزون'),
      const SizedBox(height: 20),
    ];
  }

  Widget _stat(String label, double value, String note, {bool accent = false}) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
          const SizedBox(height: 4),
          Text(_money(value),
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: accent ? PharmColors.primary : PharmColors.ink)),
          if (note.isNotEmpty)
            Text(note, style: const TextStyle(fontSize: 11, color: PharmColors.muted)),
        ],
      ),
    );
  }

  Widget _methodBreakdown(ReportSummary s) {
    final items = [
      ['كاش', s.cash],
      ['كارت', s.card],
      ['محفظة', s.wallet],
      ['آجل', s.credit],
      ['تأمين', s.insurance],
      ['خصم', s.discount],
    ];
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        children: [
          for (final item in items)
            Text('${item[0]}: ${_money(item[1] as double)}',
                style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children, {required String empty}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 8),
            if (children.isEmpty)
              Text(empty, style: const TextStyle(fontSize: 12, color: PharmColors.muted))
            else
              ...children,
          ],
        ),
      ),
    );
  }

  Widget _row(List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: children),
    );
  }

  Widget _chip(String label) {
    return Container(
      margin: const EdgeInsetsDirectional.only(end: 8),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: PharmColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: PharmColors.primary)),
    );
  }

  String _movementLabel(String type) {
    switch (type) {
      case 'sale':
        return 'بيع';
      case 'return':
        return 'مرتجع';
      case 'transfer_in':
        return 'تحويل داخل';
      case 'transfer_out':
        return 'تحويل خارج';
      case 'purchase':
        return 'شراء';
      case 'stocktake':
        return 'جرد';
      default:
        return type.isEmpty ? 'حركة' : type;
    }
  }

  String _money(double v) => '${v.toStringAsFixed(2)} ج.م';

  String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}
