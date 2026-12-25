import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/product_repository.dart';

/// بند في الطلب/الروشتة: صنف + كمية بالشريط — نفس حقول الموقع
/// (`product_id` + `qty_strips`).
class OrderItemLine {
  OrderItemLine({required this.productId, required this.name, this.qtyStrips = 1});
  final int productId;
  final String name;
  double qtyStrips;
}

/// محرر بنود بسيط: زرار «إضافة صنف» بيفتح بحث في الأصناف، وكل بند له كمية
/// بالشريط وزرار حذف. التطبيق مابيحسبش سعر — السيرفر هو اللي بيحسب.
class OrderItemsEditor extends StatefulWidget {
  const OrderItemsEditor({
    super.key,
    required this.lines,
    this.repository,
    this.branchId,
    this.onChanged,
  });

  final List<OrderItemLine> lines;
  final ProductRepository? repository;
  final int? branchId;
  final VoidCallback? onChanged;

  @override
  State<OrderItemsEditor> createState() => _OrderItemsEditorState();
}

class _OrderItemsEditorState extends State<OrderItemsEditor> {
  late final ProductRepository _repo = widget.repository ?? ProductRepository();

  Future<void> _add() async {
    final picked = await showModalBottomSheet<({int id, String name})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ProductPicker(repository: _repo, branchId: widget.branchId),
    );
    if (picked == null || !mounted) return;
    setState(() => widget.lines.add(OrderItemLine(productId: picked.id, name: picked.name)));
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < widget.lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(widget.lines[i].name,
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                ),
                SizedBox(
                  width: 84,
                  child: TextFormField(
                    initialValue: _qty(widget.lines[i].qtyStrips),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr('كمية (شريط)'), isDense: true),
                    onChanged: (v) {
                      widget.lines[i].qtyStrips = double.tryParse(v.trim()) ?? 0;
                      widget.onChanged?.call();
                    },
                  ),
                ),
                IconButton(
                  tooltip: tr('حذف'),
                  icon: Icon(Icons.close_rounded, color: PharmColors.dangerOf(context)),
                  onPressed: () {
                    setState(() => widget.lines.removeAt(i));
                    widget.onChanged?.call();
                  },
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(tr('إضافة صنف')),
          ),
        ),
      ],
    );
  }

  String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// بحث في أصناف الفرع واختيار صنف.
class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.repository, this.branchId});
  final ProductRepository repository;
  final int? branchId;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  final _search = TextEditingController();
  List<ProductRow> _rows = const [];
  bool _loading = true;
  String? _error;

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
    try {
      final rows = await widget.repository.page(query: _search.text, limit: 40, branchId: widget.branchId);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.75;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _search,
                autofocus: true,
                onChanged: (_) => _load(),
                decoration: InputDecoration(
                  hintText: tr('ابحث عن صنف'),
                  prefixIcon: const Icon(Icons.search_rounded),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : (_error != null
                      ? Center(child: Text(_error!, textAlign: TextAlign.center))
                      : ListView.builder(
                          itemCount: _rows.length,
                          itemBuilder: (_, i) {
                            final p = _rows[i].product;
                            final serverId = p.serverId ?? 0;
                            return ListTile(
                              title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text(p.category, style: TextStyle(color: PharmColors.mutedOf(context))),
                              onTap: serverId <= 0
                                  ? null
                                  : () => Navigator.of(context).pop((id: serverId, name: p.name)),
                            );
                          },
                        )),
            ),
          ],
        ),
      ),
    );
  }
}
