import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/delivery_models.dart';
import '../../data/delivery_repository.dart';
import '../../data/product_repository.dart';
import '../../widgets/common.dart';
import 'order_items_editor.dart';

/// طلبات أونلاين والتوصيل — نفس تبويب الموقع: قايمة طلبات، طلب جديد، تغيير
/// الحالة وتعيين مندوب، وتفاصيل الطلب. الخصم من المخزون FEFO على السيرفر.
class OnlineOrdersScreen extends StatefulWidget {
  const OnlineOrdersScreen({
    super.key,
    this.repository,
    this.products,
    this.branches = const [],
    this.branchId,
    this.role = '',
  });

  final DeliveryRepository? repository;
  final ProductRepository? products;
  final List<({int id, String name})> branches;
  final int? branchId;
  final String role;

  @override
  State<OnlineOrdersScreen> createState() => _OnlineOrdersScreenState();
}

class _OnlineOrdersScreenState extends State<OnlineOrdersScreen> {
  late final DeliveryRepository _repo = widget.repository ?? DeliveryRepository();
  List<OnlineOrder>? _rows;
  List<DeliveryAgent> _agents = const [];
  String? _error;
  bool _loading = true;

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
      final rows = await _repo.orders();
      List<DeliveryAgent> agents = const [];
      try {
        agents = await _repo.agents();
      } catch (_) {
        agents = const [];
      }
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _agents = agents;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = deliveryError(e);
        _loading = false;
      });
    }
  }

  Future<void> _changeStatus(OnlineOrder order, String status) async {
    try {
      await _repo.setOrderStatus(id: order.id, status: status, agentId: order.agentId);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(deliveryError(e))));
    }
  }

  Future<void> _assignAgent(OnlineOrder order, int? agentId) async {
    try {
      await _repo.setOrderStatus(id: order.id, status: order.status, agentId: agentId);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(deliveryError(e))));
    }
  }

  Future<void> _openDetail(OnlineOrder order) async {
    try {
      final detail = await _repo.order(order.id);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => _OrderDetailSheet(detail: detail),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(deliveryError(e))));
    }
  }

  Future<void> _newOrder() async {
    final created = await showModalBottomSheet<({String code, double total})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewOrderSheet(
        repository: _repo,
        products: widget.products,
        branches: widget.branches,
        branchId: widget.branchId,
        agents: _agents,
      ),
    );
    if (created == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(trf('تم إنشاء الطلب {code} — الإجمالي {total}', {
        'code': created.code,
        'total': created.total.toStringAsFixed(2),
      })),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('طلبات أونلاين والتوصيل')),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newOrder,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('طلب توصيل جديد')),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Builder(
          builder: (context) {
            if (_loading && _rows == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error != null && _rows == null) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  ErrorBanner(_error!),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
                ],
              );
            }
            final rows = _rows ?? const <OnlineOrder>[];
            if (rows.isEmpty) {
              return ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(tr('مفيش طلبات توصيل لحد دلوقتي'),
                      textAlign: TextAlign.center, style: TextStyle(color: PharmColors.mutedOf(context))),
                ],
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
              itemCount: rows.length,
              itemBuilder: (_, i) => _card(rows[i]),
            );
          },
        ),
      ),
    );
  }

  Widget _menuButton({
    required String label,
    required List<({String value, String label})> items,
    required ValueChanged<String> onPick,
  }) {
    return PopupMenuButton<String>(
      tooltip: label,
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final i in items) PopupMenuItem<String>(value: i.value, child: Text(i.label)),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5)),
          Icon(Icons.arrow_drop_down_rounded, size: 18, color: PharmColors.mutedOf(context)),
        ],
      ),
    );
  }

  Widget _card(OnlineOrder order) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PharmCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(order.code,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                InfoPill(text: order.statusLabel),
                if (order.source == 'rx') ...[
                  const SizedBox(width: 6),
                  InfoPill(text: tr('روشتة')),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(order.customerName, style: const TextStyle(fontSize: 13.5)),
            Text(
              [order.phone, order.address, order.branchName].where((s) => s.trim().isNotEmpty).join(' · '),
              style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(trf('{amount} ج.م', {'amount': order.total.toStringAsFixed(2)}),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const Spacer(),
              ],
            ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(onPressed: () => _openDetail(order), child: Text(tr('عرض'))),
                // القايمة المنسدلة العادية كانت بتطلع سهم من غير نص على 360،
                // فبنستخدم زرار بيعرض الحالة/المندوب الحالي وبيفتح قايمة.
                _menuButton(
                  label: order.statusLabel,
                  items: [
                    for (final e in orderStatusLabels.entries)
                      (value: e.key, label: e.value),
                  ],
                  onPick: (v) {
                    if (v != order.status) _changeStatus(order, v);
                  },
                ),
                _menuButton(
                  label: order.agentName.trim().isEmpty ? tr('تعيين مندوب') : order.agentName,
                  items: [
                    (value: '__none__', label: tr('بدون مندوب')),
                    for (final a in _agents) (value: '$a.id', label: a.name),
                  ],
                  onPick: (v) => _assignAgent(order, v == '__none__' ? null : int.tryParse(v)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// تفاصيل الطلب — نفس حقول `GET /api/online-orders/:id`.
class _OrderDetailSheet extends StatelessWidget {
  const _OrderDetailSheet({required this.detail});
  final OnlineOrderDetail detail;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trf('طلب {code}', {'code': detail.code}),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('${detail.customerName} · ${detail.phone}'),
              if (detail.address.trim().isNotEmpty) Text(detail.address),
              const SizedBox(height: 4),
              Text(
                [tr(detail.statusLabel), detail.branchName].where((s) => s.trim().isNotEmpty).join(' · '),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
              ),
              if (detail.insuranceNote.trim().isNotEmpty) Text(trf('تأمين: {note}', {'note': detail.insuranceNote})),
              if (detail.note.trim().isNotEmpty) Text(detail.note),
              const Divider(height: 20),
              for (final item in detail.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(item.productName, maxLines: 2, overflow: TextOverflow.ellipsis)),
                      Text(
                        trf('{qty} شريط · {price}', {
                          'qty': _qty(item.qtyStrips),
                          'price': item.total.toStringAsFixed(2),
                        }),
                        style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 20),
              Text(trf('المجموع {amount}', {'amount': detail.subtotal.toStringAsFixed(2)})),
              Text(trf('خصم {amount}', {'amount': detail.discount.toStringAsFixed(2)})),
              Text(trf('توصيل {amount}', {'amount': detail.deliveryFee.toStringAsFixed(2)})),
              const SizedBox(height: 6),
              Text(trf('عند الاستلام {amount} ج.م', {'amount': detail.total.toStringAsFixed(2)}),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
}

/// طلب توصيل جديد — نفس حقول الموقع (عميل، هاتف، عنوان، فرع، رسوم توصيل،
/// مندوب، كود خصم، ملاحظة، أصناف بالشريط).
class _NewOrderSheet extends StatefulWidget {
  const _NewOrderSheet({
    required this.repository,
    required this.products,
    required this.branches,
    required this.branchId,
    required this.agents,
  });

  final DeliveryRepository repository;
  final ProductRepository? products;
  final List<({int id, String name})> branches;
  final int? branchId;
  final List<DeliveryAgent> agents;

  @override
  State<_NewOrderSheet> createState() => _NewOrderSheetState();
}

class _NewOrderSheetState extends State<_NewOrderSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _fee = TextEditingController();
  final _coupon = TextEditingController();
  final _note = TextEditingController();
  final _lines = <OrderItemLine>[];
  int? _branchId;
  int? _agentId;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _branchId = widget.branchId ?? (widget.branches.isEmpty ? null : widget.branches.first.id);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _fee.dispose();
    _coupon.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      setState(() => _error = tr('اسم العميل والهاتف مطلوبين.'));
      return;
    }
    final items = _lines.where((l) => l.qtyStrips > 0).toList();
    if (items.isEmpty) {
      setState(() => _error = tr('أضف صنف واحد على الأقل بكمية أكبر من صفر.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await widget.repository.createOrder(
        customerName: name,
        phone: phone,
        address: _address.text,
        branchId: _branchId,
        deliveryFee: double.tryParse(_fee.text.trim()) ?? 0,
        agentId: _agentId,
        couponCode: _coupon.text,
        note: _note.text,
        items: [for (final l in items) (productId: l.productId, qtyStrips: l.qtyStrips)],
      );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = deliveryError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('طلب توصيل جديد'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextField(controller: _name, decoration: InputDecoration(labelText: tr('اسم العميل'))),
              TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('الهاتف'))),
              TextField(controller: _address, decoration: InputDecoration(labelText: tr('العنوان'))),
              if (widget.branches.isNotEmpty)
                DropdownButtonFormField<int>(
                  initialValue: _branchId,
                  decoration: InputDecoration(labelText: tr('الفرع')),
                  items: [for (final b in widget.branches) DropdownMenuItem(value: b.id, child: Text(b.name))],
                  onChanged: (v) => setState(() => _branchId = v),
                ),
              TextField(
                controller: _fee,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('رسوم التوصيل')),
              ),
              if (widget.agents.isNotEmpty)
                DropdownButtonFormField<int?>(
                  initialValue: _agentId,
                  decoration: InputDecoration(labelText: tr('المندوب')),
                  items: [
                    DropdownMenuItem<int?>(value: null, child: Text(tr('بدون مندوب'))),
                    for (final a in widget.agents) DropdownMenuItem<int?>(value: a.id, child: Text(a.name)),
                  ],
                  onChanged: (v) => setState(() => _agentId = v),
                ),
              TextField(controller: _coupon, decoration: InputDecoration(labelText: tr('كود خصم'))),
              TextField(controller: _note, decoration: InputDecoration(labelText: tr('ملاحظة'))),
              const SizedBox(height: 12),
              Text(tr('الأصناف (شريط)'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              OrderItemsEditor(lines: _lines, repository: widget.products, branchId: _branchId),
              if (_error != null) ...[
                const SizedBox(height: 8),
                ErrorBanner(_error!),
              ],
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(tr('إنشاء الطلب وخصم المخزون')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
