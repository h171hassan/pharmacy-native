import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/receipt.dart';
import '../../data/return_math.dart';
import '../../data/return_repository.dart';
import '../../data/sale_repository.dart';
import '../../data/settings_repository.dart';
import '../../widgets/common.dart';

/// الفواتير والمرتجعات: قائمة الفواتير، تفاصيلها، وتنفيذ مرتجع.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({
    super.key,
    required this.returns,
    this.sales,
    this.userName = '',
    this.role = '',
  });

  final ReturnRepository returns;

  /// تحصيل الآجل («تم الدفع») — بيستخدم نفس مستودع الفواتير.
  final SaleRepository? sales;
  final String userName;

  /// دور المستخدم — بيحدد مين يقدر يعمل مرتجع.
  final String role;

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  final _search = TextEditingController();
  List<InvoiceRow> _rows = const [];
  bool _todayOnly = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _loadReturnPolicy();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await widget.returns.invoices(query: _search.text, todayOnly: _todayOnly);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  /// سطر البند: الوحدة والكمية بيها، والسعر اللي المستخدم شافه.
  /// السيرفر بيخزن unit_price لكل شريط، فبنضربه في unit_factor لعرض سعر الوحدة.
  String _itemLine(Map<String, dynamic> item) {
    String trim(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
    final strips = (item['qty_strips'] as num?)?.toDouble() ?? 0;
    final units = (item['qty_units'] as num?)?.toDouble();
    final factor = (item['unit_factor'] as num?)?.toDouble() ?? 1;
    final unit = (item['unit'] ?? '').toString();
    final total = (item['total'] as num?)?.toDouble();
    final unitLabel = switch (unit) {
      'box' => tr('علبة'),
      'unit' => tr('وحدة'),
      'strip' => tr('شريط'),
      _ => tr('شريط'),
    };
    final qtyText = units != null && unit.isNotEmpty && unit != 'strip'
        ? trf('{units} {unit} ({strips} شريط)',
            {'units': trim(units), 'unit': unitLabel, 'strips': trim(strips)})
        : trf('{strips} شريط', {'strips': trim(strips)});
    final price = (item['unit_price'] as num?)?.toDouble() ?? 0;
    final shownPrice = unit.isNotEmpty && unit != 'strip' ? price * factor : price;
    final totalText = total != null ? total.toStringAsFixed(2) : (shownPrice * (units ?? strips)).toStringAsFixed(2);
    return '$qtyText · $totalText';
  }

  @override
  Widget build(BuildContext context) {
    final total = _rows.where((r) => r.status == 'completed').fold<double>(0, (s, r) => s + r.total);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الفواتير والمرتجعات')),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: tr('ابحث برقم الفاتورة'),
                prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text(tr('النهارده')),
                  selected: _todayOnly,
                  onSelected: (_) {
                    setState(() => _todayOnly = true);
                    _load();
                  },
                  selectedColor: PharmColors.primary,
                  labelStyle: TextStyle(color: _todayOnly ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
                  showCheckmark: false,
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(tr('كل الفواتير')),
                  selected: !_todayOnly,
                  onSelected: (_) {
                    setState(() => _todayOnly = false);
                    _load();
                  },
                  selectedColor: PharmColors.primary,
                  labelStyle: TextStyle(color: !_todayOnly ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
                  showCheckmark: false,
                ),
                const Spacer(),
                Text(trf('إجمالي: {amount} ج.م', {'amount': total.toStringAsFixed(2)}),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: PharmColors.primary))
                : _rows.isEmpty
                    ? EmptyState(tr('مفيش فواتير'), icon: Icons.receipt_long_outlined, onRefresh: _load)
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: _rows.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _tile(_rows[i]),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _tile(InvoiceRow row) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openDetail(row),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PharmColors.line),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: row.hasReturns
                    ? PharmColors.danger.withValues(alpha: 0.10)
                    : PharmColors.mintSoft,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                row.hasReturns ? Icons.assignment_return_rounded : Icons.receipt_long_outlined,
                color: row.hasReturns ? PharmColors.danger : PharmColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(row.invoiceNo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      if (row.hasReturns) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: PharmColors.danger.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: PharmColors.danger.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.assignment_return_rounded,
                                  size: 12, color: PharmColors.danger),
                              const SizedBox(width: 3),
                              Text(trf('مرتجع {count}', {'count': '${row.returnsCount}'}),
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      color: PharmColors.danger,
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    '${row.createdAt.replaceFirst('T', ' ').split('.').first} · ${row.statusLabel}'
                    '${row.customerName.isEmpty ? ' · ${tr('عميل نقدي')}' : ' · ${row.customerName}'}'
                    '${row.hasReturns ? ' · ${trf('مرتجع {amount} ج.م', {'amount': row.returnedTotal.toStringAsFixed(2)})}' : ''}',
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                  ),
                ],
              ),
            ),
            if (!row.synced)
              const Padding(
                padding: EdgeInsetsDirectional.only(end: 8),
                child: Icon(Icons.cloud_off_rounded, size: 16, color: PharmColors.warn),
              ),
            Text(row.total.toStringAsFixed(2),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          ],
        ),
      ),
    );
  }

  /// أقل دور مسموح له بالمرتجعات من إعدادات السيرفر (افتراضيًا: الكل).
  String _returnMinRole = '';
  bool get _canReturn => roleAtLeast(widget.role, _returnMinRole);

  Future<void> _loadReturnPolicy() async {
    try {
      final bundle = await SettingsRepository().cached();
      final min = bundle?.text('return_min_role') ?? '';
      if (!mounted || min.isEmpty) return;
      setState(() => _returnMinRole = min);
    } catch (_) {
      // مفيش إعدادات مخزنة — الكل مسموح.
    }
  }

  Future<void> _openDetail(InvoiceRow row) async {
    final items = await widget.returns.itemsOf(row.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(trf('فاتورة {no}', {'no': row.invoiceNo}),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            SizedBox(height: 6),
            Text(
                trf('{status} · {amount} ج.م', {
                  'status': row.statusLabel,
                  'amount': row.total.toStringAsFixed(2),
                }),
                style: TextStyle(color: PharmColors.mutedOf(context))),
            if (row.discount > 0) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                      child: Text(tr('إجمالي الخصم'),
                          style: const TextStyle(fontSize: 12, color: PharmColors.danger))),
                  Text('−${row.discount.toStringAsFixed(2)}',
                      style: const TextStyle(
                          fontSize: 12,
                          color: PharmColors.danger,
                          fontWeight: FontWeight.w700)),
                ],
              ),
              if (row.subtotal > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    trf('قبل الخصم {amount} ج.م', {'amount': row.subtotal.toStringAsFixed(2)}),
                    style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
                  ),
                ),
            ],
            const Divider(),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(child: Text((item['product_name'] ?? '').toString(),
                              style: const TextStyle(fontSize: 13))),
                          Text(_itemLine(item),
                              style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            if (_canReturn)
              Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _openReturn(row);
                    },
                    icon: const Icon(Icons.assignment_return_outlined, size: 18),
                    label: Text(tr('مرتجع')),
                  ),
                ),
              ],
            ),
            if (row.hasCreditDue)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        trf('آجل متبقي {amount} ج.م', {'amount': row.creditRemaining.toStringAsFixed(2)}),
                        style: const TextStyle(fontSize: 11.5, color: PharmColors.warn),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _collect(row);
                      },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.price_check_rounded, size: 16),
                      label: Text(tr('تم الدفع'), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ),
            if (!row.synced)
              Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(tr('الفاتورة لسه ما اتزامنتش — المرتجع هيتاح بعد المزامنة.'),
                    style: TextStyle(color: PharmColors.warn, fontSize: 11.5)),
              ),
          ],
        ),
      ),
    );
  }

  /// «تم الدفع» على فاتورة آجل: المبلغ (افتراضيًا الباقي) + طريقة التحصيل،
  /// وبعدها بتتسجل في الطابور على `POST /api/sales/:id/collect`.
  Future<void> _collect(InvoiceRow row) async {
    final sales = widget.sales;
    if (sales == null) return;
    // الباقي الحقيقي من السيرفر (بيقل بالمرتجعات) — والتطبيق مايحسبهوش بنفسه.
    double remaining = row.creditRemaining;
    var fromServer = false;
    final customerId = row.customerId;
    final serverSaleId = row.serverId;
    if (customerId != null && serverSaleId != null) {
      final server = await sales.creditRemainingFromServer(
        customerId: customerId,
        saleId: serverSaleId,
      );
      if (server != null) {
        remaining = server;
        fromServer = true;
      }
    }
    if (!mounted) return;
    if (remaining <= 0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('الفاتورة دي متحصلة بالفعل'))));
      return;
    }
    final amount = TextEditingController(text: remaining.toStringAsFixed(2));
    String method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('تحصيل آجل الفاتورة')),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    trf('الفاتورة {no} · آجل متبقي {amount} ج.م',
                        {'no': row.invoiceNo, 'amount': remaining.toStringAsFixed(2)}) +
                        (fromServer ? ' · ${tr('من السيرفر')}' : ''),
                    style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(ctx))),
                const SizedBox(height: 10),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(labelText: tr('المبلغ المحصل')),
                ),
                const SizedBox(height: 10),
                Text(tr('طريقة التحصيل'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(ctx))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in const ['cash', 'card', 'wallet'])
                      ChoiceChip(
                        label: Text(
                          m == 'cash' ? tr('كاش') : m == 'card' ? tr('كارت') : tr('محفظة'),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: method == m,
                        onSelected: (_) => setLocal(() => method = m),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('تحصيل'))),
          ],
        ),
      ),
    );
    final value = double.tryParse(amount.text.trim()) ?? 0;
    amount.dispose();
    if (ok != true || !mounted) return;
    try {
      final balance = await sales.collectCredit(
        row.id,
        method: method,
        userName: widget.userName,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trf('اتحصل {amount} ج.م — رصيد العميل بقى {balance} ج.م', {
          'amount': value.toStringAsFixed(2),
          'balance': balance.toStringAsFixed(2),
        })),
      ));
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// مستند المرتجع: ترويسة حمرا «فاتورة مرتجع» + رقم RT + الفاتورة الأصلية + البنود.
  Future<void> _showReturnDoc(InvoiceRow row, ReturnResult done, ReturnPlan plan, _ReturnInput input) async {
    if (!mounted) return;
    final returnNo = done.displayNo;
    final customer = (row.row['customer_name'] ?? '').toString().trim();
    final customerPhone = (row.row['customer_phone'] ?? '').toString().trim();
    final customerAddress = (row.row['customer_address'] ?? '').toString().trim();
    // تذييل الفاتورة من إعدادات الصيدلية (نفس تذييل الإيصال).
    var footer = tr('شكرًا لتعاملكم معنا');
    try {
      final bundle = await SettingsRepository().cached();
      final saved = bundle?.text('receipt_footer').trim() ?? '';
      if (saved.isNotEmpty) footer = saved;
    } catch (_) {
      // مفيش إعدادات مخزنة.
    }
    if (!mounted) return;
    final lines = [
      for (final l in plan.lines)
        ReceiptLine(
          name: l.productName,
          qty: l.qtyStrips,
          unitPrice: l.qtyStrips == 0 ? 0 : l.total / l.qtyStrips,
          total: l.total,
          unitLabel: tr('شريط'),
        ),
    ];
    final data = ReceiptData(
      pharmacyName: tr('فاتورة مرتجع'),
      invoiceNo: row.invoiceNo,
      returnNo: returnNo,
      originalInvoiceNo: row.invoiceNo,
      originalDate: row.createdAt.split('T').first,
      dateTime: DateTime.now(),
      cashierName: widget.userName,
      customerName: customer,
      customerPhone: customerPhone,
      customerAddress: customerAddress,
      footer: footer,
      paymentMethod: input.refundMethod,
      refundMethod: input.refundMethod,
      isReturn: true,
      lines: lines,
      total: done.total,
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.assignment_return_rounded, color: PharmColors.danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('فاتورة مرتجع'),
                  style: const TextStyle(color: PharmColors.danger, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _kv(tr('رقم المرتجع'), returnNo),
                _kv(tr('الفاتورة الأصلية'), row.invoiceNo),
                _kv(tr('تاريخ الفاتورة الأصلية'), row.createdAt.split('T').first),
                _kv(tr('العميل'), customer.isEmpty ? tr('عميل نقدي') : customer),
                if (customerPhone.isNotEmpty) _kv(tr('تليفون العميل'), customerPhone),
                if (customerAddress.isNotEmpty) _kv(tr('العنوان'), customerAddress),
                _kv(tr('طريقة الاسترداد'), _methodLabel(input.refundMethod)),
                const Divider(),
                for (final l in plan.lines)
                  _kv('${l.productName} × ${l.qtyStrips.toStringAsFixed(0)}', l.total.toStringAsFixed(2)),
                const Divider(),
                _kv(tr('الإجمالي المسترد'), trf('{amount} ج.م', {'amount': done.total.toStringAsFixed(2)})),
                _kv(tr('الكاشير'), widget.userName),
                _kv(tr('التاريخ'), data.dateTime.toIso8601String().substring(0, 16).replaceFirst('T', ' ')),
                const SizedBox(height: 8),
                Text(
                  formatText(data, width: 40),
                  style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: PharmColors.mutedOf(ctx)),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: formatText(data, width: 40)));
              Navigator.pop(ctx);
            },
            child: Text(tr('نسخ')),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('تمام'))),
        ],
      ),
    );
  }

  Widget _kv(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
            Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
        ),
      );

  String _methodLabel(String method) => switch (method) {
        'cash' => tr('كاش'),
        'card' => tr('كارت'),
        'wallet' => tr('محفظة'),
        'credit' => tr('آجل'),
        _ => method,
      };

  Future<void> _openReturn(InvoiceRow row) async {
    final lines = await widget.returns.returnableLines(row.id);
    if (!mounted) return;
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('مفيش سطور قابلة للمرتجع'))));
      return;
    }
    final result = await showModalBottomSheet<_ReturnInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReturnSheet(lines: lines),
    );
    if (result == null) return;

    final plan = ReturnMath.plan(result.qtyByProduct, lines);
    if (!plan.ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plan.errors.join(' · '))));
      return;
    }
    try {
      final done = await widget.returns.createReturn(
        invoice: row,
        plan: plan,
        reason: result.reason,
        userName: widget.userName,
        refundMethod: result.refundMethod,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trf('تم المرتجع: {amount} ج.م ({qty} شريط)', {
            'amount': done.total.toStringAsFixed(2),
            'qty': done.stripsLabel,
          })),
        ),
      );
      await _showReturnDoc(row, done, plan, result);
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

class _ReturnInput {
  const _ReturnInput({required this.qtyByProduct, required this.reason, this.refundMethod = 'cash'});

  final Map<int, double> qtyByProduct;
  final String reason;
  final String refundMethod;
}

class _ReturnSheet extends StatefulWidget {
  const _ReturnSheet({required this.lines});

  final List<ReturnableLine> lines;

  @override
  State<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<_ReturnSheet> {
  late final Map<int, TextEditingController> _controllers = {
    for (final l in widget.lines) l.productId: TextEditingController(text: '0')
  };
  final _reason = TextEditingController();

  /// طريقة استرداد المبلغ — الكاش بس هو اللي بيتخصم من الدرج،
  /// والآجل هو الوحيد اللي بيخصم من رصيد العميل (زي السيرفر).
  String _refund = 'cash';

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  /// الوحدة المختارة لكل سطر (شريط دايمًا متاح، والوحدة اللي اتباع بيها السطر كمان).
  final Map<int, String> _unitChoice = {};

  String _unitOf(ReturnableLine line) => _unitChoice[line.productId] ?? 'strip';

  /// معامل الوحدة المختارة بالشرائط (علبة = شرائط العلبة، قرص = ١÷أقراص الشريط).
  double _factorOf(ReturnableLine line) {
    switch (_unitOf(line)) {
      case 'box':
        return line.stripsPerBox > 1 ? line.stripsPerBox : 1;
      case 'unit':
        return line.unitsPerStrip > 0 ? 1 / line.unitsPerStrip : 1;
      default:
        return 1;
    }
  }

  /// الوحدات المتاحة للسطر: شريط دايمًا، والعلبة والوحدة لو الصنف بيدعمهم.
  List<String> _unitOptions(ReturnableLine line) => [
        'strip',
        if (line.stripsPerBox > 1) 'box',
        if (line.unitsPerStrip > 0) 'unit',
      ];

  /// الكمية المدخلة (بالوحدة المختارة) → شرائط.
  Map<int, double> get _qty => {
        for (final line in widget.lines)
          if ((double.tryParse(_controllers[line.productId]?.text.trim() ?? '') ?? 0) > 0)
            line.productId: (double.tryParse(_controllers[line.productId]!.text.trim()) ?? 0) * _factorOf(line)
      };

  double get _preview {
    var total = 0.0;
    for (final l in widget.lines) {
      final q = double.tryParse(_controllers[l.productId]?.text.trim() ?? '') ?? 0;
      total += l.pricePerStrip * q * _factorOf(l);
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('تنفيذ مرتجع'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(tr('اختار الوحدة (علبة/شريط/قرص) واكتب الكمية بيها — التحويل للشرائط تلقائي.'),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
              const SizedBox(height: 12),
              for (final line in widget.lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.productName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                            Text(
                                trf('مباع {sold} · متبقي {left} شريط', {
                                  'sold': line.display,
                                  'left': line.remaining == line.remaining.roundToDouble()
                                      ? line.remaining.toStringAsFixed(0)
                                      : line.remaining.toStringAsFixed(2),
                                }),
                                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11)),
                            if (_unitOptions(line).length > 1)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    for (final option in _unitOptions(line))
                                      ChoiceChip(
                                        label: Text(
                                          option == 'strip'
                                              ? tr('شريط')
                                              : option == 'box'
                                                  ? tr('علبة')
                                                  : line.singleUnitLabel,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        selected: _unitOf(line) == option,
                                        onSelected: (_) => setState(() {
                                          _unitChoice[line.productId] = option;
                                          _controllers[line.productId]?.clear();
                                        }),
                                      ),
                                  ],
                                ),
                              ),
                            if (_unitOf(line) != 'strip')
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  trf('الوحدة = {factor} شريط', {
                                    'factor': _factorOf(line) == _factorOf(line).roundToDouble()
                                        ? _factorOf(line).toStringAsFixed(0)
                                        : _factorOf(line).toStringAsFixed(2),
                                  }),
                                  style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 70,
                        child: TextField(
                          controller: _controllers[line.productId],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _reason,
                decoration: InputDecoration(hintText: tr('سبب المرتجع')),
              ),
              const SizedBox(height: 10),
              Text(tr('طريقة استرداد المبلغ'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: PharmColors.mutedOf(context))),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final m in const ['cash', 'card', 'wallet', 'credit'])
                    ChoiceChip(
                      label: Text(
                        m == 'cash'
                            ? tr('كاش')
                            : m == 'card'
                                ? tr('كارت')
                                : m == 'wallet'
                                    ? tr('محفظة')
                                    : tr('آجل (رصيد العميل)'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: _refund == m,
                      onSelected: (_) => setState(() => _refund = m),
                    ),
                ],
              ),
              if (_refund == 'credit')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(tr('الآجل بيخصم المبلغ من رصيد العميل، ومش بيخرج من الدرج.'),
                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  InfoPill(
                      text: trf('الإجمالي {amount} ج.م',
                          {'amount': _preview.toStringAsFixed(2)}),
                      color: PharmColors.primary),
                  Spacer(),
                  Text(
                      trf('{qty} شريط', {
                        'qty': _qty.values.fold<double>(0, (a, b) => a + b).toStringAsFixed(2),
                      }),
                      style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12)),
                ],
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: tr('تنفيذ المرتجع'),
                icon: Icons.assignment_return_rounded,
                onPressed: () async {
                  // تأكيد نهائي بالمبلغ قبل ما المرتجع يتنفذ ويتزامن.
                  final navigator = Navigator.of(context);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(tr('تنفيذ المرتجع؟')),
                      content: Text(trf('هيترجع بمبلغ {amount} ج.م والمخزون هيزيد بالكميات دي.',
                          {'amount': _preview.toStringAsFixed(2)})),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(tr('تنفيذ'))),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  navigator.pop(
                    _ReturnInput(
                      qtyByProduct: _qty,
                      reason: _reason.text.trim(),
                      refundMethod: _refund,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
