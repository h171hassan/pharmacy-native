import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/qty_format.dart';
import '../../app/theme.dart';
import '../../data/product_models.dart';
import '../../data/product_repository.dart';
import '../../data/settings_repository.dart';
import '../../data/stock_math.dart';
import '../../widgets/common.dart';
import 'product_forms.dart';

/// تفاصيل صنف: بياناته، رصيده، تشغيلاته بترتيب FEFO، وبدائله.
class ProductDetailScreen extends StatefulWidget {
  const ProductDetailScreen({
    super.key,
    required this.repository,
    required this.productId,
    this.role = '',
  });

  final ProductRepository repository;
  final int productId;

  /// دور المستخدم — حذف التشغيلة للمالك والمدير بس.
  final String role;

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  Product? _product;
  List<Batch> _batches = const [];
  List<ProductRow> _substitutes = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final product = await widget.repository.byId(widget.productId);
    if (product == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final batches = await widget.repository.batchesFor(widget.productId);
    // البدائل من السيرفر (نفس المادة الفعالة) ولو مش متاح نرجع للحساب المحلي.
    var subs = const <ProductRow>[];
    final serverId = product.serverId;
    if (serverId != null && product.activeIngredient.trim().isNotEmpty) {
      try {
        subs = await widget.repository.alternatives(serverId);
      } catch (_) {
        subs = const [];
      }
    }
    if (subs.isEmpty) subs = await widget.repository.substitutesFor(product);
    if (!mounted) return;
    setState(() {
      _product = product;
      _batches = batches;
      _substitutes = subs;
      _loading = false;
    });
  }

  List<BatchLike> get _likes => _batches.map((b) => b.toLike()).toList();

  @override
  Widget build(BuildContext context) {
    final product = _product;
    return Scaffold(
      appBar: AppBar(
        title: Text(product?.name ?? tr('الصنف')),
        actions: [
          if (product != null)
            IconButton(
              tooltip: tr('تعديل الصنف'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () async {
                final saved = await showProductForm(context, repository: widget.repository, initial: product);
                if (saved) _load();
              },
            ),
        ],
      ),
      floatingActionButton: product == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () async {
                final saved = await showBatchForm(context,
                    repository: widget.repository,
                    productId: product.id!,
                    stripsPerBox: product.unitsPerBox);
                if (saved) _load();
              },
              backgroundColor: PharmColors.primaryOf(context),
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('تشغيلة جديدة')),
            ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
          : product == null
              ? Center(child: Text(tr('الصنف مش موجود')))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
                  children: [
                    _summaryCard(product),
                    const SizedBox(height: 14),
                    _statsRow(),
                    const SizedBox(height: 18),
                    Text(tr('التشغيلات (الأقرب انتهاءً أولًا)'),
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    if (_batches.isEmpty)
                      _hint(tr('مفيش تشغيلات للصنف ده. أضف تشغيلة عشان يظهر في الكاشير.'))
                    else
                      ..._fefoList(),
                    const SizedBox(height: 18),
                    Text(tr('البدائل'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 10),
                    if (_substitutes.isEmpty)
                      _hint(product.activeIngredient.trim().isEmpty
                          ? tr('مفيش مادة فعالة مسجلة للصنف، فمفيش بدائل مقترحة.')
                          : tr('مفيش بدائل بنفس المادة الفعالة.'))
                    else
                      ..._substitutes.map(_substituteTile),
                  ],
                ),
    );
  }

  Widget _summaryCard(Product p) {
    return PharmCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: PharmColors.mintOf(context), borderRadius: BorderRadius.circular(13)),
                child: Icon(Icons.medication_liquid_outlined, color: PharmColors.primaryOf(context)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    if (p.activeIngredient.isNotEmpty)
                      Text(p.activeIngredient,
                          style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
                  ],
                ),
              ),
            ],
          ),
          const Divider(),
          _row(tr('الباركود'), p.barcode.isEmpty ? tr('لسه ما اتولّدش — بيتولّد من السيرفر') : p.barcode, mono: true),
          if (p.activeIngredient.trim().isNotEmpty) _row(tr('المادة الفعالة'), p.activeIngredient),
          _row(tr('الشركة'), p.company.isEmpty ? '—' : p.company),
          _row(tr('سعر العلبة'), p.boxPrice > 0
              ? trf('{price} ج.م{extra}', {
                  'price': p.boxPrice.toStringAsFixed(2),
                  'extra': p.unitsPerBox > 1
                      ? trf(' ({count} شريط)', {'count': p.unitsPerBox})
                      : '',
                })
              : '—'),
          _row(tr('سعر الشريط'),
              p.stripPrice > 0
                  ? trf('{price} ج.م', {'price': p.stripPrice.toStringAsFixed(2)})
                  : '—'),
          if (p.canSellUnit)
            _row(
                trf('سعر {unit}', {'unit': p.unitKindLabel}),
                trf('{price} ج.م{extra}', {
                  'price': p.singleUnitPrice.toStringAsFixed(2),
                  'extra': p.unitsPerStrip > 0
                      ? trf(' ({count} {unit}/شريط)',
                          {'count': p.unitsPerStrip, 'unit': p.unitKindLabel})
                      : '',
                })),
          if (p.unitKind.isNotEmpty) _row(tr('نوع الوحدة'), p.unitKindLabel),
          _row(tr('شريط في العلبة'), '${p.unitsPerBox}'),
        ],
      ),
    );
  }

  Widget _statsRow() {
    final sellable = StockMath.sellableStrips(_likes);
    final total = StockMath.totalStrips(_likes);
    final expired = total - sellable;
    final avgCost = StockMath.averageCost(_likes);
    return Row(
      children: [
        _stat(
            tr('صالح للصرف'),
            formatPacks(sellable.toDouble(),
                stripsPerBox: _product?.unitsPerBox.toDouble() ?? 0,
                unitsPerStrip: _product?.unitsPerStrip.toDouble() ?? 0,
                unitLabel: _product?.unitKindLabel),
            PharmColors.primaryOf(context)),
        const SizedBox(width: 10),
        _stat(tr('منتهي'), '$expired', expired > 0 ? PharmColors.dangerOf(context) : PharmColors.mutedOf(context)),
        const SizedBox(width: 10),
        _stat(tr('متوسط التكلفة'), avgCost.toStringAsFixed(2), PharmColors.mutedOf(context)),
      ],
    );
  }

  Widget _stat(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Column(
          children: [
            Text(value,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: color)),
            SizedBox(height: 2),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11)),
          ],
        ),
      ),
    );
  }

  List<Widget> _fefoList() {
    final ordered = StockMath.fefoOrder(_likes);
    final expired = _batches.where((b) => StockMath.isExpired(b.toLike())).toList();
    final widgets = <Widget>[];
    var index = 0;
    for (final like in ordered) {
      index++;
      final batch = _batches.firstWhere((b) => b.id == like.id);
      widgets.add(_batchTile(batch, index, expired: false));
      widgets.add(const SizedBox(height: 8));
    }
    for (final batch in expired) {
      widgets.add(_batchTile(batch, null, expired: true));
      widgets.add(const SizedBox(height: 8));
    }
    return widgets;
  }

  Widget _batchTile(Batch b, int? order, {required bool expired}) {
    final near = StockMath.isNearExpiry(b.toLike());
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: expired ? PharmColors.dangerOf(context).withValues(alpha: 0.4) : PharmColors.lineOf(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: expired
                  ? PharmColors.dangerOf(context).withValues(alpha: 0.1)
                  : (near ? PharmColors.warnOf(context).withValues(alpha: 0.12) : PharmColors.mintSoftOf(context)),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              order?.toString() ?? '✕',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
                color: expired ? PharmColors.dangerOf(context) : (near ? PharmColors.warnOf(context) : PharmColors.primaryOf(context)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(b.batchNo.isEmpty ? tr('بدون رقم') : b.batchNo,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                Text(
                  trf('{expiry} · {qty} شريط · {cost} ج.م', {
                    'expiry': b.expiryDate.isEmpty ? tr('بدون صلاحية') : b.expiryDate,
                    'qty': b.qtyStrips,
                    'cost': b.costStrip.toStringAsFixed(2),
                  }),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                ),
              ],
            ),
          ),
          if (expired)
            InfoPill(text: tr('منتهي'), color: PharmColors.dangerOf(context))
          else if (near)
            InfoPill(text: tr('قرب ينتهي'), color: PharmColors.warnOf(context)),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, color: PharmColors.mutedOf(context), size: 20),
            onSelected: (value) async {
              if (value == 'edit') {
                final saved = await showBatchForm(context,
                    repository: widget.repository, productId: widget.productId, initial: b);
                if (saved) _load();
              } else if (value == 'delete') {
                // حذف التشغيلة بيشيل كمية من المخزون — للمالك والمدير بس.
                if (!roleAtLeast(widget.role, 'manager')) return;
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(tr('حذف التشغيلة')),
                    content: Text(trf('حذف التشغيلة {batch} من الجهاز؟ العملية هتتم مزامنتها مع السيرفر.',
                        {'batch': b.batchNo})),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حذف'))),
                    ],
                  ),
                );
                if (ok == true && b.id != null) {
                  await widget.repository.deleteBatch(b.id!);
                  _load();
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(tr('تعديل'))),
              if (roleAtLeast(widget.role, 'manager'))
                PopupMenuItem(value: 'delete', child: Text(tr('حذف'))),
            ],
          ),
        ],
      ),
    );
  }

  /// فرق السعر عن الصنف الحالي (أرخص/أغلى).
  String _priceDiff(Product other) {
    final base = _product?.stripPrice ?? 0;
    if (base <= 0 || other.stripPrice <= 0) return '';
    final diff = other.stripPrice - base;
    if (diff.abs() < 0.01) return tr('نفس السعر');
    return diff < 0
        ? trf('أرخص {amount}', {'amount': diff.abs().toStringAsFixed(2)})
        : trf('أغلى {amount}', {'amount': diff.toStringAsFixed(2)});
  }

  String _qty(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    final text = v.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  Widget _substituteTile(ProductRow row) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ProductDetailScreen(
              repository: widget.repository,
              productId: row.product.id!,
            ),
          ));
          _load();
        },
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: PharmColors.lineOf(context)),
          ),
          child: Row(
            children: [
              Icon(Icons.swap_horiz_rounded, color: PharmColors.primaryOf(context), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(row.product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(trf('{amount} ج.م', {'amount': row.product.stripPrice.toStringAsFixed(2)}),
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5)),
                  Text(_priceDiff(row.product), style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
                ],
              ),
              const SizedBox(width: 8),
              InfoPill(
                text: row.sellable > 0
                    ? trf('متاح {qty}', {'qty': _qty(row.sellable)})
                    : tr('غير متوفر'),
                color: row.sellable > 0 ? PharmColors.primaryOf(context) : PharmColors.dangerOf(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String label, String value, {bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
          ),
          Expanded(
            child: Text(
              value,
              textDirection: mono ? TextDirection.ltr : null,
              style: TextStyle(
                fontSize: mono ? 12 : 13,
                fontWeight: FontWeight.w600,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint(String text) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: PharmColors.mintSoftOf(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(text, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5, height: 1.6)),
      );
}
