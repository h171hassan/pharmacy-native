import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/return_math.dart';
import '../../data/return_repository.dart';
import '../../widgets/common.dart';

/// الفواتير والمرتجعات: قائمة الفواتير، تفاصيلها، وتنفيذ مرتجع.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key, required this.returns, this.userName = ''});

  final ReturnRepository returns;
  final String userName;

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

  @override
  Widget build(BuildContext context) {
    final total = _rows.where((r) => r.status == 'completed').fold<double>(0, (s, r) => s + r.total);
    return Scaffold(
      appBar: AppBar(
        title: const Text('الفواتير والمرتجعات'),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => _load(),
              decoration: const InputDecoration(
                hintText: 'ابحث برقم الفاتورة',
                prefixIcon: Icon(Icons.search_rounded, color: PharmColors.muted),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('النهارده'),
                  selected: _todayOnly,
                  onSelected: (_) {
                    setState(() => _todayOnly = true);
                    _load();
                  },
                  selectedColor: PharmColors.primary,
                  labelStyle: TextStyle(color: _todayOnly ? Colors.white : PharmColors.muted, fontSize: 12.5),
                  showCheckmark: false,
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('كل الفواتير'),
                  selected: !_todayOnly,
                  onSelected: (_) {
                    setState(() => _todayOnly = false);
                    _load();
                  },
                  selectedColor: PharmColors.primary,
                  labelStyle: TextStyle(color: !_todayOnly ? Colors.white : PharmColors.muted, fontSize: 12.5),
                  showCheckmark: false,
                ),
                const Spacer(),
                Text('إجمالي: ${total.toStringAsFixed(2)} ج.م',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: PharmColors.primary))
                : _rows.isEmpty
                    ? const Center(child: Text('مفيش فواتير', style: TextStyle(color: PharmColors.muted)))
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
              decoration: BoxDecoration(color: PharmColors.mintSoft, borderRadius: BorderRadius.circular(11)),
              child: const Icon(Icons.receipt_long_outlined, color: PharmColors.primary, size: 20),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.invoiceNo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(
                    '${row.createdAt.replaceFirst('T', ' ').split('.').first} · ${row.statusLabel}',
                    style: const TextStyle(color: PharmColors.muted, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            if (!row.synced)
              const Padding(
                padding: EdgeInsetsDirectional.only(end: 8),
                child: Icon(Icons.cloud_off_rounded, size: 16, color: PharmColors.warn),
              ),
            Text('${row.total.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          ],
        ),
      ),
    );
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
            Text('فاتورة ${row.invoiceNo}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text('${row.statusLabel} · ${row.total.toStringAsFixed(2)} ج.م',
                style: const TextStyle(color: PharmColors.muted)),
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
                          Text('${item['qty_strips']} شريط · ${(item['total'] as num).toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _openReturn(row);
                    },
                    icon: const Icon(Icons.assignment_return_outlined, size: 18),
                    label: const Text('مرتجع'),
                  ),
                ),
              ],
            ),
            if (!row.synced)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('الفاتورة لسه ما اتزامنتش — المرتجع هيتاح بعد المزامنة.',
                    style: TextStyle(color: PharmColors.warn, fontSize: 11.5)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openReturn(InvoiceRow row) async {
    final lines = await widget.returns.returnableLines(row.id);
    if (!mounted) return;
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('مفيش سطور قابلة للمرتجع')));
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
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم المرتجع: ${done.total.toStringAsFixed(2)} ج.م (${done.strips} شريط)')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

class _ReturnInput {
  const _ReturnInput({required this.qtyByProduct, required this.reason});

  final Map<int, int> qtyByProduct;
  final String reason;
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

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  Map<int, int> get _qty => {
        for (final e in _controllers.entries)
          if ((int.tryParse(e.value.text.trim()) ?? 0) > 0) e.key: int.parse(e.value.text.trim())
      };

  double get _preview {
    var total = 0.0;
    for (final l in widget.lines) {
      final q = int.tryParse(_controllers[l.productId]?.text.trim() ?? '') ?? 0;
      total += l.pricePerStrip * q;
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
              const Text('تنفيذ مرتجع', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text('حدد الكميات المرتجعة بالشريط', style: TextStyle(color: PharmColors.muted, fontSize: 12.5)),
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
                            Text('مباع ${line.soldStrips} · متبقي ${line.remaining}',
                                style: const TextStyle(color: PharmColors.muted, fontSize: 11)),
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
                decoration: const InputDecoration(hintText: 'سبب المرتجع'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  InfoPill(text: 'الإجمالي ${_preview.toStringAsFixed(2)} ج.م', color: PharmColors.primary),
                  const Spacer(),
                  Text('${_qty.values.fold(0, (a, b) => a + b)} شريط',
                      style: const TextStyle(color: PharmColors.muted, fontSize: 12)),
                ],
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: 'تنفيذ المرتجع',
                icon: Icons.assignment_return_rounded,
                onPressed: () => Navigator.pop(
                  context,
                  _ReturnInput(qtyByProduct: _qty, reason: _reason.text.trim()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
