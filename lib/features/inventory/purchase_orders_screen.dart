import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/party_models.dart';
import '../../data/party_repository.dart';
import '../../data/product_models.dart';
import '../../data/product_repository.dart';
import '../../data/purchase_order_repository.dart';

/// أوامر الشراء: إنشاء أمر لمورد، قائمة بالأوامر، وتفاصيل كل أمر.
class PurchaseOrdersScreen extends StatefulWidget {
  const PurchaseOrdersScreen({super.key, this.repository, this.products, this.parties});

  final PurchaseOrderRepository? repository;
  final ProductRepository? products;
  final PartyRepository? parties;

  @override
  State<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  late final PurchaseOrderRepository _repo = widget.repository ?? PurchaseOrderRepository();
  late final ProductRepository _products = widget.products ?? ProductRepository();
  late final PartyRepository _parties = widget.parties ?? PartyRepository();

  List<PurchaseOrderRow> _orders = const [];
  bool _loading = true;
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
      final orders = await _repo.list();
      if (!mounted) return;
      setState(() {
        _orders = orders;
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('أوامر الشراء')),
          actions: [
            IconButton(tooltip: tr('تحديث'), onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openCreate,
          backgroundColor: PharmColors.primaryOf(context),
          foregroundColor: Colors.white,
          icon: const Icon(Icons.add_shopping_cart_rounded),
          label: Text(tr('أمر شراء جديد')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                  children: [
                    if (_error != null) ...[
                      _banner(_error!, PharmColors.dangerOf(context)),
                      const SizedBox(height: 10),
                    ],
                    if (_orders.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 60),
                        child: Center(
                          child: Text(tr('مفيش أوامر شراء لسه'),
                              style: TextStyle(color: PharmColors.mutedOf(context))),
                        ),
                      ),
                    for (final order in _orders) ...[
                      _orderCard(order),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _banner(String text, Color color) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Text(text, style: TextStyle(color: color, fontSize: 12)),
      );

  Widget _orderCard(PurchaseOrderRow order) {
    final statusLabel = switch (order.status) {
      'received' => tr('اتستلم'),
      'cancelled' => tr('ملغي'),
      _ => tr('مطلوب من المورد'),
    };
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(order),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.code.isEmpty ? tr('لسه ما اتزامنش') : order.code,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                  ),
                  if (order.pending)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: PharmColors.warnOf(context).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(tr('مستني المزامنة'),
                          style: TextStyle(fontSize: 10.5, color: PharmColors.warnOf(context))),
                    ),
                ],
              ),
              SizedBox(height: 6),
              Text(order.supplierName.isEmpty ? '—' : order.supplierName,
                  style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
              const SizedBox(height: 8),
              Row(
                children: [
                  _chip(statusLabel, PharmColors.primaryOf(context)),
                  const SizedBox(width: 8),
                  _chip('${order.total.toStringAsFixed(2)} ${tr('ج.م')}', PharmColors.mutedOf(context)),
                  Spacer(),
                  Text(_dateLabel(order.createdAt),
                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, color: color)),
      );

  String _dateLabel(String iso) {
    final at = DateTime.tryParse(iso);
    if (at == null) return iso;
    return formatDate(at);
  }

  Future<void> _openDetail(PurchaseOrderRow order) async {
    final lines = await _repo.lines(order.id);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(order.code.isEmpty ? tr('أمر شراء (لسه ما اتزامنش)') : order.code,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text(order.supplierName, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
            const SizedBox(height: 12),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(line.productName, style: const TextStyle(fontSize: 13)),
                          Text(
                            '${line.qtyBoxes.toStringAsFixed(0)} ${tr('علبة')}'
                            '${line.bonusBoxes > 0 ? ' + ${line.bonusBoxes.toStringAsFixed(0)} ${tr('بونص')}' : ''}'
                            ' × ${line.costBox.toStringAsFixed(2)}',
                            style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
                          ),
                        ],
                      ),
                    ),
                    Text(line.total.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            const Divider(),
            Row(
              children: [
                Text(tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                Text(order.total.toStringAsFixed(2),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCreate() async {
    final suppliers = await _parties.suppliers();
    final products = await _products.list();
    if (!mounted) return;
    if (suppliers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('محتاج مورد الأول — ضيف مورد من شاشة الموردين'))),
      );
      return;
    }
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _PurchaseOrderForm(
        suppliers: suppliers,
        products: products.map((r) => r.product).where((p) => (p.serverId ?? 0) > 0).toList(),
        onSave: (supplier, lines, note) async {
          await _repo.create(
            supplierId: supplier.serverId ?? supplier.id ?? 0,
            supplierName: supplier.name,
            items: lines,
            note: note,
          );
        },
      ),
    );
    if (created == true) await _load();
  }
}

/// نموذج إنشاء أمر شراء.
class _PurchaseOrderForm extends StatefulWidget {
  const _PurchaseOrderForm({required this.suppliers, required this.products, required this.onSave});

  final List<Supplier> suppliers;
  final List<Product> products;
  final Future<void> Function(Supplier supplier, List<PurchaseOrderLine> lines, String note) onSave;

  @override
  State<_PurchaseOrderForm> createState() => _PurchaseOrderFormState();
}

class _PurchaseOrderFormState extends State<_PurchaseOrderForm> {
  Supplier? _supplier;
  final _search = TextEditingController();
  final _note = TextEditingController();
  final _lines = <PurchaseOrderLine>[];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _supplier = widget.suppliers.first;
  }

  @override
  void dispose() {
    _search.dispose();
    _note.dispose();
    super.dispose();
  }

  double get _total => _lines.fold<double>(0, (sum, l) => sum + l.total);

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final results = query.isEmpty
        ? const <Product>[]
        : widget.products
            .where((p) =>
                p.name.contains(query) ||
                p.barcode.contains(query) ||
                p.activeIngredient.contains(query))
            .take(8)
            .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        maxChildSize: 0.95,
        builder: (ctx, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Text(tr('أمر شراء جديد'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            DropdownButtonFormField<Supplier>(
              initialValue: _supplier,
              decoration: InputDecoration(labelText: tr('المورد')),
              items: [
                for (final s in widget.suppliers)
                  DropdownMenuItem(value: s, child: Text(s.name)),
              ],
              onChanged: (v) => setState(() => _supplier = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                labelText: tr('ابحث عن صنف (اسم / باركود / مادة فعالة)'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (results.isNotEmpty) ...[
              const SizedBox(height: 6),
              for (final p in results)
                ListTile(
                  dense: true,
                  title: Text(p.name, style: const TextStyle(fontSize: 13)),
                  subtitle: Text(
                    '${tr('سعر العلبة')}: ${p.boxPrice.toStringAsFixed(2)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: Icon(Icons.add_circle_outline, color: PharmColors.primaryOf(context)),
                  onTap: () => _addLine(p),
                ),
            ],
            const SizedBox(height: 12),
            if (_lines.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(tr('ضيف أصناف للأمر من البحث فوق'),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12)),
              ),
            for (var i = 0; i < _lines.length; i++) _lineTile(i),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: InputDecoration(labelText: tr('ملاحظة (اختياري)')),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text('${tr('الإجمالي')}: ${_total.toStringAsFixed(2)}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const Spacer(),
                FilledButton(
                  onPressed: _saving || _lines.isEmpty || _supplier == null ? null : _save,
                  child: Text(_saving ? tr('جاري الحفظ…') : tr('حفظ الأمر')),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: PharmColors.dangerOf(context), fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _lineTile(int index) {
    final line = _lines[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(line.productName, style: const TextStyle(fontSize: 13))),
                IconButton(
                  onPressed: () => setState(() => _lines.removeAt(index)),
                  icon: Icon(Icons.delete_outline, size: 18, color: PharmColors.dangerOf(context)),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: line.qtyBoxes.toStringAsFixed(0),
                    decoration: InputDecoration(labelText: tr('علب')),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => _update(index, qty: double.tryParse(v) ?? 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: line.bonusBoxes.toStringAsFixed(0),
                    decoration: InputDecoration(labelText: tr('بونص')),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => _update(index, bonus: double.tryParse(v) ?? 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: line.costBox.toStringAsFixed(2),
                    decoration: InputDecoration(labelText: tr('سعر العلبة')),
                    keyboardType: TextInputType.number,
                    onChanged: (v) => _update(index, cost: double.tryParse(v) ?? 0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: line.batchNo,
                    decoration: InputDecoration(labelText: tr('رقم التشغيلة')),
                    onChanged: (v) => _update(index, batch: v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    initialValue: line.expiryDate,
                    decoration: InputDecoration(labelText: tr('الصلاحية (YYYY-MM-DD)')),
                    onChanged: (v) => _update(index, expiry: v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _update(int index, {double? qty, double? bonus, double? cost, String? batch, String? expiry}) {
    final old = _lines[index];
    setState(() {
      _lines[index] = PurchaseOrderLine(
        productId: old.productId,
        productName: old.productName,
        qtyBoxes: qty ?? old.qtyBoxes,
        bonusBoxes: bonus ?? old.bonusBoxes,
        costBox: cost ?? old.costBox,
        batchNo: batch ?? old.batchNo,
        expiryDate: expiry ?? old.expiryDate,
      );
    });
  }

  void _addLine(Product p) {
    setState(() {
      _search.clear();
      _lines.add(PurchaseOrderLine(
        productId: p.serverId ?? 0,
        productName: p.name,
        qtyBoxes: 1,
        costBox: p.boxPrice,
      ));
    });
  }

  Future<void> _save() async {
    if (_supplier == null || _lines.isEmpty) {
      setState(() => _error = tr('اختار المورد وأضف صنف واحد على الأقل'));
      return;
    }
    // الأمر بيتبعت للمورد — تأكيد قبل الإرسال.
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('إرسال أمر الشراء؟')),
        content: Text(trf('الأمر هيتبعت للمورد {supplier} بـ{count} صنف.',
            {'supplier': _supplier!.name, 'count': '${_lines.length}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إرسال'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_supplier!, _lines, _note.text.trim());
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$e';
      });
    }
  }
}
