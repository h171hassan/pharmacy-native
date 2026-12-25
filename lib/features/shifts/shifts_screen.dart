import 'dart:async';

import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/cash_math.dart';
import '../../data/shift_repository.dart';
import '../../widgets/common.dart';

/// الورديات والخزنة والمصروفات.
class ShiftsScreen extends StatefulWidget {
  const ShiftsScreen({
    super.key,
    required this.repository,
    this.userName = '',
    this.branchId,
  });

  final ShiftRepository repository;
  final String userName;
  final int? branchId;

  @override
  State<ShiftsScreen> createState() => _ShiftsScreenState();
}

class _ShiftsScreenState extends State<ShiftsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  Shift? _current;
  List<Shift> _history = const [];
  List<Expense> _expenses = const [];
  double _expensesToday = 0;
  double _cashSales = 0;
  double _cashExpenses = 0;
  bool _loading = true;
  String? _error;
  List<Shift> _remote = const [];
  String? _remoteError;
  bool _remoteLoading = true;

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

  /// سجل ورديات كل الأجهزة/الكاشيرين من السيرفر (`GET /api/shifts`).
  Future<void> _loadRemote() async {
    setState(() {
      _remoteLoading = true;
      _remoteError = null;
    });
    try {
      final rows = await widget.repository.remoteHistory();
      if (!mounted) return;
      setState(() {
        _remote = rows;
        _remoteLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _remoteError = e.toString().replaceFirst('Exception: ', '');
        _remoteLoading = false;
      });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_loadRemote());
    final current = await widget.repository.currentShift();
    final history = await widget.repository.history();
    final expenses = await widget.repository.expenses();
    final today = await widget.repository.expensesToday();
    var sales = 0.0;
    var cashExp = 0.0;
    if (current != null) {
      sales = await widget.repository.cashSalesSince(current.openedAt);
      cashExp = await widget.repository.cashExpensesSince(current.openedAt);
    }
    if (!mounted) return;
    setState(() {
      _current = current;
      _history = history;
      _expenses = expenses;
      _expensesToday = today;
      _cashSales = sales;
      _cashExpenses = cashExp;
      _loading = false;
    });
  }

  double get _expected => _current == null
      ? 0
      : CashMath.expectedCash(
          openingCash: _current!.openingCash, cashSales: _cashSales, cashExpenses: _cashExpenses);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الورديات والخزنة')),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          tabs: [Tab(text: tr('الوردية')), Tab(text: tr('المصروفات'))],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
          : Column(
              children: [
                if (_error != null) Padding(padding: const EdgeInsets.all(12), child: ErrorBanner(_error!)),
                Expanded(
                  child: TabBarView(controller: _tabs, children: [_shiftTab(), _expensesTab()]),
                ),
              ],
            ),
    );
  }

  Widget _shiftTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        if (_current == null)
          PharmCard(
            child: Column(
              children: [
                Icon(Icons.lock_open_rounded, size: 40, color: PharmColors.primaryOf(context)),
                const SizedBox(height: 10),
                Text(tr('مفيش وردية مفتوحة'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 4),
                Text(tr('افتح وردية بعهدة الخزنة عشان تبدأ البيع والمصروفات.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
                const SizedBox(height: 16),
                PrimaryButton(label: tr('فتح وردية'), icon: Icons.lock_open_rounded, onPressed: _openShift),
              ],
            ),
          )
        else
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined, color: PharmColors.primaryOf(context)),
                    const SizedBox(width: 8),
                    Text(tr('وردية مفتوحة'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    const Spacer(),
                    InfoPill(text: _current!.userName.isEmpty ? '—' : _current!.userName, color: PharmColors.primaryOf(context)),
                  ],
                ),
                const Divider(),
                _row(tr('عهدة الفتح'), _current!.openingCash),
                _row(tr('مبيعات كاش'), _cashSales),
                _row(tr('مصروفات كاش'), _cashExpenses),
                _row(tr('المتوقع في الخزنة'), _expected, bold: true),
                const SizedBox(height: 12),
                PrimaryButton(label: tr('إغلاق وعدّ فعلي'), icon: Icons.lock_rounded, onPressed: _closeShift),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Text(tr('آخر الورديات'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 8),
        if (_history.isEmpty)
          Text(tr('مفيش ورديات سابقة'), style: TextStyle(color: PharmColors.mutedOf(context))),
        for (final shift in _history)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PharmColors.lineOf(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(shift.userName.isEmpty ? tr('مستخدم') : shift.userName,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    const Spacer(),
                    InfoPill(
                      text: shift.isOpen ? tr('مفتوحة') : tr('مقفولة'),
                      color: shift.isOpen ? PharmColors.warnOf(context) : PharmColors.primaryOf(context),
                    ),
                  ],
                ),
                SizedBox(height: 4),
                Text(
                    shift.closedAt.isEmpty
                        ? trf('فتح {open}', {'open': _fmt(shift.openedAt)})
                        : trf('فتح {open} · غلق {close}',
                            {'open': _fmt(shift.openedAt), 'close': _fmt(shift.closedAt)}),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                if (shift.expectedCash != null)
                  Text(
                    trf('متوقع {expected} · فعلي {counted} · {diff}', {
                      'expected': shift.expectedCash!.toStringAsFixed(2),
                      'counted': shift.countedCash?.toStringAsFixed(2) ?? '—',
                      'diff': CashMath.differenceLabel(shift.difference ?? 0),
                    }),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(tr('ورديات كل الأجهزة (من السيرفر)'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
            IconButton(
              tooltip: tr('تحديث'),
              onPressed: _remoteLoading ? null : _loadRemote,
              icon: const Icon(Icons.refresh_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (_remoteError != null)
          ErrorBanner(_remoteError!)
        else if (_remoteLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_remote.isEmpty)
          Text(tr('مفيش ورديات على السيرفر'), style: TextStyle(color: PharmColors.mutedOf(context)))
        else
          for (final shift in _remote)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: PharmColors.surfaceOf(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PharmColors.lineOf(context)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(shift.userName.isEmpty ? tr('مستخدم') : shift.userName,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const Spacer(),
                      InfoPill(
                        text: shift.isOpen ? tr('مفتوحة') : tr('مقفولة'),
                        color: shift.isOpen ? PharmColors.warnOf(context) : PharmColors.primaryOf(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                      shift.closedAt.isEmpty
                          ? trf('فتح {open}', {'open': _fmt(shift.openedAt)})
                          : trf('فتح {open} · غلق {close}',
                              {'open': _fmt(shift.openedAt), 'close': _fmt(shift.closedAt)}),
                      style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                  if (shift.expectedCash != null)
                    Text(
                      trf('متوقع {expected} · فعلي {counted} · {diff}', {
                        'expected': shift.expectedCash!.toStringAsFixed(2),
                        'counted': shift.countedCash?.toStringAsFixed(2) ?? '—',
                        'diff': CashMath.differenceLabel(shift.difference ?? 0),
                      }),
                      style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                    ),
                ],
              ),
            ),
      ],
    );
  }

  String _fmt(String iso) => iso.isEmpty ? '—' : iso.replaceFirst('T', ' ').split('.').first;

  Widget _row(String label, double value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
          const Spacer(),
          Text(trf('{amount} ج.م', {'amount': value.toStringAsFixed(2)}),
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
                  fontSize: bold ? 15 : 13,
                  color: bold ? PharmColors.primaryOf(context) : PharmColors.ink)),
        ],
      ),
    );
  }

  Widget _expensesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(
            children: [
              Text(trf('مصروفات النهارده: {amount} ج.م',
                  {'amount': _expensesToday.toStringAsFixed(2)}),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              FilledButton.icon(
                onPressed: _addExpense,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(tr('مصروف')),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
              ),
            ],
          ),
        ),
        Expanded(
          child: _expenses.isEmpty
              ? Center(child: Text(tr('مفيش مصروفات'), style: TextStyle(color: PharmColors.mutedOf(context))))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: _expenses.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final e = _expenses[i];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: PharmColors.lineOf(context)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: PharmColors.mintSoftOf(context),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.receipt_outlined, color: PharmColors.primaryOf(context), size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(e.category, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                Text('${e.methodLabel} · ${_fmt(e.createdAt)}${e.note.isEmpty ? '' : ' · ${e.note}'}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                              ],
                            ),
                          ),
                          Text(trf('{amount} ج.م', {'amount': e.amount.toStringAsFixed(2)}),
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openShift() async {
    final controller = TextEditingController(text: '0');
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('عهدة فتح الخزنة')),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: const InputDecoration(hintText: '0.00'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text.trim()) ?? 0),
            child: Text(tr('فتح')),
          ),
        ],
      ),
    );
    if (value == null) return;
    try {
      await widget.repository.openShift(
        openingCash: value,
        branchId: widget.branchId,
        userName: widget.userName,
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _closeShift() async {
    final controller = TextEditingController(text: _expected.toStringAsFixed(2));
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('العد الفعلي للكاش')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trf('المتوقع: {amount} ج.م', {'amount': _expected.toStringAsFixed(2)}),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text.trim()) ?? 0),
            child: Text(tr('إغلاق')),
          ),
        ],
      ),
    );
    if (value == null) return;
    try {
      final closed = await widget.repository.closeShift(countedCash: value, userName: widget.userName);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trf('اتقفلت. متوقع {expected} · {diff}', {
          'expected': closed.expectedCash?.toStringAsFixed(2) ?? '—',
          'diff': CashMath.differenceLabel(closed.difference ?? 0),
        })),
      ));
      _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  Future<void> _addExpense() async {
    final category = TextEditingController();
    final amount = TextEditingController();
    String method = 'cash';
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('مصروف جديد'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 14),
                FieldLabel(tr('البند')),
                TextField(controller: category, decoration: InputDecoration(hintText: tr('كهربا / إيجار / نظافة'))),
                const SizedBox(height: 12),
                FieldLabel(tr('المبلغ')),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                ),
                const SizedBox(height: 12),
                FieldLabel(tr('طريقة الدفع')),
                Row(
                  children: [
                    for (final m in [('cash', tr('كاش')), ('card', tr('كارت')), ('wallet', tr('محفظة'))])
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          label: Text(m.$2),
                          selected: method == m.$1,
                          onSelected: (_) => setSheetState(() => method = m.$1),
                          selectedColor: PharmColors.primaryOf(context),
                          labelStyle: TextStyle(
                              color: method == m.$1 ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
                          showCheckmark: false,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: tr('حفظ المصروف'),
                  icon: Icons.save_outlined,
                  onPressed: () async {
                    final value = double.tryParse(amount.text.trim()) ?? 0;
                    if (category.text.trim().isEmpty || value <= 0) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        SnackBar(content: Text(tr('اكتب البند والمبلغ'))),
                      );
                      return;
                    }
                    await widget.repository.addExpense(
                      Expense(category: category.text.trim(), amount: value, method: method),
                      userName: widget.userName,
                    );
                    if (ctx.mounted) Navigator.pop(ctx, true);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result == true) _load();
  }
}
