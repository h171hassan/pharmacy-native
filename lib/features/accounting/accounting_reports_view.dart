import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../widgets/common.dart';

/// تقارير الحسابات: أرباح وخسائر، ميزانية عمومية، حركة الخزينة، أعمار الذمم،
/// دفتر أستاذ حساب، وفحص سلامة الدفاتر. كلها قراءة من القيود.
class AccountingReportsView extends StatefulWidget {
  const AccountingReportsView({super.key, required this.api});

  final ApiClient api;

  @override
  State<AccountingReportsView> createState() => _AccountingReportsViewState();
}

class _AccountingReportsViewState extends State<AccountingReportsView> {
  String _report = 'pnl';
  DateTime _from = DateTime.now().copyWith(day: 1);
  DateTime _to = DateTime.now();
  String _accountCode = '';
  Map<String, dynamic>? _data;
  bool _loading = false;
  String? _error;

  static List<(String, String)> get _reports => [
    ('pnl', tr('الأرباح والخسائر')),
    ('balance', tr('الميزانية العمومية')),
    ('cashbook', tr('حركة الخزينة')),
    ('aging', tr('أعمار الذمم')),
    ('ledger', tr('دفتر أستاذ حساب')),
    ('check', tr('فحص سلامة الدفاتر')),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  String _date(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final Map<String, dynamic> res;
      switch (_report) {
        case 'balance':
          res = await widget.api.raw('GET', '/api/accounting/balance-sheet?as_of=${_date(_to)}');
        case 'cashbook':
          res = await widget.api.raw('GET', '/api/accounting/cashbook?from=${_date(_from)}&to=${_date(_to)}');
        case 'aging':
          res = await widget.api.raw('GET', '/api/accounting/aging');
        case 'ledger':
          res = await widget.api
              .raw('GET', '/api/accounting/ledger?account_code=$_accountCode&from=${_date(_from)}&to=${_date(_to)}');
        case 'check':
          res = await widget.api.raw('GET', '/api/accounting/check');
        default:
          res = await widget.api.raw('GET', '/api/accounting/pnl?from=${_date(_from)}&to=${_date(_to)}');
      }
      if (!mounted) return;
      setState(() {
        _data = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  double _n(Object? v) {
    if (v == null || v == '') return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in _reports)
                ChoiceChip(
                  label: Text(tr(r.$2), style: const TextStyle(fontSize: 11.5)),
                  selected: _report == r.$1,
                  onSelected: (_) {
                    setState(() => _report = r.$1);
                    _load();
                  },
                ),
            ],
          ),
        ),
        if (_report != 'aging' && _report != 'check')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                TextButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _from,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setState(() => _from = picked);
                      _load();
                    }
                  },
                  child: Text('${tr('من')} ${_date(_from)}', style: const TextStyle(fontSize: 11.5)),
                ),
                TextButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _to,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setState(() => _to = picked);
                      _load();
                    }
                  },
                  child: Text('${tr('إلى')} ${_date(_to)}', style: const TextStyle(fontSize: 11.5)),
                ),
                const Spacer(),
                IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 20)),
              ],
            ),
          ),
        if (_report == 'ledger')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              decoration: InputDecoration(
                labelText: tr('كود الحساب'),
                isDense: true,
                suffixIcon: IconButton(onPressed: _load, icon: const Icon(Icons.search_rounded)),
              ),
              onSubmitted: (v) {
                setState(() => _accountCode = v.trim());
                _load();
              },
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Padding(padding: const EdgeInsets.all(16), child: ErrorBanner(_error!))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      children: [
                        Text(tr('الأرقام من الدفاتر المحاسبية مباشرة'),
                            style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                        const SizedBox(height: 8),
                        ..._buildRows(),
                      ],
                    ),
        ),
      ],
    );
  }

  List<Widget> _buildRows() {
    final data = _data ?? const {};
    switch (_report) {
      case 'pnl':
        final revenue = (data['revenue'] as List?) ?? (data['revenues'] as List?) ?? const [];
        final expense = (data['expenses'] as List?) ?? const [];
        return [
          _sectionTitle(tr('الإيرادات')),
          for (final row in revenue.whereType<Map>()) _line((row['name'] ?? row['code']).toString(), _n(row['amount'] ?? row['balance'])),
          _total(tr('إجمالي الإيرادات'), _n(data['total_revenue'] ?? data['revenue_total'])),
          const SizedBox(height: 10),
          _sectionTitle(tr('المصروفات')),
          for (final row in expense.whereType<Map>()) _line('${row['name'] ?? row['code']}', _n(row['amount'] ?? row['balance'])),
          _total(tr('إجمالي المصروفات'), _n(data['total_expense'] ?? data['expense_total'])),
          const SizedBox(height: 10),
          _total(tr('صافي الربح'), _n(data['net_profit'] ?? data['net']), big: true),
        ];
      case 'balance':
        final assets = (data['assets'] as List?) ?? const [];
        final liabilities = (data['liabilities'] as List?) ?? const [];
        final equity = (data['equity'] as List?) ?? const [];
        return [
          _sectionTitle(tr('الأصول')),
          for (final row in assets.whereType<Map>()) _line('${row['name']}', _n(row['balance'] ?? row['amount'])),
          _total(tr('إجمالي الأصول'), _n(data['total_assets'])),
          const SizedBox(height: 10),
          _sectionTitle(tr('الخصوم')),
          for (final row in liabilities.whereType<Map>()) _line('${row['name']}', _n(row['balance'] ?? row['amount'])),
          _sectionTitle(tr('حقوق الملكية')),
          for (final row in equity.whereType<Map>()) _line('${row['name']}', _n(row['balance'] ?? row['amount'])),
          _total(tr('إجمالي الخصوم وحقوق الملكية'),
              _n(data['total_liabilities_equity'] ?? data['total_liabilities'])),
        ];
      case 'cashbook':
        final rows = (data['rows'] as List?) ?? (data['entries'] as List?) ?? const [];
        return [
          for (final row in rows.whereType<Map>())
            PharmCard(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${row['entry_date'] ?? ''} · ${row['description'] ?? row['name'] ?? ''}',
                            style: const TextStyle(fontSize: 12)),
                        if ('${row['ref'] ?? ''}'.isNotEmpty)
                          Text('${tr('مرجع')}: ${row['ref']}', style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
                      ],
                    ),
                  ),
                  Text(
                    _n(row['debit']) != 0 ? _n(row['debit']).toStringAsFixed(2) : _n(row['credit']).toStringAsFixed(2),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          _total(tr('الرصيد'), _n(data['balance'] ?? data['closing_balance'])),
        ];
      case 'aging':
        final rows = (data['rows'] as List?) ?? (data['customers'] as List?) ?? const [];
        return [
          for (final row in rows.whereType<Map>())
            _line((row['name'] ?? row['customer_name'] ?? '').toString(), _n(row['balance'] ?? row['amount'])),
          _total(tr('الإجمالي'), _n(data['total'])),
        ];
      case 'ledger':
        final rows = (data['rows'] as List?) ?? (data['entries'] as List?) ?? const [];
        if (rows.isEmpty) return [Center(child: Text(tr('اكتب كود الحساب وابحث')))];
        return [
          for (final row in rows.whereType<Map>())
            _line('${row['entry_date'] ?? ''} · ${row['description'] ?? ''}',
                _n(row['debit']) - _n(row['credit'])),
          _total(tr('الرصيد'), _n(data['balance'])),
        ];
      case 'check':
        final issues = (data['issues'] as List?) ?? (data['problems'] as List?) ?? const [];
        return [
          if (issues.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('الدفاتر سليمة — مفيش فروقات'),
                  style: const TextStyle(color: PharmColors.primary)),
            ),
          for (final issue in issues.whereType<Map>())
            PharmCard(
              padding: const EdgeInsets.all(10),
              child: Text('${issue['message'] ?? issue['description'] ?? issue}',
                  style: const TextStyle(fontSize: 12)),
            ),
        ];
      default:
        return [Text(_data.toString())];
    }
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      );

  Widget _line(String label, double value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
            Text(value.toStringAsFixed(2), style: const TextStyle(fontSize: 12.5)),
          ],
        ),
      );

  Widget _total(String label, double value, {bool big = false}) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: big ? 14 : 12.5)),
            const Spacer(),
            Text(value.toStringAsFixed(2),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: big ? 15 : 12.5)),
          ],
        ),
      );
}
