import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../data/permissions.dart';
import '../../data/payroll_repository.dart';
import 'employee_detail_screen.dart';
import '../../widgets/common.dart';

/// الموظفون والرواتب — للمالك والمدير فقط.
///
/// اختيار الشهر → توليد رواتب الشهر على السيرفر → جدول (أساسي، عمولة، مكافأة،
/// خصم، صافي، الحالة) → تعديل مكافأة/خصم → صرف. الحساب كله على السيرفر.
class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key, required this.role, this.repository});

  final String role;
  final PayrollRepository? repository;

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  late final PayrollRepository _repo = widget.repository ?? PayrollRepository();
  DateTime _month = DateTime.now();
  List<PayrollRow> _rows = const [];
  List<HrEmployee> _employees = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

  bool get _allowed => Permissions.seesExpenses(widget.role);
  String get _period => PayrollRepository.monthOf(_month);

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
      // المرتبات من /api/payroll (كل الموظفين المفعّلين)، والموظفين من /api/hr.
      List<PayrollRow> rows = const [];
      try {
        rows = await _repo.payrolls(_period);
      } catch (_) {
        // لو الـendpoint الجديد مش متاح بعد، بنكمل بالقديم.
      }
      final data = await _repo.month(_period);
      if (!mounted) return;
      setState(() {
        _rows = rows.isNotEmpty ? rows : data.payrolls;
        _employees = data.employees;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _short(e);
      });
    }
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  String _money(double v) => trf('{amount} ج.م', {'amount': v.toStringAsFixed(2)});

  Future<void> _generate() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await _repo.generate(_period);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = trf('اتولدت رواتب {period} على السيرفر.', {'period': _period});
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أولّد الرواتب ({error}).', {'error': _short(e)});
      });
    }
  }

  Future<void> _adjust(PayrollRow row) async {
    final bonus = TextEditingController(text: row.bonus.toStringAsFixed(2));
    final deductions = TextEditingController(text: row.deductions.toStringAsFixed(2));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('مكافأة/خصم — {name}', {'name': row.userName})),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: bonus,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('مكافأة')),
            ),
            TextField(
              controller: deductions,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('خصومات')),
            ),
            SizedBox(height: 6),
            Text(
                trf('الأساسي {base} + عمولة {commission}', {
                  'base': _money(row.baseSalary),
                  'commission': _money(row.commission),
                }),
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _repo.adjust(
        row.id,
        bonus: double.tryParse(bonus.text.trim()) ?? row.bonus,
        deductions: double.tryParse(deductions.text.trim()) ?? row.deductions,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = trf('اتعدّل مرتب {name}.', {'name': row.userName});
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أعدّل المرتب ({error}).', {'error': _short(e)});
      });
    }
  }

  Future<void> _pay(PayrollRow row) async {
    var method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(trf('صرف مرتب {name}؟', {'name': row.userName})),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trf('الصافي {net} — الحالة هتتحول لمدفوع والسيرفر هيسجل قيد الصرف.',
                  {'net': _money(row.net)})),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'cash', label: Text(tr('كاش'), style: const TextStyle(fontSize: 12))),
                  ButtonSegment(value: 'transfer', label: Text(tr('تحويل'), style: const TextStyle(fontSize: 12))),
                ],
                selected: {method},
                onSelectionChanged: (v) => setLocal(() => method = v.first),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('صرف'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _repo.pay(row.id, method: method);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = trf('اتصرف مرتب {name}.', {'name': row.userName});
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أصرف المرتب ({error}).', {'error': _short(e)});
      });
    }
  }

  Future<void> _showSlip(PayrollRow row) async {
    setState(() => _busy = true);
    try {
      final slip = await _repo.slip(row.id);
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Expanded(child: Text(trf('كشف مرتب {name}', {'name': slip.employeeName}))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: row.paid ? PharmColors.primaryOf(context) : PharmColors.warnOf(context).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  row.paid ? tr('مدفوع') : tr('مسودة — لم تُصرف'),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: row.paid ? Colors.white : PharmColors.warnOf(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(slip.toText(), style: const TextStyle(fontSize: 12.5, height: 1.7)),
                const Divider(),
                // نفس أرقام السطر المعروض في القايمة — مفيش فرق بين الاتنين.
                Text(trf('مطابقة السطر: أساسي {base} · مكافأة {bonus} · خصم {ded} · صافي {net}', {
                  'base': _money(row.baseSalary),
                  'bonus': _money(row.bonus),
                  'ded': _money(row.deductions + row.absenceDeduction),
                  'net': _money(row.net),
                }), style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => SharePlus.instance.share(ShareParams(text: slip.toText())),
              child: Text(tr('مشاركة')),
            ),
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إغلاق'))),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أجيب كشف المرتب ({error}).', {'error': _short(e)});
      });
    }
  }

  void _shiftMonth(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('الموظفون والرواتب'))),
          body: Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text(tr('الموظفون والرواتب للمالك أو المدير فقط.'), textAlign: TextAlign.center),
            ),
          ),
        ),
      );
    }
    final total = _rows.fold<double>(0, (sum, r) => sum + r.net);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('الموظفون والرواتب'))),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
                  if (_notice != null) ...[
                    PharmCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Icon(Icons.check_circle_outline, color: PharmColors.primaryOf(context), size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_notice!, style: const TextStyle(fontSize: 12))),
                      ]),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_right)),
                      Expanded(
                        child: Text(trf('شهر {period}', {'period': _period}),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      ),
                      IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_left)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _generate,
                          icon: const Icon(Icons.receipt_long_outlined, size: 18),
                          label: Text(tr('توليد رواتب الشهر')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _load,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: Text(tr('تحديث')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_rows.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(child: Text(tr('مفيش رواتب متولدة للشهر ده — اضغط «توليد رواتب الشهر».'))),
                    ),
                  for (final r in _rows) _payrollCard(r),
                  if (_rows.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    PharmCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(child: Text(tr('إجمالي كشف الرواتب'), style: TextStyle(fontWeight: FontWeight.w700))),
                          Text(_money(total), style: const TextStyle(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ],
                  if (_employees.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(tr('الموظفون'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    const SizedBox(height: 6),
                    for (final e in _employees)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: PharmCard(
                          padding: const EdgeInsets.all(10),
                          onTap: () => _openEmployee(e),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(e.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                                    Text(
                                      '${e.jobTitle.isNotEmpty ? e.jobTitle : e.role}'
                                      '${e.branchName.isEmpty ? '' : ' · ${e.branchName}'}'
                                      '${trf(' · مبيعات الشهر {amount}', {'amount': _money(e.salesMonth)})}',
                                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
                                    ),
                                  ],
                                ),
                              ),
                              Text('${_money(e.salary)}\n${e.commissionPercent.toStringAsFixed(0)}%',
                                  textAlign: TextAlign.left,
                                  style: const TextStyle(fontSize: 11.5)),
                            ],
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 20),
                ],
              ),
      ),
    );
  }

  /// فتح بيانات الموظف وبنود مرتبه.
  Future<void> _openEmployee(HrEmployee e) async {
    PayrollRow? row;
    for (final r in _rows) {
      if (r.userId == e.id) row = r;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => EmployeeDetailScreen(
        employee: e,
        period: _period,
        payroll: row,
        repository: _repo,
      ),
    ));
    if (mounted) await _load();
  }

  Widget _payrollCard(PayrollRow r) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(r.userName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: r.paid ? PharmColors.primaryOf(context) : PharmColors.mintSoftOf(context),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(r.paid ? tr('مدفوع') : tr('مسودة'),
                      style: TextStyle(color: r.paid ? Colors.white : PharmColors.mutedOf(context), fontSize: 10.5)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(trf('أساسي {amount}', {'amount': _money(r.baseSalary)}),
                    style: const TextStyle(fontSize: 12)),
                Text(trf('عمولة {amount}', {'amount': _money(r.commission)}),
                    style: const TextStyle(fontSize: 12)),
                Text(trf('مكافأة {amount}', {'amount': _money(r.bonus)}),
                    style: const TextStyle(fontSize: 12)),
                Text(trf('خصم {amount}', {'amount': _money(r.deductions)}),
                    style: const TextStyle(fontSize: 12)),
                if (!r.absenceKnown)
                  Text(tr('خصم غياب غير متاح'), style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)))
                else if (r.absenceDeduction > 0)
                  Text(trf('خصم غياب {amount}', {'amount': _money(r.absenceDeduction)}),
                      style: const TextStyle(fontSize: 12, color: Colors.red)),
                Text(trf('الصافي {amount}', {'amount': _money(r.net)}),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
            // Wrap مش Row: الأزرار بتلتف على السطر التالي بدل ما تتقطع على
            // الشاشات الضيقة (كشف المرتب + مكافأة/خصم + صرف).
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _showSlip(r),
                  icon: const Icon(Icons.description_outlined, size: 15),
                  label: Text(tr('كشف المرتب'), style: const TextStyle(fontSize: 11.5)),
                ),
                if (!r.paid)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _adjust(r),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: Text(tr('مكافأة/خصم'), style: const TextStyle(fontSize: 11.5)),
                  ),
                if (r.paid && r.paidAt.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      trf('اتصرف في {date}', {'date': r.paidAt.split('T').first}),
                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
                    ),
                  ),
                if (!r.paid)
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _pay(r),
                    icon: const Icon(Icons.payments_outlined, size: 15),
                    label: Text(tr('صرف'), style: const TextStyle(fontSize: 11.5)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
