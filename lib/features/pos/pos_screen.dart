import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/cart_math.dart';
import '../../data/product_repository.dart';
import '../../data/print_service.dart';
import '../../data/receipt.dart';
import '../../data/api_client.dart';
import '../../data/party_models.dart';
import '../../data/party_repository.dart';
import '../../data/pricing_math.dart';
import '../../data/pricing_repository.dart';
import '../../data/sale_repository.dart';
import '../../widgets/common.dart';

/// الكاشير: بحث/باركود → سلة → دفع → فاتورة محفوظة محليًا في طابور المزامنة.
class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    required this.products,
    required this.sales,
    this.userName = '',
    this.printService,
    this.pharmacyName = '',
    this.branchId,
  });

  final ProductRepository products;
  final SaleRepository sales;
  final String userName;
  final PrintService? printService;
  final String pharmacyName;

  /// الفرع الحالي — منه بتتحدد أسعار البيع.
  final int? branchId;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _search = TextEditingController();
  Cart _cart = const Cart();
  List<ProductRow> _results = const [];
  bool _searching = false;
  int _heldCount = 0;
  Map<int, ({double box, double strip})> _branchPrices = const {};
  List<Offer> _offers = const [];
  PricingSettings _pricing = const PricingSettings();
  List<Customer> _customers = const [];

  @override
  void initState() {
    super.initState();
    _loadHeld();
    _loadBranchPrices();
    _loadPricing();
    _loadCustomers();
  }

  /// أسعار الفرع الحالي — السيرفر بيرفض أي سعر غير سعر الفرع.
  Future<void> _loadBranchPrices() async {
    final prices = await widget.products.branchPrices(widget.branchId);
    if (!mounted) return;
    setState(() => _branchPrices = prices);
  }

  Future<void> _loadCustomers() async {
    final customers = await PartyRepository().customers();
    if (!mounted) return;
    setState(() => _customers = customers);
  }

  /// سطور السلة بشكل يصلح لحساب التسعير.
  List<PricingLine> get _pricingLines => [
        for (final line in _cart.lines)
          PricingLine(
            productId: line.productId,
            category: '',
            unitPrice: line.unitPrice,
            qty: line.strips.toDouble(),
          ),
      ];

  /// العروض وإعدادات الضريبة/التقريب — السيرفر بيحسب الإجمالي بيها.
  Future<void> _loadPricing() async {
    final repo = PricingRepository();
    final offers = await repo.offers();
    final pricing = await repo.settings();
    if (!mounted) return;
    setState(() {
      _offers = offers;
      _pricing = pricing;
    });
  }

  /// إجمالي السلة بنفس معادلة السيرفر (عروض + ضريبة + تقريب).
  CartTotals get _totals => computeTotals(
        _pricingLines,
        offers: _offers,
        manualDiscount: _cart.invoiceDiscount + _cart.linesDiscount,
        taxRate: _pricing.taxRate,
        taxIncluded: _pricing.taxIncluded,
        roundingStep: _pricing.roundingStep,
      );

  ({double box, double strip})? _priceFor(ProductRow row) {
    final serverId = row.product.serverId;
    if (serverId == null) return null;
    return _branchPrices[serverId];
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadHeld() async {
    final held = await widget.sales.heldSales();
    if (!mounted) return;
    setState(() => _heldCount = held.length);
  }

  Future<void> _runSearch(String value) async {
    final q = value.trim();
    if (q.isEmpty) {
      setState(() => _results = const []);
      return;
    }
    setState(() => _searching = true);
    final rows = await widget.products.list(query: q);
    if (!mounted) return;
    setState(() {
      _results = rows;
      _searching = false;
    });
  }

  void _add(ProductRow row, {SellUnit unit = SellUnit.strip}) {
    final p = row.product;
    final branch = _priceFor(row);
    final boxPrice = (branch != null && branch.box > 0) ? branch.box : p.boxPrice;
    final stripPrice = (branch != null && branch.strip > 0) ? branch.strip : p.stripPrice;
    final singlePrice = p.singleUnitPrice;
    final price = switch (unit) {
      SellUnit.box => boxPrice,
      SellUnit.strip => stripPrice,
      SellUnit.unit => singlePrice,
    };
    setState(() {
      _cart = _cart.add(CartLine(
        productId: p.id!,
        name: p.name,
        unitPrice: price,
        qty: 1,
        unit: unit,
        unitsPerBox: p.unitsPerBox,
        unitsPerStrip: p.unitsPerStrip,
        unitLabel: p.unitKindLabel,
        availableStrips: row.sellable.round(),
      ));
      _search.clear();
      _results = const [];
    });
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
    final result = await showModalBottomSheet<_CheckoutResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CheckoutSheet(
        cart: _cart,
        lines: _pricingLines,
        offers: _offers,
        pricing: _pricing,
        customers: _customers,
      ),
    );
    if (result == null) return;

    try {
      final sale = await widget.sales.createSale(
        _cart,
        paymentMethod: result.method,
        paid: result.paid,
        totalOverride: result.total,
        userName: widget.userName,
        branchId: widget.branchId,
        customerId: result.customerId,
        couponCode: result.couponCode,
        loyaltyPoints: result.loyaltyPoints,
      );
      if (!mounted) return;
      setState(() => _cart = const Cart());
      await _showReceipt(sale, result);
    } on SaleException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _showReceipt(SaleResult sale, _CheckoutResult payment) async {
    final items = await widget.sales.itemsOf(sale.saleId);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: PharmColors.primary),
            const SizedBox(width: 8),
            Text(tr('تمت الفاتورة')),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _receiptLine(tr('رقم الفاتورة'), sale.invoiceNo),
                _receiptLine(tr('الإجمالي'), '${sale.total.toStringAsFixed(2)} ج.م'),
                _receiptLine(tr('المدفوع'), '${payment.paid.toStringAsFixed(2)} ج.م'),
                _receiptLine(tr('الباقي'),
                    '${(payment.paid - sale.total).clamp(0, double.infinity).toStringAsFixed(2)} ج.م'),
                const Divider(),
                for (final item in items)
                  _receiptLine(
                    '${item['product_name']} × ${item['qty_strips']}',
                    (item['total'] as num).toStringAsFixed(2),
                  ),
                const Divider(),
                Text(tr('اتحفظت على الجهاز وهتتزامن لما النت يرجع.'),
                    style: TextStyle(color: PharmColors.muted, fontSize: 11.5)),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(
                  text: 'فاتورة ${sale.invoiceNo} — ${sale.total.toStringAsFixed(2)} ج.م'));
              Navigator.pop(ctx);
            },
            child: Text(tr('نسخ')),
          ),
          if (widget.printService != null)
            TextButton(
              onPressed: () async {
                try {
                  await widget.printService!.print(_receiptFor(sale, payment, items));
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('اتبعتت للطباعة — ${widget.printService!.label}')),
                    );
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('تعذرت الطباعة: $e')),
                    );
                  }
                }
              },
              child: Text(tr('طباعة')),
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('تمام'))),
        ],
      ),
    );
  }

  ReceiptData _receiptFor(SaleResult sale, _CheckoutResult payment, List<Map<String, Object?>> items) {
    return ReceiptData(
      pharmacyName: widget.pharmacyName.isEmpty ? tr('نظام الصيدلية') : widget.pharmacyName,
      invoiceNo: sale.invoiceNo,
      dateTime: DateTime.now(),
      cashierName: widget.userName,
      lines: [
        for (final item in items)
          ReceiptLine(
            name: (item['product_name'] ?? '').toString(),
            qty: (item['qty_strips'] as num?) ?? 0,
            unitPrice: (item['price'] as num?)?.toDouble() ?? 0,
            total: (item['total'] as num?)?.toDouble() ?? 0,
          )
      ],
      total: sale.total,
      paid: payment.paid,
      change: (payment.paid - sale.total).clamp(0, double.infinity),
    );
  }

  Widget _receiptLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, color: PharmColors.muted))),
            Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
        ),
      );

  Future<void> _openHeld() async {
    final held = await widget.sales.heldSales();
    if (!mounted) return;
    if (held.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('مفيش فواتير معلّقة'))));
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('الفواتير المعلّقة'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            for (final row in held)
              ListTile(
                leading: const Icon(Icons.pause_circle_outline, color: PharmColors.warn),
                title: Text(
                    '${row['invoice_no'] ?? 'معلّقة'} — ${(row['total'] as num?)?.toStringAsFixed(2) ?? '0'} ج.م'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () {
                        final cart = widget.sales.cartFromHeld(row);
                        if (cart != null) setState(() => _cart = cart);
                        Navigator.pop(ctx);
                      },
                      child: Text(tr('استكمال')),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: PharmColors.danger),
                      onPressed: () async {
                        await widget.sales.cancelHeld((row['id'] as num).toInt());
                        if (ctx.mounted) Navigator.pop(ctx);
                        _loadHeld();
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    _loadHeld();
  }

  Future<void> _hold() async {
    if (_cart.isEmpty) return;
    await widget.sales.holdSale(_cart, userName: widget.userName);
    setState(() => _cart = const Cart());
    _loadHeld();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('اتعلّقت الفاتورة'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الكاشير')),
        actions: [
          Stack(
            children: [
              IconButton(
                  tooltip: tr('الفواتير المعلّقة'),
                  onPressed: _openHeld,
                  icon: const Icon(Icons.pause_circle_outline)),
              if (_heldCount > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: PharmColors.warn, borderRadius: BorderRadius.circular(10)),
                    child: Text('$_heldCount', style: const TextStyle(color: Colors.white, fontSize: 10)),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              autofocus: true,
              onChanged: _runSearch,
              decoration: InputDecoration(
                hintText: tr('امسح الباركود أو ابحث باسم الصنف'),
                prefixIcon: const Icon(Icons.qr_code_scanner_rounded, color: PharmColors.primary),
                suffixIcon: _searching
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : null,
              ),
            ),
          ),
          if (_results.isNotEmpty)
            Container(
              constraints: const BoxConstraints(maxHeight: 240),
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PharmColors.line),
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final row in _results)
                    ListTile(
                      dense: true,
                      title: Text(row.product.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        () {
                          final branch = _priceFor(row);
                          final strip = (branch != null && branch.strip > 0) ? branch.strip : row.product.stripPrice;
                          final box = (branch != null && branch.box > 0) ? branch.box : row.product.boxPrice;
                          final single = row.product.singleUnitPrice;
                          final parts = <String>[
                            '${row.sellable} شريط',
                            'شريط ${strip.toStringAsFixed(2)}',
                            if (box > 0) 'علبة ${box.toStringAsFixed(2)}',
                            if (single > 0 && row.product.canSellUnit)
                              '${row.product.unitKindLabel} ${single.toStringAsFixed(2)}',
                          ];
                          return parts.join(' · ');
                        }(),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: row.sellable > 0 ? () => _add(row) : null,
                            child: Text(tr('شريط')),
                          ),
                          TextButton(
                            onPressed: row.sellable > 0 ? () => _add(row, unit: SellUnit.box) : null,
                            child: Text(tr('علبة')),
                          ),
                          // الوحدة المفردة (قرص/كبسولة/فيال…) لو ليها سعر ومقاس
                          if (row.product.canSellUnit)
                            TextButton(
                              onPressed: row.sellable > 0 ? () => _add(row, unit: SellUnit.unit) : null,
                              child: Text(row.product.unitKindLabel),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.point_of_sale_outlined, size: 54, color: PharmColors.line),
                        const SizedBox(height: 12),
                        Text(tr('السلة فاضية — ابدأ بمسح صنف'),
                            style: TextStyle(color: PharmColors.muted)),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    itemCount: _cart.lines.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final line = _cart.lines[i];
                      return Container(
                        padding: const EdgeInsets.all(12),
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
                                  Text(line.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                  Text(
                                    '${line.unitPrice.toStringAsFixed(2)} ج.م × ${line.qty} ${line.unitName}',
                                    style: const TextStyle(color: PharmColors.muted, fontSize: 11.5),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => setState(() =>
                                  _cart = _cart.updateQty(line.productId, line.unit, line.qty - 1)),
                              icon: const Icon(Icons.remove_circle_outline, color: PharmColors.muted),
                            ),
                            Text('${line.qty}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            IconButton(
                              onPressed: () => setState(() =>
                                  _cart = _cart.updateQty(line.productId, line.unit, line.qty + 1)),
                              icon: const Icon(Icons.add_circle_outline, color: PharmColors.primary),
                            ),
                            SizedBox(
                              width: 66,
                              child: Text(line.total.toStringAsFixed(2),
                                  textAlign: TextAlign.end,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          if (!_cart.isEmpty) _bottomBar(),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: PharmColors.line)),
        boxShadow: [BoxShadow(color: PharmColors.primaryDark.withValues(alpha: 0.06), blurRadius: 14)],
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_cart.itemCount} صنف · ${_cart.stripsCount} شريط',
                  style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
              Text('${_totals.total.toStringAsFixed(2)} ج.م',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
            ],
          ),
          const Spacer(),
          TextButton(onPressed: _hold, child: Text(tr('تعليق'))),
          const SizedBox(width: 6),
          SizedBox(
            width: 130,
            child: FilledButton(
              onPressed: _checkout,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(tr('الدفع')),
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckoutResult {
  const _CheckoutResult({
    required this.method,
    required this.paid,
    required this.total,
    this.customerId,
    this.couponCode = '',
    this.loyaltyPoints = 0,
  });

  final String method;
  final double paid;

  /// الإجمالي المحسوب (نفس إجمالي السيرفر) — هو اللي بيتبعت في الفاتورة.
  final double total;
  final int? customerId;
  final String couponCode;
  final int loyaltyPoints;
}

class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.cart,
    required this.lines,
    required this.offers,
    required this.pricing,
    required this.customers,
  });

  final Cart cart;
  final List<PricingLine> lines;
  final List<Offer> offers;
  final PricingSettings pricing;
  final List<Customer> customers;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  String _method = 'cash';
  final _paid = TextEditingController();
  final _coupon = TextEditingController();
  final _points = TextEditingController();
  int? _customerId;
  double _couponDiscount = 0;
  String? _couponError;
  bool _checkingCoupon = false;

  @override
  void initState() {
    super.initState();
    _syncPaidToTotal();
  }

  void _syncPaidToTotal() {
    _paid.text = _totals.total.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _paid.dispose();
    _coupon.dispose();
    _points.dispose();
    super.dispose();
  }

  Customer? get _customer {
    final id = _customerId;
    if (id == null) return null;
    for (final c in widget.customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  int get _pointsToUse {
    final entered = int.tryParse(_points.text.trim()) ?? 0;
    final available = _customer?.loyaltyPoints ?? 0;
    return entered <= 0 ? 0 : (entered > available ? available : entered);
  }

  double get _loyaltyDiscount => _pointsToUse * 0.5;

  /// الإجمالي الحالي بنفس معادلة السيرفر (عروض + خصم يدوي + كوبون + نقاط + ضريبة + تقريب).
  CartTotals get _totals => computeTotals(
        widget.lines,
        offers: widget.offers,
        manualDiscount: widget.cart.invoiceDiscount + widget.cart.linesDiscount,
        couponDiscount: _couponDiscount,
        loyaltyDiscount: _loyaltyDiscount,
        taxRate: widget.pricing.taxRate,
        taxIncluded: widget.pricing.taxIncluded,
        roundingStep: widget.pricing.roundingStep,
      );

  double get _paidValue => double.tryParse(_paid.text.trim()) ?? 0;

  /// كود الخصم بيتحقق من السيرفر (زي الموقع) وبيرجع قيمة الخصم.
  Future<void> _previewCoupon() async {
    final code = _coupon.text.trim();
    if (code.isEmpty) {
      setState(() {
        _couponDiscount = 0;
        _couponError = null;
      });
      return;
    }
    setState(() {
      _checkingCoupon = true;
      _couponError = null;
    });
    try {
      final api = await ApiClient.fromSettings();
      final res = await api.raw('POST', '/api/coupon/preview', body: {
        'code': code,
        'subtotal': computeTotals(widget.lines, offers: widget.offers).subtotal,
      });
      if (!mounted) return;
      setState(() {
        _couponDiscount = (res['discount'] as num?)?.toDouble() ?? 0;
        _checkingCoupon = false;
      });
      _syncPaidToTotal();
    } catch (e) {
      if (!mounted) return;
      final text = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _couponDiscount = 0;
        _couponError = text;
        _checkingCoupon = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final totals = _totals;
    final payment = CheckoutMath.settle(totals.total, _paidValue);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: PharmColors.line, borderRadius: BorderRadius.circular(4)),
              ),
            ),
            Text('الإجمالي ${totals.total.toStringAsFixed(2)} ج.م',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            if (totals.discountApplied > 0 || totals.taxAmount > 0) ...[
              const SizedBox(height: 6),
              Text(
                [
                  'مجموع ${totals.subtotal.toStringAsFixed(2)}',
                  if (totals.offerDiscount > 0) 'خصم عروض −${totals.offerDiscount.toStringAsFixed(2)}',
                  if (totals.manualDiscount > 0) 'خصم يدوي −${totals.manualDiscount.toStringAsFixed(2)}',
                  if (totals.couponDiscount > 0) 'كود خصم −${totals.couponDiscount.toStringAsFixed(2)}',
                  if (totals.loyaltyDiscount > 0) 'نقاط ولاء −${totals.loyaltyDiscount.toStringAsFixed(2)}',
                  if (totals.taxAmount > 0) 'ضريبة ${totals.taxAmount.toStringAsFixed(2)}',
                  if (totals.roundingAmount != 0)
                    'تقريب ${totals.roundingAmount > 0 ? '+' : ''}${totals.roundingAmount.toStringAsFixed(2)}',
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: PharmColors.muted),
              ),
            ],
            const SizedBox(height: 14),
            if (widget.customers.isNotEmpty) ...[
              DropdownButtonFormField<int?>(
                initialValue: _customerId,
                decoration: InputDecoration(labelText: tr('العميل (للآجل ونقاط الولاء)'), isDense: true),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(tr('بدون عميل'))),
                  for (final c in widget.customers)
                    DropdownMenuItem<int?>(
                      value: c.id,
                      child: Text('${c.name}${c.loyaltyPoints > 0 ? " · ${c.loyaltyPoints} نقطة" : ""}',
                          style: const TextStyle(fontSize: 13)),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _customerId = v;
                  _points.clear();
                }),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _coupon,
                      decoration: InputDecoration(
                        labelText: tr('كود خصم'),
                        isDense: true,
                        errorText: _couponError,
                        suffixIcon: _checkingCoupon
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : IconButton(
                                icon: const Icon(Icons.check_circle_outline, size: 18),
                                onPressed: _previewCoupon,
                                tooltip: tr('تحقق من الكود'),
                              ),
                      ),
                      onSubmitted: (_) => _previewCoupon(),
                    ),
                  ),
                  if (_customer != null && _customer!.loyaltyPoints > 0) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: _points,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: 'نقاط (${_customer!.loyaltyPoints})',
                          isDense: true,
                        ),
                        onChanged: (_) {
                          setState(() {});
                          _syncPaidToTotal();
                        },
                      ),
                    ),
                  ],
                ],
              ),
              SizedBox(height: 10),
            ],
            Row(
              children: [
                for (final m in [
                  ('cash', tr('كاش'), Icons.payments_outlined),
                  ('card', tr('كارت'), Icons.credit_card),
                  ('wallet', tr('محفظة'), Icons.phone_android),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _method = m.$1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _method == m.$1 ? PharmColors.mint : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: _method == m.$1 ? PharmColors.primary : PharmColors.line),
                          ),
                          child: Column(
                            children: [
                              Icon(m.$3,
                                  size: 20,
                                  color: _method == m.$1 ? PharmColors.primary : PharmColors.muted),
                              const SizedBox(height: 4),
                              Text(m.$2, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            FieldLabel(tr('المدفوع')),
            TextField(
              controller: _paid,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: '0.00'),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                InfoPill(
                  text: payment.due > 0
                      ? 'متبقي ${payment.due.toStringAsFixed(2)}'
                      : 'الباقي ${payment.change.toStringAsFixed(2)}',
                  color: payment.due > 0 ? PharmColors.danger : PharmColors.primary,
                ),
                const Spacer(),
                Text('${widget.cart.stripsCount} شريط',
                    style: const TextStyle(color: PharmColors.muted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: tr('تأكيد الدفع'),
              icon: Icons.check_rounded,
              onPressed: () => Navigator.pop(
                context,
                _CheckoutResult(
                  method: _method,
                  paid: _paidValue,
                  total: _totals.total,
                  customerId: _customerId,
                  couponCode: _coupon.text.trim(),
                  loyaltyPoints: _pointsToUse,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
