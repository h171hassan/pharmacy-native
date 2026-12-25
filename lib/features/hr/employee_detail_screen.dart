import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/payroll_repository.dart';
import '../../widgets/common.dart';

/// بيانات موظف: راتبه ونسبته وفرعه ومبيعاته + بنود المرتب (جزاء/مكافأة/عمولة/سلفة).
class EmployeeDetailScreen extends StatefulWidget {
  const EmployeeDetailScreen({
    super.key,
    required this.employee,
    required this.period,
    this.payroll,
    this.repository,
  });

  final HrEmployee employee;
  final String period;

  /// صف المرتب لو الشهر متولّد (بيبقى فيه رقم الكشف).
  final PayrollRow? payroll;
  final PayrollRepository? repository;

  @override
  State<EmployeeDetailScreen> createState() => _EmployeeDetailScreenState();
}

class _EmployeeDetailScreenState extends State<EmployeeDetailScreen> {
  late final PayrollRepository _repo = widget.repository ?? PayrollRepository();
  List<SalaryItem> _items = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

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
      final items = await _repo.items(widget.employee.id, widget.period);
      if (!mounted) return;
      setState(() {
        _items = items;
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

  double get _additions => _items.where((i) => i.amount > 0).fold(0.0, (s, i) => s + i.amount);
  double get _deductions => _items.where((i) => i.amount < 0).fold(0.0, (s, i) => s - i.amount);

  @override
  Widget build(BuildContext context) {
    final e = widget.employee;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(e.name)),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _kv(tr('الوظيفة'), e.jobTitle.isNotEmpty ? e.jobTitle : e.role),
                      _kv(tr('الفرع'), e.branchName.isEmpty ? '—' : e.branchName),
                      _kv(tr('الراتب الأساسي'), e.salary.toStringAsFixed(2)),
                      _kv(tr('نسبة العمولة'), '${e.commissionPercent.toStringAsFixed(2)}%'),
                      _kv(tr('مبيعات الشهر'), e.salesMonth.toStringAsFixed(2)),
                      _kv(tr('الشهر'), widget.period),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(tr('بنود المرتب'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _busy ? null : _addItemSheet,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(tr('بند جديد')),
                  ),
                ],
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(tr('مفيش بنود على الشهر ده'),
                      style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
                )
              else
                for (final item in _items) _itemTile(item),
              const SizedBox(height: 8),
              if (_items.isNotEmpty)
                Row(
                  children: [
                    Text('${tr('إضافات')}: ${_additions.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 12, color: PharmColors.primaryOf(context))),
                    const SizedBox(width: 12),
                    Text('${tr('خصومات')}: ${_deductions.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 12, color: PharmColors.dangerOf(context))),
                  ],
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                ErrorBanner(_error!),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : _openSlip,
                icon: const Icon(Icons.description_outlined),
                label: Text(tr('كشف المرتب')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kv(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            SizedBox(width: 110, child: Text(label, style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context)))),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
          ],
        ),
      );

  Widget _itemTile(SalaryItem item) {
    final color = item.amount < 0 ? PharmColors.dangerOf(context) : PharmColors.primaryOf(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        dense: true,
        leading: Icon(item.amount < 0 ? Icons.remove_circle_outline : Icons.add_circle_outline, color: color, size: 20),
        title: Text('${item.kindLabel} — ${item.label}', style: const TextStyle(fontSize: 13)),
        subtitle: Text(
          [
            item.note,
            if (item.pending) tr('مستني المزامنة'),
          ].where((s) => s.isNotEmpty).join(' · '),
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(item.amount.toStringAsFixed(2),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color)),
            IconButton(
              onPressed: _busy ? null : () => _removeItem(item),
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addItemSheet() async {
    final label = TextEditingController();
    final amount = TextEditingController();
    final note = TextEditingController();
    var kind = 'penalty';
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('بند جديد على المرتب'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: kind,
                decoration: InputDecoration(labelText: tr('النوع')),
                items: [
                  DropdownMenuItem(value: 'penalty', child: Text(tr('جزاء'))),
                  DropdownMenuItem(value: 'deduction', child: Text(tr('خصم إداري'))),
                  DropdownMenuItem(value: 'bonus', child: Text(tr('مكافأة'))),
                  DropdownMenuItem(value: 'commission', child: Text(tr('عمولة'))),
                  DropdownMenuItem(value: 'advance', child: Text(tr('سلفة'))),
                ],
                onChanged: (v) => setLocal(() => kind = v ?? kind),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: label,
                decoration: InputDecoration(labelText: tr('السبب / البيان')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: tr('المبلغ')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                decoration: InputDecoration(labelText: tr('ملاحظة (اختياري)')),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
                  const Spacer(),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    final value = double.tryParse(amount.text.trim()) ?? 0;
    if (value <= 0) return;
    setState(() => _busy = true);
    try {
      await _repo.addItem(
        userId: widget.employee.id,
        period: widget.period,
        kind: kind,
        label: label.text.trim().isEmpty ? tr('بند') : label.text.trim(),
        amount: value,
        note: note.text.trim(),
        userName: widget.employee.name,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeItem(SalaryItem item) async {
    // حذف بند من المرتب بيأثر على الصافي — لازم تأكيد قبل الحذف.
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('حذف البند؟')),
        content: Text(trf('{label} — {amount} ج.م هيتشال من المرتب.', {
          'label': item.label,
          'amount': item.amount.toStringAsFixed(2),
        })),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('احذف'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.removeItem(item.id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSlip() async {
    final payrollId = widget.payroll?.id ?? 0;
    if (payrollId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('الشهر لسه ما اتولّدش — ولّد المرتبات الأول'))),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final slip = await _repo.slip(payrollId);
      if (!mounted) return;
      final text = _slipText(slip);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${tr('كشف مرتب')} ${slip.period}'),
          content: SingleChildScrollView(
            child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.6)),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(tr('نسخ')),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إغلاق'))),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _slipText(PayrollSlip slip) {
    final b = StringBuffer()
      ..writeln('${tr('كشف مرتب')} ${slip.period}')
      ..writeln('${tr('الموظف')}: ${slip.employeeName}')
      ..writeln('${tr('الوظيفة')}: ${slip.jobTitle}')
      ..writeln('${tr('الفرع')}: ${slip.branchName}')
      ..writeln('${tr('الأساسي')}: ${slip.baseSalary.toStringAsFixed(2)}')
      ..writeln('${tr('عمولة')} (${slip.commissionPercent.toStringAsFixed(2)}%): ${slip.commission.toStringAsFixed(2)}')
      ..writeln('${tr('إضافات')}: ${_additions.toStringAsFixed(2)}')
      ..writeln('${tr('خصومات')}: ${_deductions.toStringAsFixed(2)}')
      ..writeln('${tr('خصم الغياب')}: ${slip.absenceKnown ? slip.absenceDeduction.toStringAsFixed(2) : tr('غير متاح')}')
      ..writeln('${tr('الصافي')}: ${slip.net.toStringAsFixed(2)}')
      ..writeln('${tr('الحالة')}: ${slip.status == 'paid' ? tr('مصروف') : tr('مسودة')}');
    for (final item in _items) {
      b.writeln('  - ${item.kindLabel}: ${item.label} = ${item.amount.toStringAsFixed(2)}');
    }
    return b.toString();
  }
}
