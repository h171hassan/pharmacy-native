import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/report_models.dart';
import '../../data/report_repository.dart';
import '../../data/stocktake_repository.dart';
import '../../widgets/common.dart';
import 'stocktake_view.dart';

/// المرحلة ٩: التقارير والجرد.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    this.reports,
    this.stocktake,
    this.branchId,
    this.branchName = '',
    this.role = '',
  });

  final ReportRepository? reports;
  final StocktakeRepository? stocktake;

  /// فرع الموظف الحالي — التقرير بيتفلتر بيه افتراضيًا.
  final int? branchId;
  final String branchName;

  /// دور المستخدم — بيحدد مين يعتمد الجرد.
  final String role;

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

  /// صافي الربح من دفتر الأستاذ (مصدر واحد) — التطبيق مابيحسبهوش بنفسه.
  double? _ledgerNet;
  String? _ledgerNetError;
  /// هل السيرفر فلتر دفتر الأستاذ بالفرع؟ null = مش قادر أحدد.
  bool? _ledgerNetByBranch;

  /// فلتر فرع شغال ورقم الأستاذ زي رقم كل الفروع → الرقم مش مفلتر.
  bool get _ledgerNotBranchFiltered => !_allBranches && _ledgerNetByBranch == false;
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
      // صفر/صافي فترة قديمة ممنوع يفضل معروض مع نطاق جديد أو مع تقرير
      // مخزّن — بنمسح أرقام دفتر الأستاذ مع كل تحميل.
      _ledgerNet = null;
      _ledgerNetError = null;
      _ledgerNetByBranch = null;
    });
    try {
      final data = await _repo.fetch(from: _from, to: _to, branchId: _allBranches ? null : widget.branchId);
      final net = await _repo.ledgerNet(
          from: _from, to: _to, branchId: _allBranches ? null : widget.branchId);
      if (!mounted) return;
      setState(() {
        _data = data;
        _ledgerNet = net.net;
        _ledgerNetError = net.error;
        _ledgerNetByBranch = net.branchFiltered;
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
          _error = trf('مش قادر أجيب تقرير جديد ({error}). اللي تحت آخر نسخة محفوظة.',
              {'error': _short(e)});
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
          title: Text(tr('التقارير والجرد')),
          bottom: TabBar(
            controller: _tabs,
            tabs: [Tab(text: tr('التقارير')), Tab(text: tr('الجرد'))],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _reportsTab(),
            StocktakeView(repository: _stockRepo, role: widget.role),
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
                  label: Text(tr('حاول تجيب تقرير جديد')),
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
            label: Text(_allBranches ? tr('كل الفروع') : (widget.branchName.isEmpty ? tr('فرعي') : widget.branchName)),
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
          Text(tr('الضريبة والتقريب'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          _kv(tr('الإجمالي قبل الخصم'), _money(s.subtotal)),
          _kv(tr('خصم العروض'), _money(s.offers)),
          _kv(tr('إجمالي الخصم'), _money(s.discount)),
          _kv(tr('الضريبة'), _money(s.tax)),
          _kv(tr('فرق التقريب'), _money(s.rounding)),
          _kv(tr('الإجمالي المدفوع'), _money(s.total), bold: true),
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
      // Wrap بدل GridView.count: الـaspect ratio كان بيثبّت ارتفاع الكارت (97px
      // على 360) والنص العربي محتاج 119px فبيطلع overflow سفلي 22px.
      LayoutBuilder(
        builder: (context, constraints) {
          final cellWidth = (constraints.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final card in _statCards(d))
                SizedBox(width: cellWidth, child: card),
            ],
          );
        },
      ),
      ..._reportSections(d),
    ];
  }

  List<Widget> _statCards(ReportData d) => [
          _stat(tr('المبيعات'), d.summary.total,
              trf('{count} فاتورة', {'count': d.summary.invoices})),
          _stat(tr('مجمل الربح'), d.profitLedger ?? d.grossProfit,
              trf('تكلفة {amount}', {'amount': _money(d.cogs)})),
          // إجمالي الأستاذ **شامل** تكلفة البضاعة (5010)، فبيتسمى باسمه.
          _stat(
              d.expensesLedger == null
                  ? tr('المصروفات')
                  : tr('إجمالي المصروفات (شامل تكلفة البضاعة)'),
              d.expensesLedger ?? d.expenses,
              _allBranches ? '' : tr('المصروفات غير المسندة لفرع مش داخلة في فلتر الفرع')),
          // الربح من دفتر الأستاذ بس — مفيش رقم تاني محسوب في التطبيق.
          // لو فلتر فرع شغال ودفتر الأستاذ رجّع نفس رقم كل الفروع، الرقم
          // بيتعرض بتحذير صريح إنه لكل الفروع — مش كأنه صافي الفرع.
          _stat(
              _ledgerNotBranchFiltered
                  ? tr('صافي الربح (كل الفروع)')
                  : tr('صافي الربح (من الأستاذ)'),
              _ledgerNet ?? d.net ?? double.nan,
              _ledgerNotBranchFiltered
                  ? tr('الرقم لكل الفروع — دفتر الأستاذ مش بيرجّع فلتر الفرع')
                  : ((_ledgerNet ?? d.net) == null
                      ? (_ledgerNetError == null
                          ? tr('بيتجيب من دفتر الأستاذ')
                          : tr('مش متاح — دفتر الأستاذ مش راجع صافي الربح'))
                      : ''),
              accent: true),
  ];

  List<Widget> _reportSections(ReportData d) => [
      const SizedBox(height: 10),
      // الضريبة والتقريب وخصم العروض — نفس أرقام السيرفر بالظبط.
      _taxLine(d),
      const SizedBox(height: 12),
      _methodBreakdown(d.summary),
      const SizedBox(height: 12),
      _section(tr('الأصناف وتصنيف ABC'), [
        for (final p in d.top)
          _row([
            _chip(p.cls),
            Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text(
                trf('{qty} · {revenue} · ربح {profit}', {
                  'qty': _qty(p.qty),
                  'revenue': _money(p.revenue),
                  'profit': _money(p.profit),
                }),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          ]),
      ], empty: tr('مفيش مبيعات في الفترة دي')),
      _section(tr('الربح بالتشغيلة'), [
        for (final p in d.byBatch)
          _row([
            Expanded(child: Text(trf('{name} · تشغيلة {batch}',
                {'name': p.name, 'batch': p.batchNo.isEmpty ? '—' : p.batchNo}),
                maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text(trf('{qty} · ربح {profit}', {'qty': _qty(p.qty), 'profit': _money(p.profit)}),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          ]),
      ], empty: tr('مفيش بيانات تشغيلات')),
      _section(tr('رواكد (مفيش بيع ٩٠ يوم)'), [
        for (final p in d.dead)
          _row([
            Expanded(child: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text(
                trf('مخزون {stock} · {last}', {
                  'stock': _qty(p.stock),
                  'last': p.lastSale.isEmpty ? tr('لم يُبع') : p.lastSale,
                }),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          ]),
      ], empty: tr('مفيش رواكد')),
      _section(tr('أقرب صلاحيات'), [
        for (final p in d.expiry)
          _row([
            Expanded(child: Text('${p.name} — ${p.batchNo}', maxLines: 2, overflow: TextOverflow.ellipsis)),
            Text('${p.expiryDate} · ${_qty(p.qty)}',
                style: TextStyle(fontSize: 12, color: PharmColors.warnOf(context))),
          ]),
      ], empty: tr('مفيش صلاحيات قريبة')),
      _section(tr('حركة المخزون'), [
        for (final m in d.movements.take(40))
          _row([
            Expanded(child: Text(m.productName, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text('${_movementLabel(m.type)} ${_qty(m.qty)} · ${m.createdAt}',
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          ]),
      ], empty: tr('مفيش حركة مخزون')),
      const SizedBox(height: 20),
    ];

  Widget _stat(String label, double value, String note, {bool accent = false}) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          const SizedBox(height: 4),
          Text(value.isNaN ? '—' : _money(value),
              style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: accent ? PharmColors.primaryOf(context) : PharmColors.ink)),
          if (note.isNotEmpty)
            Text(note, style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
        ],
      ),
    );
  }

  Widget _methodBreakdown(ReportSummary s) {
    final items = [
      [tr('كاش'), s.cash],
      [tr('كارت'), s.card],
      [tr('محفظة'), s.wallet],
      [tr('آجل'), s.credit],
      [tr('تأمين'), s.insurance],
      [tr('خصم'), s.discount],
    ];
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        children: [
          for (final item in items)
            Text('${item[0]}: ${_money(item[1] as double)}',
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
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
            SizedBox(height: 8),
            if (children.isEmpty)
              Text(empty, style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)))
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
        color: PharmColors.primaryOf(context).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: PharmColors.primaryOf(context))),
    );
  }

  String _movementLabel(String type) {
    switch (type) {
      case 'sale':
        return tr('بيع');
      case 'return':
        return tr('مرتجع');
      case 'transfer_in':
        return tr('تحويل داخل');
      case 'transfer_out':
        return tr('تحويل خارج');
      case 'purchase':
        return tr('شراء');
      case 'stocktake':
        return tr('جرد');
      default:
        return type.isEmpty ? tr('حركة') : type;
    }
  }

  String _money(double v) => trf('{amount} ج.م', {'amount': v.toStringAsFixed(2)});

  String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}
