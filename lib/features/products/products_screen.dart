import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import '../../data/permissions.dart';
import '../../data/import_service.dart';
import 'import_products_screen.dart';

import '../../app/qty_format.dart';
import '../../app/theme.dart';
import '../../data/auto_sync.dart';
import '../../data/catalog_sync.dart';
import '../../data/api_client.dart';
import '../../data/product_repository.dart';
import '../../data/stock_math.dart';
import '../../widgets/common.dart';
import 'product_detail_screen.dart';
import 'product_forms.dart';

/// قائمة الأصناف — بحث وفلتر، وقراءة كلها من القاعدة المحلية.
class ProductsScreen extends StatefulWidget {
  const ProductsScreen({
    super.key,
    required this.repository,
    this.onOpenProduct,
    this.onPull,
    this.role = '',
  });

  final ProductRepository repository;
  final void Function(ProductRow row)? onOpenProduct;

  /// سحب الأصناف من السيرفر (بيتمرر من الرئيسية اللي معاها عميل الـAPI).
  final Future<String> Function()? onPull;

  /// دور المستخدم — بيحدد مين يقدر يحذف تشغيلة.
  final String role;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _search = TextEditingController();
  ProductFilter _filter = ProductFilter.all;
  List<ProductRow> _rows = const [];
  bool _loading = true;
  bool _pulling = false;
  String? _pullError;

  @override
  void initState() {
    super.initState();
    _load();
    // فتح الأصناف = سحب فوري (تفاضلي) عشان التعديلات توصل بسرعة.
    unawaited(AutoSync.instance.pullSoon());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// سحب الأصناف من السيرفر (لو الجدول المحلي فاضي أو عايز أحدث نسخة).
  Future<void> _pull() async {
    final pull = widget.onPull;
    if (pull == null) {
      // الشاشة اتفتحت من غير مسار سحب — بنعمل السحب بنفسنا بدل ما الزرار مايعملش حاجة.
      setState(() => _pulling = true);
      try {
        final api = await ApiClient.fromSettings();
        final report = await CatalogSync(api: api).pullAll();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(report.summary)));
        await _load();
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(trf('تعذر السحب: {error}', {'error': e}))));
      } finally {
        if (mounted) setState(() => _pulling = false);
      }
      return;
    }
    setState(() {
      _pulling = true;
      _pullError = null;
    });
    try {
      final message = await pull();
      if (!mounted) return;
      setState(() => _pullError = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _pullError = '$e');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trf('تعذر السحب: {error}', {'error': '\$e'}))));
    } finally {
      if (mounted) setState(() => _pulling = false);
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await widget.repository.list(query: _search.text, filter: _filter);
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _openAdd() async {
    final saved = await showProductForm(context, repository: widget.repository);
    if (saved) _load();
  }

  Future<void> _openDetail(ProductRow row) async {
    if (widget.onOpenProduct != null) {
      widget.onOpenProduct!(row);
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductDetailScreen(
        repository: widget.repository,
        productId: row.product.id!,
        role: widget.role,
      ),
    ));
    _load();
  }

  /// الاستيراد من المالك/المدير بس.
  bool get _canImport => Permissions.seesInventoryValue(widget.role);

  Future<void> _openImport() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const ImportProductsScreen(autoPick: true),
    ));
    _load();
  }

  /// تنزيل قالب CSV ومشاركته (نفس اللي في شاشة الاستيراد).
  Future<void> _downloadTemplate() async {
    final text = ImportService.template();
    final file = File(p.join(Directory.systemTemp.path, tr('قالب_استيراد_الأصناف.csv')));
    await file.writeAsString(text);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: tr('قالب استيراد الأصناف')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الأصناف والتشغيلات')),
        actions: [
          if (widget.onPull != null)
            IconButton(
              tooltip: tr('اسحب الأصناف من السيرفر'),
              onPressed: _pulling ? null : _pull,
              icon: _pulling
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cloud_download_outlined),
            ),
          IconButton(
            tooltip: tr('استيراد من إكسل'),
            onPressed: _canImport ? () => _openImport() : null,
            icon: const Icon(Icons.upload_file_rounded),
          ),
          IconButton(tooltip: tr('تحديث'), onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        backgroundColor: PharmColors.primaryOf(context),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('صنف جديد')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            // زرار الاستيراد ظاهر دايمًا تحت البحث (مش مخفي في قائمة).
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _canImport ? () => _openImport() : null,
                    icon: const Icon(Icons.upload_file_rounded, size: 18),
                    label: Text(tr('استيراد من ملف'), style: const TextStyle(fontSize: 13)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _downloadTemplate,
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: Text(tr('تنزيل القالب'), style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ),
          if (!_canImport)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text(tr('الاستيراد للمالك والمدير فقط — اطلب من المدير يرفع الملف.'),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              controller: _search,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: tr('ابحث بالاسم أو الباركود أو المادة الفعالة'),
                prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: Icon(Icons.close_rounded, color: PharmColors.mutedOf(context)),
                        onPressed: () {
                          _search.clear();
                          _load();
                        },
                      ),
              ),
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _chip(tr('الكل'), ProductFilter.all),
                _chip(tr('متوفر'), ProductFilter.available),
                _chip(tr('قارب على النفاد'), ProductFilter.low),
                _chip(tr('ناقص'), ProductFilter.out),
                _chip(tr('قرب انتهاء'), ProductFilter.nearExpiry),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
                : _rows.isEmpty
                    ? _empty()
                    : RefreshIndicator(
                        onRefresh: _load,
                        color: PharmColors.primaryOf(context),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
                          itemCount: _rows.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (_, i) => _tile(_rows[i]),
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, ProductFilter f) {
    final active = _filter == f;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: active,
        onSelected: (_) {
          setState(() => _filter = f);
          _load();
        },
        labelStyle: TextStyle(
          color: active ? Colors.white : PharmColors.mutedOf(context),
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          fontSize: 12.5,
        ),
        selectedColor: PharmColors.primaryOf(context),
        backgroundColor: Colors.white,
        showCheckmark: false,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(30),
          side: BorderSide(color: active ? PharmColors.primaryOf(context) : PharmColors.lineOf(context)),
        ),
      ),
    );
  }

  Widget _empty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.medication_outlined, size: 52, color: PharmColors.lineOf(context)),
            SizedBox(height: 12),
            Text(
              _search.text.isEmpty ? tr('مفيش أصناف لسه.') : tr('مفيش نتايج للبحث ده.'),
              style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 14),
              textAlign: TextAlign.center,
            ),
            if (_pullError != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(trf('آخر محاولة سحب فشلت: {error}', {'error': _pullError}),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: PharmColors.dangerOf(context), fontSize: 12)),
              ),
            ],
            if (_search.text.isEmpty && widget.onPull != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _pulling ? null : _pull,
                icon: const Icon(Icons.cloud_download_outlined, size: 18),
                label: Text(tr('اسحب الأصناف من السيرفر')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tile(ProductRow row) {
    final p = row.product;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openDetail(row),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: PharmColors.mintSoftOf(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.medication_liquid_outlined, color: PharmColors.primaryOf(context)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (p.activeIngredient.isNotEmpty) p.activeIngredient,
                      if (p.barcode.isNotEmpty) p.barcode,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _stockPill(row),
                      SizedBox(width: 8),
                      Text(trf('شريط {price}', {'price': p.priceStrip.toStringAsFixed(2)}),
                          style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                    ],
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_left_rounded, color: PharmColors.mutedOf(context)),
          ],
        ),
      ),
    );
  }

  Widget _stockPill(ProductRow row) {
    final state = row.state;
    final sellable = formatPacks(row.sellable,
        stripsPerBox: row.product.unitsPerBox.toDouble(),
        unitsPerStrip: row.product.unitsPerStrip.toDouble(),
        unitLabel: row.product.unitKindLabel);
    late String label;
    late Color color;
    switch (state) {
      case StockState.available:
        label = trf('متوفر {count}', {'count': sellable});
        color = PharmColors.primaryOf(context);
      case StockState.low:
        label = trf('قارب {count}', {'count': sellable});
        color = PharmColors.warnOf(context);
      case StockState.out:
        label = tr('ناقص');
        color = PharmColors.dangerOf(context);
      case StockState.expiredOnly:
        label = tr('منتهي الصلاحية');
        color = PharmColors.dangerOf(context);
    }
    return InfoPill(text: label, color: color);
  }
}
