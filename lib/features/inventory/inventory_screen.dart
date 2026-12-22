import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/inventory_math.dart';
import '../../data/inventory_repository.dart';
import '../../data/product_repository.dart';
import '../../widgets/common.dart';

/// المخزون والتحويلات والنواقص — تبويبات على نفس الشاشة.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({
    super.key,
    required this.inventory,
    required this.products,
    this.branches = const [],
    this.currentBranchId,
    this.userName = '',
  });

  final InventoryRepository inventory;
  final ProductRepository products;
  final List<({int id, String name})> branches;
  final int? currentBranchId;
  final String userName;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _search = TextEditingController();
  List<StockLine> _stock = const [];
  List<ShortageInput> _shortages = const [];
  List<Transfer> _transfers = const [];
  bool _loading = true;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final stock = await widget.inventory.stock(branchId: widget.currentBranchId, query: _search.text);
    final shortages = await widget.inventory.shortages(branchId: widget.currentBranchId);
    final transfers = await widget.inventory.transfers();
    if (!mounted) return;
    setState(() {
      _stock = stock;
      _shortages = shortages;
      _transfers = transfers;
      _loading = false;
    });
  }

  List<StockLine> get _filtered {
    switch (_filter) {
      case 'low':
        return _stock.where((l) => l.isShortage).toList();
      case 'near':
        return _stock.where((l) => l.nearExpiry).toList();
      case 'out':
        return _stock.where((l) => l.strips == 0).toList();
      default:
        return _stock;
    }
  }

  /// رقم مختصر: من غير كسور لما يكون صحيح.
  String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// عدد العلب (بيتقرب لخانتين عشريتين).
  String _boxes(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المخزون والتحويلات'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(text: 'المخزون'),
            Tab(text: 'التحويلات'),
            Tab(text: 'النواقص'),
          ],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: PharmColors.primary))
          : TabBarView(
              controller: _tabs,
              children: [_stockTab(), _transfersTab(), _shortagesTab()],
            ),
    );
  }

  Widget _stockTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: TextField(
            controller: _search,
            onChanged: (_) => _load(),
            decoration: const InputDecoration(
              hintText: 'ابحث عن صنف',
              prefixIcon: Icon(Icons.search_rounded, color: PharmColors.muted),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip('الكل', 'all'),
              _chip('نواقص', 'low'),
              _chip('ناقص تمامًا', 'out'),
              _chip('قرب انتهاء', 'near'),
            ],
          ),
        ),
        Expanded(
          child: _filtered.isEmpty
              ? const Center(child: Text('مفيش أصناف', style: TextStyle(color: PharmColors.muted)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: _filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _stockTile(_filtered[i]),
                ),
        ),
      ],
    );
  }

  Widget _chip(String label, String value) {
    final active = _filter == value;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: active,
        onSelected: (_) {
          setState(() => _filter = value);
        },
        selectedColor: PharmColors.primary,
        labelStyle: TextStyle(color: active ? Colors.white : PharmColors.muted, fontSize: 12.5),
        showCheckmark: false,
      ),
    );
  }

  Widget _stockTile(StockLine line) {
    final p = line.product;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: line.isShortage ? PharmColors.danger.withValues(alpha: 0.35) : PharmColors.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                Text('حد التنبيه ${p.minStrips} شريط · ${line.batches.length} تشغيلة',
                    style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
              ],
            ),
          ),
          if (line.nearExpiry)
            const Padding(
              padding: EdgeInsetsDirectional.only(end: 6),
              child: InfoPill(text: 'قرب انتهاء', color: PharmColors.warn),
            ),
          InfoPill(
            text: '${line.strips} شريط',
            color: line.isShortage ? PharmColors.danger : PharmColors.primary,
            filled: line.isShortage,
          ),
        ],
      ),
    );
  }

  Widget _transfersTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${_transfers.length} تحويل',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              FilledButton.icon(
                onPressed: _newTransfer,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('تحويل جديد'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
              ),
            ],
          ),
        ),
        Expanded(
          child: _transfers.isEmpty
              ? const Center(child: Text('مفيش تحويلات', style: TextStyle(color: PharmColors.muted)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: _transfers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _transferTile(_transfers[i]),
                ),
        ),
      ],
    );
  }

  String _branchName(int id) {
    for (final b in widget.branches) {
      if (b.id == id) return b.name;
    }
    return 'فرع $id';
  }

  Widget _transferTile(Transfer t) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PharmColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: PharmColors.primary, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${_branchName(t.fromBranchId)} ← ${_branchName(t.toBranchId)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              InfoPill(
                text: t.statusLabel,
                color: t.status == 'approved'
                    ? PharmColors.primary
                    : (t.status == 'rejected' ? PharmColors.danger : PharmColors.warn),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('${t.strips} شريط · ${t.items.length} صنف',
              style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
          if (t.status == 'pending' || t.status == 'approved' || t.status == 'in_transit')
            Row(
              children: [
                if (t.status == 'pending')
                  TextButton(
                    onPressed: () => _run(() => widget.inventory.approveTransfer(t.id!)),
                    child: const Text('موافقة'),
                  ),
                if (t.status == 'approved')
                  TextButton(
                    onPressed: () => _run(() => widget.inventory.shipTransfer(t.id!)),
                    child: const Text('شحن'),
                  ),
                if (t.status == 'in_transit')
                  TextButton(
                    onPressed: () => _run(() => widget.inventory.receiveTransfer(t.id!)),
                    child: const Text('استلام وتنفيذ'),
                  ),
                if (t.status == 'pending')
                  TextButton(
                    onPressed: () => _run(() => widget.inventory.rejectTransfer(t.id!)),
                    child: const Text('رفض', style: TextStyle(color: PharmColors.danger)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget _shortagesTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text('${_shortages.length} صنف تحت حد التنبيه',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (_shortages.isNotEmpty)
                FilledButton.icon(
                  onPressed: _createPurchaseOrder,
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                  label: const Text('طلب شراء'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                ),
            ],
          ),
        ),
        Expanded(
          child: _shortages.isEmpty
              ? const Center(child: Text('مفيش نواقص 👌', style: TextStyle(color: PharmColors.muted)))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: _shortages.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final s = _shortages[i];
                    return Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: PharmColors.line),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                                Text(
                                    // النواقص بالعلبة زي ما النظام بيعرضها، ومعاها الشريط.
                                    'المخزون ${_boxes(s.stockBoxes)} علبة (${_qty(s.stockStrips)} شريط)'
                                    ' · الحد ${_boxes(s.minStockBoxes)} علبة',
                                    style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
                              ],
                            ),
                          ),
                          InfoPill(text: 'اطلب ${s.suggestedBoxes} علبة', color: PharmColors.warn),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _newTransfer() async {
    if (widget.branches.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('التحويل محتاج فرعين على الأقل')),
      );
      return;
    }
    final items = await _pickTransferItems();
    if (items == null || items.isEmpty || !mounted) return;

    final from = await _pickBranch('من فرع', widget.currentBranchId ?? widget.branches.first.id);
    if (from == null || !mounted) return;
    var to = await _pickBranch('إلى فرع', widget.branches.firstWhere((b) => b.id != from).id);
    if (to == null || !mounted) return;
    if (to == from) {
      to = widget.branches.firstWhere((b) => b.id != from).id;
    }
    try {
      await widget.inventory.createTransfer(
        fromBranchId: from,
        toBranchId: to,
        items: items,
        userName: widget.userName,
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<int?> _pickBranch(String title, int initial) async {
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final b in widget.branches)
              ListTile(
                dense: true,
                title: Text(b.name),
                trailing: b.id == initial ? const Icon(Icons.check, color: PharmColors.primary) : null,
                onTap: () => Navigator.pop(ctx, b.id),
              ),
          ],
        ),
      ),
    );
  }

  Future<List<TransferItem>?> _pickTransferItems() async {
    final picked = <TransferItem>[];
    final result = await showModalBottomSheet<List<TransferItem>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TransferItemsSheet(
        lines: _stock.where((l) => l.strips > 0).toList(),
        onDone: (items) => Navigator.pop(context, items),
        picked: picked,
      ),
    );
    return result;
  }

  Future<void> _createPurchaseOrder() async {
    final items = [
      for (final s in _shortages)
        PurchaseOrderItem(productId: s.productId, qtyBoxes: s.suggestedBoxes),
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('طلب شراء من النواقص'),
        content: Text('هيتعمل طلب شراء بـ${items.length} صنف '
            '(${InventoryMath.totalBoxes(_shortages)} علبة). محتاج مورد من شاشة الموردين.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إنشاء')),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('طلب الشراء محتاج اختيار مورد — بيتعمل من المرحلة ٦ (الموردين)')),
    );
  }
}

class _TransferItemsSheet extends StatefulWidget {
  const _TransferItemsSheet({required this.lines, required this.onDone, required this.picked});

  final List<StockLine> lines;
  final void Function(List<TransferItem>) onDone;
  final List<TransferItem> picked;

  @override
  State<_TransferItemsSheet> createState() => _TransferItemsSheetState();
}

class _TransferItemsSheetState extends State<_TransferItemsSheet> {
  final _search = TextEditingController();
  final Map<int, int> _qty = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.lines
        .where((l) => _search.text.trim().isEmpty || l.product.name.contains(_search.text.trim()))
        .toList();
    return Container(
      height: MediaQuery.of(context).size.height * 0.8,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
      child: Column(
        children: [
          const Text('اختار الأصناف والكميات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'ابحث عن صنف',
              prefixIcon: Icon(Icons.search_rounded, color: PharmColors.muted),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: filtered.length,
              itemBuilder: (_, i) {
                final line = filtered[i];
                final id = line.product.id!;
                return ListTile(
                  dense: true,
                  title: Text(line.product.name, style: const TextStyle(fontSize: 13)),
                  subtitle: Text('متاح ${line.strips} شريط', style: const TextStyle(fontSize: 11)),
                  trailing: SizedBox(
                    width: 64,
                    child: TextField(
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(hintText: '0', isDense: true),
                      onChanged: (v) {
                        final q = int.tryParse(v) ?? 0;
                        if (q > 0) {
                          _qty[id] = q;
                        } else {
                          _qty.remove(id);
                        }
                      },
                    ),
                  ),
                );
              },
            ),
          ),
          PrimaryButton(
            label: 'متابعة (${_qty.length} صنف)',
            onPressed: () {
              final items = <TransferItem>[];
              _qty.forEach((productId, qty) {
                final line = widget.lines.firstWhere((l) => l.product.id == productId);
                items.add(TransferItem(
                    productId: productId, productName: line.product.name, qtyStrips: qty));
              });
              widget.onDone(items);
            },
          ),
        ],
      ),
    );
  }
}
