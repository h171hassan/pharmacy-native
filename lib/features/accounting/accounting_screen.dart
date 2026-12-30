import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/permissions.dart';
import '../../data/amount_reader.dart';
import '../../data/api_client.dart';
import '../../data/opening_repository.dart';
import '../../widgets/common.dart';
import 'journal_entry_screen.dart';
import 'opening_balances_screen.dart';
import 'accounting_reports_view.dart';

/// الحسابات العامة (للمالك/المدير): دليل الحسابات، ميزان المراجعة، دفتر اليومية.
/// القراءة من /api/accounting، والإضافة (حساب جديد / قيد يومية) بتبعت
/// لـ /api/accounting/accounts و /api/accounting/entries، ولو السيرفر
/// مش مدعّم بيهم بتبان رسالة بالسبب بدل شاشة فاضية.
class AccountingScreen extends StatefulWidget {
  const AccountingScreen({super.key, this.api, this.role = 'owner'});

  final ApiClient? api;
  final String role;

  @override
  State<AccountingScreen> createState() => _AccountingScreenState();
}

class _AccountingScreenState extends State<AccountingScreen> {
  ApiClient? _api;
  List<Map<String, dynamic>> _accounts = const [];
  List<Map<String, dynamic>> _trial = const [];
  List<Map<String, dynamic>> _entries = const [];
  bool _loading = true;
  String? _error;

  bool get _allowed => Permissions.seesAccounting(widget.role);

  @override
  void initState() {
    super.initState();
    if (_allowed) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = _api ??= widget.api ?? await ApiClient.fromSettings();
      final res = await api.raw('GET', '/api/accounting');
      if (!mounted) return;
      setState(() {
        _accounts = ((res['accounts'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _trial = ((res['trial'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _entries = ((res['entries'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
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
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('الحسابات العامة'))),
          body: Center(child: Text(tr('الحسابات للمالك والمدير فقط.'))),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 5,
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('الحسابات العامة')),
            actions: [
              IconButton(
                tooltip: tr('قيد يدوي'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const JournalEntryScreen()),
                ),
                icon: const Icon(Icons.post_add_rounded),
              ),
              IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded), tooltip: tr('تحديث')),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
              Tab(text: tr('ميزان المراجعة')),
              Tab(text: tr('دليل الحسابات')),
              Tab(text: tr('دفتر اليومية')),
              Tab(text: tr('التقارير')),
              Tab(text: tr('الأرصدة الافتتاحية')),
            ]),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Padding(padding: const EdgeInsets.all(16), child: ErrorBanner(_error!))
                  : TabBarView(children: [
                      _trialTab(),
                      _accountsTab(),
                      _entriesTab(),
                      _reportsTab(),
                      OpeningBalancesScreen(
                        repository: OpeningRepository(api: _api),
                      ),
                    ]),
        ),
      ),
    );
  }

  Widget _reportsTab() {
    final api = _api;
    if (api == null) return Center(child: Text(tr('محتاج اتصال بالسيرفر')));
    return AccountingReportsView(api: api);
  }

  Widget _trialTab() {
    if (_trial.isEmpty) {
      return EmptyState(tr('مفيش بيانات'), icon: Icons.balance_outlined, hint: tr('ميزان المراجعة بيتكوّن من القيود'), onRefresh: _load);
    }
    final reader = AmountReader();
    // كل حساب ليه أي رصيد بيظهر — مفيش صف بيتخفي لأن مدينه ودائنه صفر.
    final rows = [
      for (final row in _trial)
        if (reader.orZero(row['debit'], tr('مدين')) != 0 ||
            reader.orZero(row['credit'], tr('دائن')) != 0 ||
            reader.orZero(row['signed_balance'] ?? row['balance'], tr('الرصيد')) != 0)
          row,
    ];
    var totalDebit = 0.0;
    var totalCredit = 0.0;
    for (final row in rows) {
      totalDebit += reader.orZero(row['debit'], tr('مدين'));
      totalCredit += reader.orZero(row['credit'], tr('دائن'));
    }
    final gap = double.parse((totalDebit - totalCredit).toStringAsFixed(2));
    final balanced = gap.abs() < 0.005;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (reader.warning != null) _warnBox(reader.warning!),
        if (!balanced)
          _warnBox(trf('المدين مش مساوي للدائن — الفرق {amount} ج.م', {
            'amount': gap.abs().toStringAsFixed(2),
          }))
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline_rounded, size: 16, color: PharmColors.primaryOf(context)),
                const SizedBox(width: 6),
                Text(tr('المدين = الدائن — الدفاتر متوازنة'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.primaryOf(context))),
              ],
            ),
          ),
        for (final row in rows)
          PharmCard(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${row['code']} · ${row['name']}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text(_typeLabel('${row['type']}'),
                          style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${tr('مدين')} ${reader.text(row['debit'], tr('مدين'))}',
                        style: const TextStyle(fontSize: 11.5)),
                    Text('${tr('دائن')} ${reader.text(row['credit'], tr('دائن'))}',
                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                    Text(reader.text(row['signed_balance'] ?? row['balance'], tr('الرصيد')),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        PharmCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                        '${tr('مدين')} ${totalDebit.toStringAsFixed(2)} · ${tr('دائن')} ${totalCredit.toStringAsFixed(2)}',
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (!balanced)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    trf('فرق غير متوازن: {amount} ج.م — راجع القيود قبل ما تعتمد أي تقرير.', {
                      'amount': gap.abs().toStringAsFixed(2),
                    }),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.dangerOf(context), fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _warnBox(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: PharmColors.warnOf(context).withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: PharmColors.warnOf(context).withValues(alpha: 0.4)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.report_problem_outlined, size: 16, color: PharmColors.warnOf(context)),
              const SizedBox(width: 6),
              Expanded(child: Text(text, style: TextStyle(fontSize: 11.5, color: PharmColors.warnOf(context)))),
            ],
          ),
        ),
      );

  String _typeLabel(String type) => switch (type) {
        'asset' => tr('أصول'),
        'liability' => tr('خصوم'),
        'equity' => tr('حقوق ملكية'),
        'revenue' => tr('إيرادات'),
        'expense' => tr('مصروفات'),
        _ => type,
      };

  Widget _accountsTab() {
    final reader = AmountReader();
    final rows = _accounts;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _accounts.isEmpty
                      ? tr('مفيش حسابات مسجلة على السيرفر لسه.')
                      : trf('{count} حساب', {'count': '${_accounts.length}'}),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                ),
              ),
              FilledButton.icon(
                // جوه Row: الثيم بيحدد minimumSize بعرض لا نهائي (زرار بعرض
                // الشاشة)، فلازم نتجاوزه هنا وإلا التخطيط يرمي BoxConstraints.
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: _busy ? null : _addAccount,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(tr('إضافة حساب'), style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              // مفيش أرصدة مزيفة: مفيش قايمة حسابات من السيرفر = رسالة واضحة.
              ? EmptyState(tr('مفيش حسابات مسجلة على السيرفر لسه.'),
                  icon: Icons.account_tree_outlined,
                  hint: tr('دليل الحسابات بيتسحب من السيرفر — ضيف حساب أو حدّث.'),
                  onRefresh: _load)
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (reader.warning != null) _warnBox(reader.warning!),
                    for (final acc in rows)
                      ListTile(
                        dense: true,
                        title: Text('${acc['code']} · ${acc['name']}',
                            style: const TextStyle(fontSize: 13)),
                        subtitle: Text(_typeLabel('${acc['type']}'),
                            style: const TextStyle(fontSize: 11)),
                        trailing: Text(
                            reader.text(acc['signed_balance'] ?? acc['balance'],
                                '${acc['code']} · ${tr('الرصيد')}'),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  bool _busy = false;

  /// إضافة حساب جديد — بيبعت للسيرفر ويقول السبب لو المسار مش مدعوم.
  Future<void> _addAccount() async {
    final code = TextEditingController();
    final name = TextEditingController();
    final parent = TextEditingController();
    var type = 'asset';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('إضافة حساب')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: code, decoration: InputDecoration(labelText: tr('الكود'), isDense: true)),
                TextField(controller: name, decoration: InputDecoration(labelText: tr('الاسم'), isDense: true)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: InputDecoration(labelText: tr('النوع'), isDense: true),
                  items: [
                    for (final t in const ['asset', 'liability', 'equity', 'revenue', 'expense'])
                      DropdownMenuItem(value: t, child: Text(_typeLabel(t), style: const TextStyle(fontSize: 12.5))),
                  ],
                  onChanged: (v) => setLocal(() => type = v ?? 'asset'),
                ),
                TextField(
                    controller: parent,
                    decoration: InputDecoration(labelText: tr('الحساب الأب (اختياري)'), isDense: true)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (code.text.trim().isEmpty || name.text.trim().isEmpty) {
      setState(() => _error = tr('الكود والاسم مطلوبين'));
      return;
    }
    setState(() => _busy = true);
    try {
      final api = _api ??= widget.api ?? await ApiClient.fromSettings();
      await api.raw('POST', '/api/accounting/accounts', body: {
        'code': code.text.trim(),
        'name': name.text.trim(),
        'type': type,
        if (parent.text.trim().isNotEmpty) 'parent_code': parent.text.trim(),
      });
      if (!mounted) return;
      setState(() => _error = null);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = trf('مش قادر أضيف الحساب — {error}', {'error': _short(e)}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// قيد يومية يدوي: تاريخ + بيان + سطور، والسيرفر يرفض لو المدين ≠ الدائن.
  Future<void> _addEntry() async {
    final description = TextEditingController();
    // الحسابات من السيرفر بس — مفيش قايمة مكتوبة في الكود.
    final accounts = [
      for (final a in _accounts) '${a['code']} · ${a['name']}',
    ];
    if (accounts.isEmpty) {
      setState(() => _error = tr('مفيش حسابات مسجلة على السيرفر لسه — أضف حساب الأول.'));
      return;
    }
    final debitCode = TextEditingController();
    final creditCode = TextEditingController();
    final amount = TextEditingController();
    var date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('قيد يومية جديد')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                        context: ctx,
                        initialDate: date,
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2100));
                    if (picked != null) setLocal(() => date = picked);
                  },
                  child: Text('${tr('التاريخ')} ${date.toIso8601String().substring(0, 10)}'),
                ),
                TextField(
                    controller: description,
                    decoration: InputDecoration(labelText: tr('البيان'), isDense: true)),
                TextField(
                    controller: debitCode,
                    decoration: InputDecoration(labelText: tr('الحساب المدين'), isDense: true, hintText: accounts.firstOrNull)),
                TextField(
                    controller: creditCode,
                    decoration: InputDecoration(labelText: tr('الحساب الدائن'), isDense: true, hintText: accounts.firstOrNull)),
                TextField(
                    controller: amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('المبلغ'), isDense: true)),
                const SizedBox(height: 6),
                Text(tr('المدين = الدائن بنفس المبلغ — القيد لازم يتوازن.'),
                    style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ القيد'))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final value = double.tryParse(amount.text.trim()) ?? 0;
    final d = debitCode.text.trim();
    final c = creditCode.text.trim();
    if (d.isEmpty || c.isEmpty || value <= 0) {
      setState(() => _error = tr('الحساب المدين والدائن والمبلغ مطلوبين'));
      return;
    }
    setState(() => _busy = true);
    try {
      final api = _api ??= widget.api ?? await ApiClient.fromSettings();
      await api.raw('POST', '/api/accounting/entries', body: {
        'entry_date': date.toIso8601String().substring(0, 10),
        'description': description.text.trim(),
        'lines': [
          {'account_code': d, 'debit': value, 'credit': 0},
          {'account_code': c, 'debit': 0, 'credit': value},
        ],
      });
      if (!mounted) return;
      setState(() => _error = null);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = trf('مش قادر أحفظ القيد — {error}', {'error': _short(e)}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _short(Object e) {
    final text = e.toString().replaceFirst('Exception: ', '');
    return text.length > 140 ? '${text.substring(0, 140)}…' : text;
  }

  Widget _entriesTab() => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(trf('{count} قيد', {'count': '${_entries.length}'}),
                      style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: _busy ? null : _addEntry,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(tr('قيد جديد'), style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                children: [
                  Icon(Icons.inbox_outlined, size: 34, color: PharmColors.mutedOf(context)),
                  const SizedBox(height: 8),
                  Text(tr('مفيش قيود في الفترة دي'), style: TextStyle(color: PharmColors.mutedOf(context))),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(tr('تحديث')),
                  ),
                ],
              ),
            ),
          for (final e in _entries)
            PharmCard(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('${e['code']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                      Text('${e['entry_date']}', style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                    ],
                  ),
                  SizedBox(height: 2),
                  Text('${e['description']}', style: const TextStyle(fontSize: 11.5)),
                  if ('${e['ref'] ?? ''}'.isNotEmpty)
                    Text('${tr('مرجع')}: ${e['ref']}', style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
                  if (e['lines'] is List && (e['lines'] as List).isNotEmpty) ...[
                    const Divider(height: 12),
                    for (final raw in (e['lines'] as List))
                      if (raw is Map)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${raw['account_code']} · ${raw['account_name'] ?? raw['note'] ?? ''}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                              Text(
                                '${_n(raw['debit']) != 0 ? '${tr('مدين')} ${_n(raw['debit']).toStringAsFixed(2)}' : ''}'
                                '${_n(raw['credit']) != 0 ? ' ${tr('دائن')} ${_n(raw['credit']).toStringAsFixed(2)}' : ''}',
                                style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context)),
                              ),
                            ],
                          ),
                        ),
                  ],
                  if (_n(e['total']) != 0)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text('${tr('الإجمالي')} ${_n(e['total']).toStringAsFixed(2)}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 20),
        ],
            ),
          ),
        ],
      );
}
