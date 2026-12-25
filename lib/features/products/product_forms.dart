import '../../app/i18n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/product_models.dart';
import '../../data/product_repository.dart';
import '../../widgets/common.dart';
import '../../widgets/qty_input.dart';

/// نموذج إضافة/تعديل صنف. بيرجع true لو اتحفظ.
Future<bool> showProductForm(
  BuildContext context, {
  required ProductRepository repository,
  Product? initial,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ProductSheet(repository: repository, initial: initial),
  );
  return result ?? false;
}

/// نموذج إضافة/تعديل تشغيلة لصنف.
Future<bool> showBatchForm(
  BuildContext context, {
  required ProductRepository repository,
  required int productId,
  Batch? initial,
  int stripsPerBox = 1,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _BatchSheet(
        repository: repository,
        productId: productId,
        initial: initial,
        stripsPerBox: stripsPerBox,
      ),
  );
  return result ?? false;
}

class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: PharmColors.lineOf(context),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductSheet extends StatefulWidget {
  const _ProductSheet({required this.repository, this.initial});

  final ProductRepository repository;
  final Product? initial;

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(text: widget.initial?.name ?? '');
  late final TextEditingController _barcode = TextEditingController(text: widget.initial?.barcode ?? '');
  late final TextEditingController _ingredient =
      TextEditingController(text: widget.initial?.activeIngredient ?? '');
  late final TextEditingController _company = TextEditingController(text: widget.initial?.company ?? '');
  late final TextEditingController _category = TextEditingController(text: widget.initial?.category ?? '');
  late final TextEditingController _priceBox =
      TextEditingController(text: _num(widget.initial?.priceBox));
  late final TextEditingController _priceStrip =
      TextEditingController(text: _num(widget.initial?.priceStrip));
  late final TextEditingController _unitsPerBox =
      TextEditingController(text: '${widget.initial?.unitsPerBox ?? 1}');
  late final TextEditingController _minStrips =
      TextEditingController(text: '${widget.initial?.minStrips ?? 0}');
  bool _busy = false;

  static String _num(double? v) => v == null || v == 0 ? '' : v.toStringAsFixed(2);

  @override
  void dispose() {
    for (final c in [_name, _barcode, _ingredient, _company, _category, _priceBox, _priceStrip, _unitsPerBox, _minStrips]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final product = Product(
      id: widget.initial?.id,
      serverId: widget.initial?.serverId,
      name: _name.text.trim(),
      barcode: _barcode.text.trim(),
      activeIngredient: _ingredient.text.trim(),
      company: _company.text.trim(),
      category: _category.text.trim(),
      priceBox: double.tryParse(_priceBox.text.trim()) ?? 0,
      priceStrip: double.tryParse(_priceStrip.text.trim()) ?? 0,
      unitsPerBox: int.tryParse(_unitsPerBox.text.trim()) ?? 1,
      minStrips: int.tryParse(_minStrips.text.trim()) ?? 0,
      isActive: widget.initial?.isActive ?? true,
    );
    await widget.repository.saveProduct(product);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: widget.initial == null ? tr('إضافة صنف') : tr('تعديل صنف'),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldLabel(tr('اسم الصنف')),
            TextFormField(
              controller: _name,
              decoration: InputDecoration(hintText: tr('مثال: أوجمنتين ١ جم')),
              validator: (v) => (v == null || v.trim().isEmpty) ? tr('اسم الصنف مطلوب') : null,
            ),
            const SizedBox(height: 12),
            FieldLabel(tr('الباركود'),
                hint: tr('اختياري. لو سايبه فاضي السيرفر بيولّد باركود تلقائي')),
            TextFormField(
              controller: _barcode,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(hintText: '6221000000000'),
            ),
            const SizedBox(height: 12),
            FieldLabel(tr('المادة الفعالة'), hint: tr('بتستخدم في البدائل')),
            TextFormField(
              controller: _ingredient,
              decoration: InputDecoration(hintText: tr('أموكسيسيلين + كلافولانيك')),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldLabel(tr('سعر العلبة')),
                      TextFormField(
                        controller: _priceBox,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: const InputDecoration(hintText: '0.00'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldLabel(tr('سعر الشريط')),
                      TextFormField(
                        controller: _priceStrip,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                        decoration: const InputDecoration(hintText: '0.00'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldLabel(tr('شريط في العلبة')),
                      TextFormField(
                        controller: _unitsPerBox,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldLabel(tr('حد التنبيه (شريط)')),
                      TextFormField(
                        controller: _minStrips,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            PrimaryButton(label: tr('حفظ الصنف'), busy: _busy, onPressed: _save, icon: Icons.save_outlined),
            const SizedBox(height: 8),
            Text(tr('الحفظ بيتم على الجهاز الأول، والمزامنة بتحصل لما النت يرجع.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

class _BatchSheet extends StatefulWidget {
  const _BatchSheet({
    required this.repository,
    required this.productId,
    this.initial,
    this.stripsPerBox = 1,
  });

  final ProductRepository repository;
  final int productId;
  final Batch? initial;

  /// عدد الشرايط في العلبة — خانة الكمية بتتعرض بالعلب والشرايط.
  final int stripsPerBox;

  @override
  State<_BatchSheet> createState() => _BatchSheetState();
}

class _BatchSheetState extends State<_BatchSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _batchNo = TextEditingController(text: widget.initial?.batchNo ?? '');
  /// الكمية بالشريط (الوحدة الداخلية) — بتتجمّع من خانات العلب والشرايط.
  double _qtyStrips = 0;
  late final TextEditingController _cost = TextEditingController(
      text: widget.initial == null || widget.initial!.costStrip == 0
          ? ''
          : widget.initial!.costStrip.toStringAsFixed(2));
  late final TextEditingController _bonus =
      TextEditingController(text: '${widget.initial?.bonusQty ?? 0}');
  DateTime? _expiry;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial?.expiryDate;
    if (initial != null && initial.isNotEmpty) {
      _expiry = DateTime.tryParse(initial);
    }
    _qtyStrips = widget.initial?.exactStrips ?? 0;
  }

  @override
  void dispose() {
    _batchNo.dispose();
    _cost.dispose();
    _bonus.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry ?? now.add(const Duration(days: 365)),
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 12),
      locale: const Locale('ar'),
    );
    if (picked != null) setState(() => _expiry = picked);
  }

  String get _expiryText => _expiry == null
      ? tr('اختر تاريخ الصلاحية')
      : '${_expiry!.year}-${_expiry!.month.toString().padLeft(2, '0')}-${_expiry!.day.toString().padLeft(2, '0')}';

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_expiry == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('تاريخ الصلاحية مطلوب'))));
      return;
    }
    setState(() => _busy = true);
    await widget.repository.saveBatch(Batch(
      id: widget.initial?.id,
      serverId: widget.initial?.serverId,
      productId: widget.productId,
      batchNo: _batchNo.text.trim().isEmpty ? tr('بدون رقم') : _batchNo.text.trim(),
      expiryDate: _expiryText,
      qtyStrips: _qtyStrips.round(),
      exactStrips: _qtyStrips,
      costStrip: double.tryParse(_cost.text.trim()) ?? 0,
      bonusQty: int.tryParse(_bonus.text.trim()) ?? 0,
      branchId: widget.initial?.branchId,
      supplierId: widget.initial?.supplierId,
    ));
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return _SheetShell(
      title: widget.initial == null ? tr('إضافة تشغيلة') : tr('تعديل تشغيلة'),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FieldLabel(tr('رقم التشغيلة')),
            TextFormField(
              controller: _batchNo,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(hintText: 'B-2026-01'),
            ),
            const SizedBox(height: 12),
            FieldLabel(tr('تاريخ الصلاحية')),
            InkWell(
              onTap: _pickExpiry,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: PharmColors.lineOf(context)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.event_outlined, color: PharmColors.mutedOf(context), size: 20),
                    const SizedBox(width: 10),
                    Text(_expiryText,
                        style: TextStyle(
                            color: _expiry == null ? PharmColors.mutedOf(context) : PharmColors.ink,
                            fontWeight: _expiry == null ? FontWeight.w400 : FontWeight.w600)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldLabel(tr('الكمية')),
                      BoxStripQtyInput(
                        stripsPerBox: widget.stripsPerBox,
                        initialStrips: _qtyStrips,
                        onChanged: (v) => _qtyStrips = v,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FieldLabel(tr('تكلفة الشريط')),
                      TextFormField(
                        controller: _cost,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FieldLabel(tr('بونص (شريط)'), hint: tr('اختياري')),
            TextFormField(
              controller: _bonus,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            const SizedBox(height: 18),
            PrimaryButton(
                label: tr('حفظ التشغيلة'), busy: _busy, onPressed: _save, icon: Icons.save_outlined),
          ],
        ),
      ),
    );
  }
}
