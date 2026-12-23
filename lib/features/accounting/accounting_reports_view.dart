import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/amount_reader.dart';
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
  final TextEditingController _codeCtrl = TextEditingController();
  List<Map<String, dynamic>> _accounts = const [];
  Map<String, dynamic>? _data;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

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
    // دفتر الأستاذ محتاج حساب محدد — من غير كود مفيش طلب أصلًا.
    if (_report == 'ledger') {
      await _loadAccounts();
      if (!mounted) return;
      if (_accountCode.trim().isEmpty) {
        setState(() {
          _data = null;
          _loading = false;
        });
        return;
      }
    }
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
              .raw('GET',
                  '/api/accounting/ledger?account_code=${Uri.encodeQueryComponent(_accountCode.trim())}&from=${_date(_from)}&to=${_date(_to)}');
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

  /// دليل الحسابات لاختيار حساب الأستاذ منه (من نفس `/api/accounting`).
  Future<void> _loadAccounts() async {
    if (_accounts.isNotEmpty) return;
    try {
      final res = await widget.api.raw('GET', '/api/accounting');
      final raw = res['accounts'];
      final rows = (raw is List ? raw : const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) => '${e['code'] ?? ''}'.trim().isNotEmpty)
          .toList();
      if (!mounted) return;
      setState(() => _accounts = rows);
    } catch (_) {
      // مفيش دليل حسابات — بنرجع لخانة الكود اليدوية.
    }
  }

  /// قراءة آمنة لأي قايمة من رد السيرفر: list، أو map (بناخد قيمه)، أو null.
  static List<Map> _list(Object? v) {
    if (v is List) return v.whereType<Map>().toList();
    if (v is Map) {
      return v.values.whereType<Map>().toList();
    }
    return const [];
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
            child: _accounts.isEmpty
                // مفيش دليل حسابات من السيرفر: خانة كود يدوية، والزرار بيبحث
                // بالكود اللي مكتوب فعلًا (مش بالكود القديم).
                ? TextField(
                    controller: _codeCtrl,
                    decoration: InputDecoration(
                      labelText: tr('كود الحساب'),
                      isDense: true,
                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() => _accountCode = _codeCtrl.text.trim());
                          _load();
                        },
                        icon: const Icon(Icons.search_rounded),
                      ),
                    ),
                    onSubmitted: (v) {
                      setState(() => _accountCode = v.trim());
                      _load();
                    },
                  )
                // فيه دليل حسابات: يختار الحساب من القايمة بدل ما يحفظ الكود.
                : DropdownButtonFormField<String>(
                    initialValue: _accounts.any((a) => '${a['code']}' == _accountCode)
                        ? _accountCode
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('اختار الحساب'), isDense: true),
                    items: [
                      for (final acc in _accounts)
                        DropdownMenuItem(
                          value: '${acc['code']}',
                          child: Text('${acc['code']} · ${acc['name'] ?? ''}',
                              style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      setState(() => _accountCode = (v ?? '').trim());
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
                        ..._safeRows(),
                      ],
                    ),
        ),
      ],
    );
  }

  /// سطور التقرير مع حماية كاملة: أي شكل رد غلط أو استثناء بيتحول لرسالة،
  /// والرد الفاضي بيتحول لـ empty state — مفيش شاشة بيضاء أبدًا.
  ///
  /// أي رقم ناقص أو مش مفهوم من السيرفر بيتعرض «—» وبيطلع تحذير بالحقول،
  /// مش بيتحول صفر في صمت.
  List<Widget> _safeRows() {
    final data = _data;
    if (data == null || data.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Icon(Icons.inbox_outlined, size: 34, color: PharmColors.mutedOf(context)),
              const SizedBox(height: 8),
              Text(tr('مفيش حركات في الفترة دي'), style: TextStyle(color: PharmColors.mutedOf(context))),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(tr('تحديث')),
              ),
            ],
          ),
        ),
      ];
    }
    final reader = AmountReader();
    try {
      final rows = _buildRows(reader);
      return [
        if (reader.warning != null) _warning(reader.warning!),
        ...rows,
      ];
    } catch (e) {
      return [
        ErrorBanner(trf('تعذر عرض التقرير ({error}).', {'error': '$e'})),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: Text(tr('تحديث')),
        ),
      ];
    }
  }

  Widget _warning(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: PharmColors.warn.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: PharmColors.warn.withValues(alpha: 0.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.report_problem_outlined, size: 16, color: PharmColors.warn),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(text, style: const TextStyle(fontSize: 11.5, color: PharmColors.warn))),
            ],
          ),
        ),
      );

  List<Widget> _buildRows(AmountReader r) {
    final data = _data ?? const {};
    switch (_report) {
      case 'pnl':
        final revenue = _list(data['revenue'] ?? data['revenues']);
        final expense = _list(data['expenses']);
        return [
          _sectionTitle(tr('الإيرادات')),
          for (final row in revenue)
            _line('${row['name'] ?? row['code'] ?? '—'}',
                r.read(row['amount'] ?? row['balance'], '${tr('الإيرادات')}: ${row['name'] ?? row['code'] ?? ''}')),
          _total(tr('إجمالي الإيرادات'),
              r.orZero(data['total_revenue'] ?? data['revenue_total'], tr('إجمالي الإيرادات'))),
          const SizedBox(height: 10),
          _sectionTitle(tr('المصروفات')),
          for (final row in expense)
            _line('${row['name'] ?? row['code'] ?? '—'}',
                r.read(row['amount'] ?? row['balance'], '${tr('المصروفات')}: ${row['name'] ?? row['code'] ?? ''}')),
          _total(tr('إجمالي المصروفات'),
              r.orZero(data['total_expense'] ?? data['expense_total'], tr('إجمالي المصروفات'))),
          const SizedBox(height: 10),
          _total(tr('صافي الربح'), r.read(data['net_profit'] ?? data['net'], tr('صافي الربح')), big: true),
        ];
      case 'balance':
        final assets = _list(data['assets']);
        final liabilities = _list(data['liabilities']);
        final equity = _list(data['equity']);
        return [
          _sectionTitle(tr('الأصول')),
          for (final row in assets)
            _line('${row['name'] ?? '—'}',
                r.read(row['balance'] ?? row['amount'], '${tr('الأصول')}: ${row['name'] ?? ''}')),
          _total(tr('إجمالي الأصول'), r.read(data['total_assets'], tr('إجمالي الأصول'))),
          const SizedBox(height: 10),
          _sectionTitle(tr('الخصوم')),
          for (final row in liabilities)
            _line('${row['name'] ?? '—'}',
                r.read(row['balance'] ?? row['amount'], '${tr('الخصوم')}: ${row['name'] ?? ''}')),
          _sectionTitle(tr('حقوق الملكية')),
          for (final row in equity)
            _line('${row['name'] ?? '—'}',
                r.read(row['balance'] ?? row['amount'], '${tr('حقوق الملكية')}: ${row['name'] ?? ''}')),
          _total(tr('إجمالي الخصوم وحقوق الملكية'),
              r.read(data['total_liabilities_equity'] ?? data['total_liabilities'],
                  tr('إجمالي الخصوم وحقوق الملكية'))),
        ];
      case 'cashbook':
        final rows = _list(data['rows'] ?? data['entries']);
        return [
          for (final row in rows) _cashLine(row, r),
          _total(tr('الرصيد'), r.read(data['balance'] ?? data['closing_balance'], tr('الرصيد'))),
        ];
      case 'aging':
        final rows = _list(data['rows'] ?? data['customers']);
        return [
          for (final row in rows)
            _line('${row['name'] ?? row['customer_name'] ?? '—'}',
                r.read(row['balance'] ?? row['amount'], tr('أعمار الذمم'))),
          _total(tr('الإجمالي'), r.read(data['total'], tr('الإجمالي'))),
        ];
      case 'ledger':
        if (_accountCode.trim().isEmpty) {
          return [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text(tr('اختار حساب من القايمة الأول'))),
            ),
          ];
        }
        final rows = _list(data['rows'] ?? data['entries']);
        final accountName = '${data['account_name'] ?? data['name'] ?? ''}'.trim();
        if (rows.isEmpty) {
          return [
            if (accountName.isNotEmpty) _sectionTitle(accountName),
            Center(child: Text(tr('مفيش حركات للحساب ده في الفترة دي'))),
          ];
        }
        return [
          if (accountName.isNotEmpty) _sectionTitle(accountName),
          for (final row in rows)
            _line('${row['entry_date'] ?? ''} · ${row['description'] ?? ''}', _ledgerValue(row, r)),
          _total(tr('الرصيد'), r.read(data['balance'], tr('الرصيد'))),
        ];
      case 'check':
        final issues = _list(data['issues'] ?? data['problems']);
        return [
          if (issues.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('الدفاتر سليمة — مفيش فروقات'),
                  style: const TextStyle(color: PharmColors.primary)),
            ),
          for (final issue in issues)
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

  /// قيمة سطر الأستاذ = مدين − دائن (اصطلاح التطبيق)، و«—» لو أي رقم مش مقروء.
  double? _ledgerValue(Map row, AmountReader r) {
    final debit = r.read(row['debit'], '${tr('مدين')}: ${row['entry_date'] ?? ''}');
    final credit = r.read(row['credit'], '${tr('دائن')}: ${row['entry_date'] ?? ''}');
    if (debit == null || credit == null) return null;
    return debit - credit;
  }

  /// سطر حركة الخزينة: بيوضّح هل ده قبض (مدين) ولا صرف (دائن) وبإشارته.
  Widget _cashLine(Map row, AmountReader r) {
    final debit = r.read(row['debit'], '${tr('قبض')}: ${row['entry_date'] ?? ''}');
    final credit = r.read(row['credit'], '${tr('صرف')}: ${row['entry_date'] ?? ''}');
    final isReceipt = (debit ?? 0) != 0;
    final isPayment = (credit ?? 0) != 0;
    final value = isReceipt ? debit : (isPayment ? credit : null);
    final color = isPayment ? PharmColors.danger : PharmColors.primary;
    final label = isReceipt
        ? tr('قبض')
        : isPayment
            ? tr('صرف')
            : tr('بدون مبلغ');
    return PharmCard(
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
                  Text('${tr('مرجع')}: ${row['ref']}',
                      style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(label, style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 6),
          Text(
            value == null
                ? '—'
                : '${isPayment ? '−' : '+'}${value.toStringAsFixed(2)}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      );

  Widget _line(String label, double? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
            Text(AmountReader.format(value), style: const TextStyle(fontSize: 12.5)),
          ],
        ),
      );

  Widget _total(String label, double? value, {bool big = false}) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: big ? 14 : 12.5)),
            const Spacer(),
            Text(AmountReader.format(value),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: big ? 15 : 12.5)),
          ],
        ),
      );
}
