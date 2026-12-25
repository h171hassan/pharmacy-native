import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import '../../app/qty_format.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/inventory_math.dart';
import '../../data/inventory_repository.dart';
import '../../data/settings_repository.dart';
import 'purchase_orders_screen.dart';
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
    this.userRole = '',
  });

  final InventoryRepository inventory;
  final ProductRepository products;
  final List<({int id, String name})> branches;
  final int? currentBranchId;
  final String userName;

  /// دور المستخدم — بيحدد مين يشوف أزرار الموافقة/الرفض.
  final String userRole;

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
    // بنسحب التحويلات من السيرفر عشان الطلبات الواردة من فرع تاني تظهر هنا.
    try {
      await widget.inventory.refreshTransfers();
    } catch (_) {
      // أوفلاين: بنعرض اللي محفوظ.
    }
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
        title: Text(tr('المخزون والتحويلات')),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          tabs: [
            Tab(text: tr('المخزون')),
            Tab(text: tr('التحويلات')),
            Tab(text: tr('النواقص')),
          ],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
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
            decoration: InputDecoration(
              hintText: tr('ابحث عن صنف'),
              prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip(tr('الكل'), 'all'),
              _chip(tr('نواقص'), 'low'),
              _chip(tr('ناقص تمامًا'), 'out'),
              _chip(tr('قرب انتهاء'), 'near'),
            ],
          ),
        ),
        Expanded(
          child: _filtered.isEmpty
              ? EmptyState(tr('مفيش أصناف'), icon: Icons.inventory_2_outlined, hint: tr('اسحب الأصناف من السيرفر الأول'), onRefresh: _load)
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
        selectedColor: PharmColors.primaryOf(context),
        labelStyle: TextStyle(color: active ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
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
        border: Border.all(color: line.isShortage ? PharmColors.dangerOf(context).withValues(alpha: 0.35) : PharmColors.lineOf(context)),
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
                Text(
                    trf('حد التنبيه {min} شريط · {batches} تشغيلة', {
                      'min': p.minStrips,
                      'batches': line.batches.length,
                    }),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
              ],
            ),
          ),
          if (line.nearExpiry)
            Padding(
              padding: EdgeInsetsDirectional.only(end: 6),
              child: InfoPill(text: tr('قرب انتهاء'), color: PharmColors.warnOf(context)),
            ),
          InfoPill(
            text: formatPacks(
              line.strips,
              stripsPerBox: p.unitsPerBox.toDouble(),
              unitsPerStrip: p.unitsPerStrip.toDouble(),
              unitLabel: p.unitKindLabel,
            ),
            color: line.isShortage ? PharmColors.dangerOf(context) : PharmColors.primaryOf(context),
            filled: line.isShortage,
          ),
        ],
      ),
    );
  }

  /// التحويلات الواردة اللي مستنية موافقة فرعي.
  int get _incomingPending => _transfers
      .where((t) => t.status == 'pending' && widget.currentBranchId != null && t.toBranchId == widget.currentBranchId)
      .length;

  Widget _transfersTab() {
    return Column(
      children: [
        if (_incomingPending > 0)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: PharmColors.warnOf(context).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PharmColors.warnOf(context).withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.notifications_active_outlined, size: 18, color: PharmColors.warnOf(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$_incomingPending ${tr('طلب تحويل وارد مستني موافقتك')}',
                    style: TextStyle(fontSize: 12, color: PharmColors.warnOf(context), fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  trf('{count} تحويل', {'count': _transfers.length}),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              FilledButton.icon(
                onPressed: _newTransfer,
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(tr('تحويل جديد')),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
              ),
            ],
          ),
        ),
        Expanded(
          child: _transfers.isEmpty
              ? EmptyState(tr('مفيش تحويلات'), icon: Icons.swap_horiz_rounded, onRefresh: _load)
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
    return trf('فرع {id}', {'id': id});
  }

  Widget _transferTile(Transfer t) {
    return Container(
      padding: const EdgeInsets.all(13),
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
              Icon(Icons.swap_horiz_rounded, color: PharmColors.primaryOf(context), size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${_branchName(t.fromBranchId)} ← ${_branchName(t.toBranchId)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              InfoPill(
                text: t.status == 'approved' && t.resolvedRole == 'owner'
                    ? tr('تمت الموافقة بواسطة المالك')
                    : t.statusLabel,
                color: t.status == 'approved'
                    ? PharmColors.primaryOf(context)
                    : (t.status == 'rejected' ? PharmColors.dangerOf(context) : PharmColors.warnOf(context)),
              ),
            ],
          ),
          SizedBox(height: 4),
          Text('${t.strips} ${tr('شريط')} · ${t.items.length} ${tr('صنف')}',
              style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
          if (t.status == 'rejected' && (t.rejectReason.isNotEmpty || t.note.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('سبب الرفض')}: ${t.rejectReason.isNotEmpty ? t.rejectReason : t.note}',
                  style: TextStyle(fontSize: 11.5, color: PharmColors.dangerOf(context))),
            ),
          if (t.approvedAt.isNotEmpty && t.status != 'pending' && t.status != 'rejected')
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${tr('تمت الموافقة')} ${t.approvedAt}',
                  style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
            ),
          if (_canActOn(t))
            Row(
              children: [
                if (t.status == 'pending' && _isTargetBranch(t))
                  TextButton(
                    onPressed: () => _run(() => widget.inventory.approveTransfer(t.id!)),
                    child: Text(tr('موافقة')),
                  ),
                if (t.status == 'approved' && _isSourceBranch(t))
                  TextButton(
                    onPressed: () => _run(() => widget.inventory.shipTransfer(t.id!)),
                    child: Text(tr('شحن')),
                  ),
                if (t.status == 'in_transit' && _isTargetBranch(t))
                  TextButton(
                    // استلام التحويل بيحرّك مخزون فعلي — تأكيد قبل التنفيذ.
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(tr('استلام التحويل؟')),
                          content: Text(tr('الكميات هتتضاف لمخزون فرعك والتحويل هيتقفل.')),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
                            FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: Text(tr('استلام'))),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      await _run(() => widget.inventory.receiveTransfer(t.id!));
                    },
                    child: Text(tr('استلام وتنفيذ')),
                  ),
                if (t.status == 'pending' && _isTargetBranch(t))
                  TextButton(
                    onPressed: () => _rejectTransfer(t),
                    child: Text(tr('رفض'), style: TextStyle(color: PharmColors.dangerOf(context))),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// المالك والمدير بس هما اللي بيقروا أزرار التحويل.
  bool _canActOn(Transfer t) =>
      const {'owner', 'manager'}.contains(widget.userRole) && (_isTargetBranch(t) || _isSourceBranch(t));

  bool _isTargetBranch(Transfer t) => widget.currentBranchId != null && t.toBranchId == widget.currentBranchId;

  bool _isSourceBranch(Transfer t) => widget.currentBranchId != null && t.fromBranchId == widget.currentBranchId;

  /// رفض التحويل بسبب — السبب بيظهر للفرع الطالب.
  Future<void> _rejectTransfer(Transfer t) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('رفض التحويل')),
        content: TextField(
          controller: reason,
          decoration: InputDecoration(labelText: tr('سبب الرفض')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('رفض'))),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.inventory.rejectTransfer(t.id!, reason: reason.text.trim()));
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
                child: Text(trf('{count} صنف تحت حد التنبيه', {'count': _shortages.length}),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (_shortages.isNotEmpty && roleAtLeast(widget.userRole, 'manager'))
                FilledButton.icon(
                  onPressed: _createPurchaseOrder,
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                  label: Text(tr('طلب شراء')),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                ),
            ],
          ),
        ),
        Expanded(
          child: _shortages.isEmpty
              ? EmptyState(tr('مفيش نواقص 👌'), icon: Icons.check_circle_outline, onRefresh: _load)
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
                        border: Border.all(color: PharmColors.lineOf(context)),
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
                                    trf('المخزون {boxes} علبة ({strips} شريط) · الحد {min} علبة', {
                                      'boxes': _boxes(s.stockBoxes),
                                      'strips': _qty(s.stockStrips),
                                      'min': _boxes(s.minStockBoxes),
                                    }),
                                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                              ],
                            ),
                          ),
                          InfoPill(
                              text: trf('اطلب {count} علبة', {'count': s.suggestedBoxes}),
                              color: PharmColors.warnOf(context)),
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
        SnackBar(content: Text(tr('التحويل محتاج فرعين على الأقل'))),
      );
      return;
    }
    final items = await _pickTransferItems();
    if (items == null || items.isEmpty || !mounted) return;

    final from = await _pickBranch(tr('من فرع'), widget.currentBranchId ?? widget.branches.first.id);
    if (from == null || !mounted) return;
    var to = await _pickBranch(tr('إلى فرع'), widget.branches.firstWhere((b) => b.id != from).id);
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
                trailing: b.id == initial ? Icon(Icons.check, color: PharmColors.primaryOf(context)) : null,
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
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PurchaseOrdersScreen(products: widget.products),
    ));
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
          Text(tr('اختار الأصناف والكميات'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: tr('ابحث عن صنف'),
              prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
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
                  subtitle: Text(
                      trf('متاح {count}', {
                        'count': formatPacks(line.strips.toDouble(),
                            stripsPerBox: line.product.unitsPerBox.toDouble(),
                            unitsPerStrip: line.product.unitsPerStrip.toDouble(),
                            unitLabel: line.product.unitKindLabel),
                      }),
                      style: const TextStyle(fontSize: 11)),
                  // خانتين: عدد العلب + عدد الشرائط (الكمية الداخلية بالشريط).
                  trailing: SizedBox(
                    width: 128,
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: InputDecoration(hintText: '0', isDense: true, labelText: tr('علبة')),
                            onChanged: (v) {
                              final boxes = int.tryParse(v) ?? 0;
                              final strips = _qty[id] ?? 0;
                              final perBox = line.product.unitsPerBox <= 0 ? 1 : line.product.unitsPerBox;
                              final rest = strips % perBox;
                              final total = boxes * perBox + rest;
                              if (total > 0) {
                                _qty[id] = total;
                              } else {
                                _qty.remove(id);
                              }
                              setState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            decoration: InputDecoration(hintText: '0', isDense: true, labelText: tr('شريط')),
                            onChanged: (v) {
                              final strips = int.tryParse(v) ?? 0;
                              final perBox = line.product.unitsPerBox <= 0 ? 1 : line.product.unitsPerBox;
                              final boxes = (_qty[id] ?? 0) ~/ perBox;
                              final total = boxes * perBox + strips;
                              if (total > 0) {
                                _qty[id] = total;
                              } else {
                                _qty.remove(id);
                              }
                              setState(() {});
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          PrimaryButton(
            label: trf('متابعة ({count} صنف)', {'count': _qty.length}),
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
