import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import '../../app/qty_format.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/auto_sync.dart';
import '../../data/cart_math.dart';
import '../../data/cash_math.dart';
import '../../data/inventory_repository.dart';
import '../../data/product_repository.dart';
import '../../data/print_service.dart';
import '../../data/receipt.dart';
import '../../data/active_branch.dart';
import '../../data/api_client.dart';
import '../../data/local_db.dart';
import '../../data/party_models.dart';
import '../../data/product_models.dart';
import '../../data/party_repository.dart';
import '../../data/pharmacy_code.dart';
import '../../data/pricing_math.dart';
import '../../data/pricing_repository.dart';
import '../../data/settings_repository.dart';
import '../../data/sale_repository.dart';
import '../../data/sync_engine.dart';
import '../../widgets/common.dart';
import '../../widgets/qty_input.dart';
import '../../widgets/update_bar.dart';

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
    this.api,
  });

  final ProductRepository products;
  final SaleRepository sales;
  final String userName;
  final PrintService? printService;
  final String pharmacyName;

  /// الفرع الحالي — منه بتتحدد أسعار البيع.
  final int? branchId;

  /// عميل السيرفر — بيه بنرفع الفاتورة فورًا ونتأكد إنها وصلت.
  final ApiClient? api;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> with WidgetsBindingObserver {
  final _search = TextEditingController();
  Cart _cart = const Cart();
  /// قايمة الأصناف اللي بتظهر تحت البحث — بتحمّل بالتدريج مع التمرير.
  List<ProductRow> _browse = const [];
  bool _browseLoading = false;
  bool _browseDone = false;
  final ScrollController _browseScroll = ScrollController();

  /// كود الصيدلية واسم الفرع — للترويسة في الإيصال.
  String _pharmacyCode = '';
  String _branchName = '';

  /// إعدادات الإيصال من السيرفر: التذييل وإظهار الضريبة وبيانات الصيدلية.
  String _receiptFooter = '';
  bool _receiptShowTax = true;
  String _settingsPharmacyName = '';
  String _settingsPhone = '';

  Future<void> _loadReceiptMeta() async {
    try {
      // تذييل الفاتورة وإظهار الضريبة وبيانات الصيدلية من إعدادات التطبيق.
      // الكاشير بيقراها من كاش الإعدادات (بيتحدث مع كل سحب أصناف).
      Map<String, dynamic> invoiceSettings = const {};
      try {
        final raw = await LocalDb.get('invoice_settings');
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) invoiceSettings = decoded.cast<String, dynamic>();
        }
      } catch (_) {
        // مفيش كاش للإعدادات.
      }
      if (invoiceSettings.isEmpty) {
        try {
          final bundle = await SettingsRepository().cached();
          if (bundle != null) invoiceSettings = bundle.settings;
        } catch (_) {
          // مفيش إعدادات مخزنة — الافتراضي.
        }
      }
      final footer = (invoiceSettings['receipt_footer'] ?? '').toString().trim();
      if (footer.isNotEmpty) _receiptFooter = footer;
      final taxRaw = invoiceSettings['receipt_show_tax'];
      if (taxRaw != null && taxRaw.toString().trim().isNotEmpty) {
        final v = taxRaw.toString().trim().toLowerCase();
        _receiptShowTax = v == '1' || v == 'true' || v == 'yes';
      }
      final settingsName = (invoiceSettings['pharmacy_name'] ?? '').toString().trim();
      if (settingsName.isNotEmpty) _settingsPharmacyName = settingsName;
      final settingsPhone = (invoiceSettings['phone'] ?? '').toString().trim();
      if (settingsPhone.isNotEmpty) _settingsPhone = settingsPhone;
      final code = await PharmacyCode.current();
      String branch = '';
      final cache = await LocalDb.get('branch_names_cache');
      final branchId = widget.branchId;
      if (cache != null && cache.isNotEmpty && branchId != null) {
        final map = jsonDecode(cache);
        if (map is Map) branch = (map['$branchId'] ?? '').toString();
      }
      if (!mounted) return;
      setState(() {
        _pharmacyCode = code;
        _branchName = branch;
      });
    } catch (_) {
      // مفيش بيانات — الترويسة بتطبع الاسم بس.
    }
  }
  static const _browsePage = 30;
  bool _searching = false;
  int _heldCount = 0;
  Map<int, ({double box, double strip})> _branchPrices = const {};
  List<Offer> _offers = const [];
  PricingSettings _pricing = const PricingSettings();
  List<Customer> _customers = const [];

  @override
  void initState() {
    super.initState();
    // الفرع اللي الشاشة شغالة عليه — سحب الأصناف بيروح للسيرفر بنفس الفرع.
    ActiveBranch.save(widget.branchId);
    _browseScroll.addListener(() {
      if (_browseScroll.position.pixels >= _browseScroll.position.maxScrollExtent - 200) {
        _loadBrowse();
      }
    });
    WidgetsBinding.instance.addObserver(this);
    // أي مزامنة أو سحب أصناف بيرجّع رصيد جديد — القايمة بتتحدث لوحدها.
    _syncSub = AutoSync.instance.results.listen((_) => _refreshSoon());
    _loadBrowse(reset: true);
    _loadHeld();
    _loadBranchPrices();
    _loadPricing();
    _loadCustomers();
    _loadReceiptMeta();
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
  // سطور التسعير من cart_math: كل سطر بقيمته الحقيقية (إجمالي السطر ÷ الشرائط)،
  // فخصم العرض = قيمة البند × النسبة — مش شرائط × سعر الوحدة.
  List<PricingLine> get _pricingLines => pricingLinesOf(_cart);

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

  /// رصيد الأصناف المعروضة في الفروع التانية (productId → {branchId: شرائط}).
  Map<int, Map<int, double>> _otherStock = const {};
  Map<int, String> _branchNames = const {};

  /// رصيد الأصناف في الفروع التانية من السيرفر (بالاسم) — بيستخدمه العرض
  /// لما يكون الصنف مخزونه صفر في الفرع الحالي.
  Map<int, List<({int branchId, String branch, double qty})>> _serverBranchStock = const {};

  /// آخر مرة سألنا السيرفر عن رصيد الفروع (كاش دقيقة).
  DateTime? _serverStockAt;

  ({double box, double strip})? _priceFor(ProductRow row) {
    final serverId = row.product.serverId;
    if (serverId == null) return null;
    return _branchPrices[serverId];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncSub?.cancel();
    _refreshTimer?.cancel();
    _search.dispose();
    _browseScroll.dispose();
    super.dispose();
  }

  /// الرجوع للتطبيق = أحدث رصيد على طول من غير ما المستخدم يعمل تحديث بنفسه.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshSoon(immediate: true);
  }

  StreamSubscription<AutoSyncResult>? _syncSub;
  Timer? _refreshTimer;

  /// تحديث القايمة والأسعار والفروع بعد أي تغيير في الرصيد (بيع/مزامنة/رجوع).
  void _refreshSoon({bool immediate = false}) {
    if (!mounted) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(immediate ? Duration.zero : const Duration(milliseconds: 700), () async {
      if (!mounted) return;
      // بالتوازي بدل ما نستنى كل واحد ورا التاني.
      await Future.wait([
        _loadBrowse(reset: true),
        _loadBranchPrices(),
        _loadPricing(),
      ]);
    });
  }

  /// تحميل صفحة من الأصناف (أو إعادة من الأول لما البحث يتغير).
  Future<void> _loadBrowse({bool reset = false}) async {
    if (_browseLoading) return;
    if (!reset && _browseDone) return;
    setState(() => _browseLoading = true);
    final offset = reset ? 0 : _browse.length;
    final rows = await widget.products.page(
      query: _search.text,
      offset: offset,
      limit: _browsePage,
      branchId: widget.branchId,
    );
    if (!mounted) return;
    setState(() {
      _browse = reset ? rows : [..._browse, ...rows];
      _browseDone = rows.length < _browsePage;
      _browseLoading = false;
    });
    await _loadOtherBranchStock();
  }

  /// الأصناف اللي مخزونها صفر في فرع الكاشير — بنجيب رصيدها في الفروع التانية
  /// عشان نعرض «متوفر في: فرع … (X شريط)» وزرار طلب تحويل.
  Future<void> _loadOtherBranchStock() async {
    if (widget.branchId == null) return;
    final outIds = [
      for (final row in _browse)
        if (row.sellable <= 0 && row.product.id != null) row.product.id!,
    ];
    if (outIds.isEmpty) return;
    final stock = await widget.products.stockByBranch(outIds);
    final names =
        _branchNames.isEmpty ? await widget.products.branchNames(api: widget.api) : _branchNames;
    // لو مفيش رصيد في الفروع التانية محليًا، بنسأل السيرفر (بيانات الفروع كلها).
    var serverStock = _serverBranchStock;
    final anyLocal = stock.values.any((m) => m.entries.any((e) => e.key != widget.branchId));
    // مش بنسأل السيرفر أكتر من مرة كل دقيقة — القايمة بتتحدث باستمرار.
    final stale = _serverStockAt == null ||
        DateTime.now().difference(_serverStockAt!) > const Duration(minutes: 1);
    if ((!anyLocal || serverStock.isEmpty) && stale) {
      serverStock = await widget.products.stockByBranchFromServer(api: widget.api);
      _serverStockAt = DateTime.now();
    }
    if (!mounted) return;
    setState(() {
      _otherStock = stock;
      _branchNames = names;
      _serverBranchStock = serverStock;
    });
  }

  /// الفروع اللي فيها رصيد للصنف (غير فرعي) من رد السيرفر + كاش
  /// `/api/branches-stock` — كلها وبالكمية، مش أول فرع بس.
  List<({int branchId, String name, double qtyStrips})> _elsewhereBranches(ProductRow row) {
    final p = row.product;
    final byBranch = <int, ({int branchId, String name, double qtyStrips})>{};
    for (final b in p.otherBranches) {
      if (b.branchId == widget.branchId || b.qtyStrips <= 0) continue;
      final name = b.name.trim();
      byBranch[b.branchId] = (
        branchId: b.branchId,
        name: name.isEmpty ? _branchLabel(b.branchId) : name,
        qtyStrips: b.qtyStrips,
      );
    }
    for (final b in p.branchesStock) {
      if (b.branchId == widget.branchId || b.qtyStrips <= 0) continue;
      final prev = byBranch[b.branchId];
      if (prev != null && prev.qtyStrips >= b.qtyStrips) continue;
      byBranch[b.branchId] = (
        branchId: b.branchId,
        name: b.name.trim().isEmpty ? _branchLabel(b.branchId) : b.name.trim(),
        qtyStrips: b.qtyStrips,
      );
    }
    final cached = _serverBranchStock[p.serverId ?? 0] ?? const [];
    for (final b in cached) {
      if (b.branchId == widget.branchId || b.qty <= 0) continue;
      if (b.branch == _branchLabel(widget.branchId ?? 0)) continue;
      final prev = byBranch[b.branchId];
      if (prev != null && prev.qtyStrips >= b.qty) continue;
      byBranch[b.branchId] = (branchId: b.branchId, name: b.branch, qtyStrips: b.qty);
    }
    final list = byBranch.values.toList()..sort((a, b) => b.qtyStrips.compareTo(a.qtyStrips));
    return list;
  }

  /// كل الفروع اللي فيها رصيد للصنف (غير فرع الكاشير) — اسم الفرع كامل.
  List<({int branchId, double qty})> _otherBranches(int productId) {
    final map = _otherStock[productId];
    if (map == null || map.isEmpty) return const [];
    final entries = map.entries.where((e) => e.key != widget.branchId && e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [for (final e in entries) (branchId: e.key, qty: e.value)];
  }

  Future<void> _loadHeld() async {
    final held = await widget.sales.heldSales();
    if (!mounted) return;
    setState(() => _heldCount = held.length);
  }

  Future<void> _runSearch(String value) async {
    setState(() => _searching = true);
    // القايمة بتتفلتر فورًا من نفس المصدر (بالبحث في الاسم/الباركود/المادة الفعالة).
    await _loadBrowse(reset: true);
    if (!mounted) return;
    setState(() => _searching = false);
  }

  /// قايمة الأصناف تحت البحث: اسم، سعر الوحدة، والمخزون — والضغط بيضيف للسلة.
  Widget _productPanel() {
    final rows = _browse;
    return Container(
      height: 240,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PharmColors.line),
      ),
      child: rows.isEmpty && !_browseLoading
          ? Center(
              child: Text(
                _search.text.trim().isEmpty ? tr('مفيش أصناف متسحبة — اسحب من السيرفر') : tr('مفيش نتائج للبحث'),
                style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context)),
              ),
            )
          : ListView.builder(
              controller: _browseScroll,
              itemCount: rows.length + (_browseLoading || !_browseDone ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= rows.length) {
                  return const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))),
                  );
                }
                final row = rows[index];
                final p = row.product;
                final branch = _priceFor(row);
                final strip = (branch != null && branch.strip > 0) ? branch.strip : p.stripPrice;
                final box = (branch != null && branch.box > 0) ? branch.box : p.boxPrice;
                final single = p.singleUnitPrice;
                final out = row.sellable <= 0;
                final otherList = out && p.id != null ? _otherBranches(p.id!) : const <({int branchId, double qty})>[];
                // الفروع التانية من رد السيرفر نفسه — بتتعرض كلها، مش أول فرع بس.
                final serverList = (out && otherList.isEmpty) ? _elsewhereBranches(row) : const [];
                final localElsewhere = otherList.isEmpty ? null : otherList.first;
                final elsewhere = localElsewhere != null || serverList.isNotEmpty;
                return InkWell(
                  onTap: out ? null : () => _add(row, unit: SellUnit.box),
                  child: Opacity(
                    opacity: out && !elsewhere ? 0.45 : 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      // تخطيط عمودي: الاسم كامل، بعده السعر والرصيد،
                      // بعده أزرار الوحدات، والتحذيرات في الآخر — مفيش تراكب.
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          const SizedBox(height: 3),
                          Text(
                            [
                              if (box > 0) trf('علبة {price}', {'price': box.toStringAsFixed(2)}),
                              trf('شريط {price}', {'price': strip.toStringAsFixed(2)}),
                              if (single > 0 && p.canSellUnit)
                                trf('{unit} {price}', {
                                  'unit': p.unitKindLabel,
                                  'price': single.toStringAsFixed(2),
                                }),
                              out
                                  ? tr('مخزون صفر')
                                  : p.stockIsTotal
                                      ? trf('متاح في كل الفروع {qty}', {
                                          'qty': formatPacks(row.sellable,
                                              stripsPerBox: p.unitsPerBox.toDouble(),
                                              unitsPerStrip: p.unitsPerStrip.toDouble(),
                                              unitLabel: p.unitKindLabel),
                                        })
                                      : trf('متاح في {branch} {qty}', {
                                          'branch': _branchWithPrefix(_ownBranchName(p).isEmpty
                                              ? tr('فرعك')
                                              : _ownBranchName(p)),
                                          'qty': formatPacks(row.sellable,
                                              stripsPerBox: p.unitsPerBox.toDouble(),
                                              unitsPerStrip: p.unitsPerStrip.toDouble(),
                                              unitLabel: p.unitKindLabel),
                                        }),
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: elsewhere
                                  ? PharmColors.warn
                                  : (out ? PharmColors.danger : PharmColors.mutedOf(context)),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 4,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton(
                                onPressed: out ? null : () => _add(row, unit: SellUnit.strip),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 30),
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(tr('شريط'), style: const TextStyle(fontSize: 11.5)),
                              ),
                              if (box > 0)
                                OutlinedButton(
                                  onPressed: out ? null : () => _add(row, unit: SellUnit.box),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(tr('علبة'), style: const TextStyle(fontSize: 11.5)),
                                ),
                              if (p.canSellUnit)
                                OutlinedButton(
                                  onPressed: out ? null : () => _add(row, unit: SellUnit.unit),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(0, 30),
                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  child: Text(p.unitKindLabel, style: const TextStyle(fontSize: 11.5)),
                                ),
                              // الفروع التانية: متاح دايمًا — عشان يعرف فين الصنف
                              // لما رصيده مايكفيش الطلب.
                              TextButton.icon(
                                onPressed: () => _showOtherBranches(row),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(0, 30),
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  foregroundColor: PharmColors.primary,
                                ),
                                icon: const Icon(Icons.storefront_outlined, size: 15),
                                label: Text(tr('الفروع الأخرى'), style: const TextStyle(fontSize: 11.5)),
                              ),
                            ],
                          ),
                          if (out && p.stockStrips > 0)
                            Container(
                              width: double.infinity,
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: PharmColors.warn.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: PharmColors.warn.withValues(alpha: 0.5)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.sync_problem_rounded, size: 14, color: PharmColors.warn),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      trf('السيرفر شايف {qty} في فرعك — اعمل تحديث للأصناف',
                                          {
                                            'qty': formatPacks(p.stockStrips,
                                                stripsPerBox: p.unitsPerBox.toDouble(),
                                                unitsPerStrip: p.unitsPerStrip.toDouble(),
                                                unitLabel: p.unitKindLabel),
                                          }),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: PharmColors.warn,
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (elsewhere) ...[
                            if (otherList.isNotEmpty)
                              for (final branch in otherList.take(4))
                                _branchAvailabilityBox(
                                  branchName: _branchLabel(branch.branchId),
                                  qtyStrips: branch.qty,
                                  product: p,
                                  onTransfer:
                                      localElsewhere != null ? () => _requestTransfer(row, branch) : null,
                                )
                            else if (serverList.isNotEmpty)
                              for (final branch in serverList.take(4))
                                _branchAvailabilityBox(
                                  branchName: branch.name,
                                  qtyStrips: branch.qtyStrips,
                                  product: p,
                                  onTransfer: null,
                                ),
                          ]
                          else if (out && p.stockIsTotal && p.branchesStock.isNotEmpty)
                            for (final branch in p.branchesStock.take(4))
                              _branchAvailabilityBox(
                                branchName: branch.name,
                                qtyStrips: branch.qtyStrips,
                                product: p,
                                onTransfer: null,
                              )
                          else if (out)
                            Container(
                              margin: const EdgeInsets.only(top: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: PharmColors.danger.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: PharmColors.danger.withValues(alpha: 0.4)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.block_rounded, size: 14, color: PharmColors.danger),
                                  const SizedBox(width: 5),
                                  Text(tr('غير متوفر في أي فرع'),
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: PharmColors.danger,
                                          fontWeight: FontWeight.w600)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  /// اسم فرعي من رد السيرفر (`branches_stock`) — فاضي لو مش معروف.
  String _ownBranchName(Product p) {
    final id = widget.branchId;
    if (id == null) return '';
    for (final b in p.branchesStock) {
      if (b.branchId == id && b.name.trim().isNotEmpty) return b.name.trim();
    }
    return '';
  }

  /// اسم الفرع زي ما هو لو بيبدأ بـ«فرع»، وإلا بنضيف الكلمة قبله.
  String _branchWithPrefix(String name) {
    final trimmed = name.trim();
    final word = tr('فرع');
    if (trimmed.isEmpty) return word;
    if (trimmed.startsWith(word) || trimmed.toLowerCase().startsWith('branch')) return trimmed;
    return '$word $trimmed';
  }

  /// «الفروع الأخرى» — رصيد الصنف في كل فرع، متاح دايمًا حتى لو عندي رصيد.
  Future<void> _showOtherBranches(ProductRow row) async {
    final p = row.product;
    // تحديث من السيرفر لو الكاش قديم، عشان الأرقام تكون حالّة.
    final stale = _serverStockAt == null ||
        DateTime.now().difference(_serverStockAt!) > const Duration(seconds: 30);
    if (stale && widget.api != null) {
      final fresh = await widget.products.stockByBranchFromServer(api: widget.api);
      if (!mounted) return;
      setState(() {
        _serverBranchStock = fresh;
        _serverStockAt = DateTime.now();
      });
    }
    if (!mounted) return;
    final branches = _elsewhereBranches(row);
    final mine = _ownBranchName(p);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.storefront_outlined, color: PharmColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('الفروع الأخرى'), style: const TextStyle(fontWeight: FontWeight.w700))),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                const SizedBox(height: 6),
                _receiptLine(
                  tr('رصيد فرعك'),
                  formatPacks(row.sellable,
                      stripsPerBox: p.unitsPerBox.toDouble(),
                      unitsPerStrip: p.unitsPerStrip.toDouble(),
                      unitLabel: p.unitKindLabel),
                ),
                if (mine.isNotEmpty) _receiptLine(tr('الفرع'), mine),
                const Divider(),
                if (branches.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(tr('مفيش رصيد للصنف ده في أي فرع تاني.'),
                        style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(ctx))),
                  )
                else
                  for (final b in branches)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.swap_horiz_rounded, size: 15, color: PharmColors.warn),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              trf('{branch} — {qty}', {
                                'branch': _branchWithPrefix(b.name),
                                'qty': formatPacks(b.qtyStrips,
                                    stripsPerBox: p.unitsPerBox.toDouble(),
                                    unitsPerStrip: p.unitsPerStrip.toDouble(),
                                    unitLabel: p.unitKindLabel),
                              }),
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('تمام'))),
        ],
      ),
    );
  }

  /// صندوق «متوفر في فرع …» — اسم الفرع كامل بدون قطع، والكمية بالعلبة والشريط.
  Widget _branchAvailabilityBox({
    required String branchName,
    required double qtyStrips,
    required Product product,
    VoidCallback? onTransfer,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: PharmColors.warn.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: PharmColors.warn.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.swap_horiz_rounded, size: 14, color: PharmColors.warn),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  trf('متوفر في {branch} — {qty}', {
                    'branch': _branchWithPrefix(branchName),
                    'qty': formatPacks(qtyStrips,
                        stripsPerBox: product.unitsPerBox.toDouble(),
                        unitsPerStrip: product.unitsPerStrip.toDouble(),
                        unitLabel: product.unitKindLabel),
                  }),
                  // الاسم كامل: بيلتف على سطرين بدل ما يتقطع بـ«…».
                  maxLines: 3,
                  style: const TextStyle(
                      fontSize: 11.5, color: PharmColors.warn, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (onTransfer != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: onTransfer,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(tr('طلب تحويل'), style: const TextStyle(fontSize: 11.5)),
              ),
            ),
        ],
      ),
    );
  }

  String _branchLabel(int id) {
    final name = _branchNames[id];
    return (name == null || name.isEmpty) ? '${tr('فرع')} $id' : name;
  }

  /// طلب تحويل من الفرع اللي فيه الصنف لفرع الكاشير — بيدخل نفس دورة التحويل.
  Future<void> _requestTransfer(ProductRow row, ({int branchId, double qty}) source) async {
    final product = row.product;
    if (product.id == null) return;
    final controller = TextEditingController(text: _qtyText(source.qty > 10 ? 10 : source.qty));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('طلب تحويل')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${product.name}\n'
                '${tr('من')}: ${_branchLabel(source.branchId)} → ${tr('إلى')}: ${_branchLabel(widget.branchId ?? 0)}',
                style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: tr('الكمية بالشرائط')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إرسال الطلب'))),
        ],
      ),
    );
    if (ok != true) return;
    final qty = int.tryParse(controller.text.trim()) ?? 0;
    if (qty <= 0 || widget.branchId == null) return;
    try {
      await InventoryRepository().createTransfer(
        fromBranchId: source.branchId,
        toBranchId: widget.branchId!,
        items: [TransferItem(productId: product.id!, productName: product.name, qtyStrips: qty)],
        note: tr('طلب تحويل من الكاشير'),
        userName: widget.userName,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('طلب التحويل اتحفظ — بيتنفذ بعد الموافقة والشحن'))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  String _qtyText(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    final text = v.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  Future<void> _add(ProductRow row, {SellUnit unit = SellUnit.box}) async {
    final p = row.product;
    // الصنف اللي اتشال من كتالوج السيرفر مش بيتضاف — السيرفر هيرفض الفاتورة.
    final state = p.id == null ? 'on' : await widget.products.serverState(p.id!);
    if (!mounted) return;
    if (state == 'removed') {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trf('{name}: الصنف مش على السيرفر — اعمل تحديث للأصناف', {'name': p.name})),
        backgroundColor: PharmColors.danger,
      ));
      return;
    }
    if (state == 'unsynced') {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(tr('الصنف لسه ما اترفعش للسيرفر — الفاتورة هتترفض لو اتبعتت قبل ما الصنف يتزامن.')),
      ));
    }
    final branch = _priceFor(row);
    final boxPrice = (branch != null && branch.box > 0) ? branch.box : p.boxPrice;
    final stripPrice = (branch != null && branch.strip > 0) ? branch.strip : p.stripPrice;
    final singlePrice = p.singleUnitPrice;
    final price = unitPriceFor(unit, box: boxPrice, strip: stripPrice, single: singlePrice);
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
        category: p.category,
        availableStrips: row.sellable.round(),
      ));
      _search.clear();
    });
    // بعد الإضافة القايمة ترجع للبداية (الأصناف اللي عليها مخزون الأول).
    if (_browseDone) _loadBrowse(reset: true);
  }

  /// تعديل الكمية بالكتابة اليدوية: خانتين — عدد العلب وعدد الشرائط.
  Future<void> _editQty(CartLine line) async {
    var strips = line.strips;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('كمية {name}', {'name': line.name})),
        content: BoxStripQtyInput(
          stripsPerBox: line.unit == SellUnit.box ? line.unitsPerBox : line.unitsPerBox,
          initialStrips: line.strips,
          maxStrips: line.availableStrips > 0 ? line.availableStrips.toDouble() : null,
          onChanged: (v) => strips = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ'))),
        ],
      ),
    );
    if (!mounted || saved != true) return;
    setState(() => _cart = _cart.setStrips(line.productId, strips));
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
    // الكمية أكبر من المتاح → منع الإتمام برسالة واضحة.
    final over = _cart.lines.where((l) => l.overStock).toList();
    if (over.isNotEmpty) {
      final first = over.first;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trf('الكمية أكبر من المتاح: {name} — متاح {available} شريط', {
          'name': first.name,
          'available': first.availableStrips,
        })),
      ));
      return;
    }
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
        api: widget.api,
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
        paidParts: result.paidParts,
        totals: result.totals,
        creditOverride: result.creditOverride,
        creditOverrideBy: result.creditOverrideBy,
      );
      if (!mounted) return;
      // سطور الفاتورة بخصوماتها — قبل ما السلة تتفضّى.
      final receiptLines = _receiptLinesOf(_cart);
      setState(() => _cart = const Cart());
      final state = await _syncNow(sale);
      if (!mounted) return;
      if (state.status == SaleSyncStatus.rejected) {
        // فاتورة مرفوضة = مش بيع: بتخرج من الوردية والتقارير والدرج، ومفيش طباعة.
        await widget.sales.markRejected(sale.saleId, reason: state.error ?? '');
        if (!mounted) return;
        await _showRejected(sale, state, receiptLines);
        return;
      }
      // الأرصدة اتغيرت بالبيع — القايمة تتحدث على طول.
      _refreshSoon(immediate: true);
      await _showReceipt(sale, result, state, receiptLines);
    } on SaleException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  /// بيحاول يرفع الفاتورة للسيرفر فورًا لو الجهاز متصل، وبيرجّع حالتها
  /// الحقيقية بعد المحاولة — عشان الرسالة تتبع الاتصال الفعلي مش حالة مبدئية.
  Future<SaleSyncState> _syncNow(SaleResult sale) async {
    final api = widget.api;
    if (api == null) return widget.sales.syncState(sale.saleId);
    try {
      await SyncEngine(api: api).push();
    } catch (_) {
      // أي خطأ غير متوقع: الفاتورة محفوظة محليًا وهتتزامن بعدين.
    }
    return widget.sales.syncState(sale.saleId);
  }

  /// سطور الإيصال بخصم كل سطر (عرض/خصم صنف) — بتتعرض وتتطبع تحت الصنف.
  List<ReceiptLine> _receiptLinesOf(Cart cart) {
    final lines = <ReceiptLine>[];
    for (final l in cart.lines) {
      final pricing = PricingLine(
        productId: l.productId,
        category: l.category,
        unitPrice: l.unitPrice,
        qty: l.qty.toDouble(),
      );
      final offer = bestOfferFor(pricing, _offers);
      final discount = round2(l.discount + (offer?.amount ?? 0));
      final label = offer != null && offer.percent > 0
          ? trf('خصم عرض {percent}%', {'percent': _pct(offer.percent)})
          : (l.discount > 0 ? tr('خصم صنف') : '');
      // الكمية والوحدة زي ما اتباعوا: «١ علبة × …» مش «٣ شرائط» باسم علبة.
      lines.add(ReceiptLine(
        name: l.name,
        qty: l.qty,
        unitPrice: l.unitPrice,
        total: round2(l.gross),
        discount: discount,
        discountLabel: label,
        unitLabel: l.unit == SellUnit.box
            ? tr('علبة')
            : l.unit == SellUnit.strip
                ? tr('شريط')
                : (l.unitLabel.isEmpty ? tr('قرص') : l.unitLabel),
      ));
    }
    return lines;
  }

  static String _pct(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// فاتورة السيرفر رفضها: مفيش علامة نجاح، والسبب بالحرف، مع «حاول تاني» و«احذف البند».
  Future<void> _showRejected(
      SaleResult sale, SaleSyncState sync, List<ReceiptLine> receiptLines) async {
    final reason = (sync.error ?? '').trim();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: PharmColors.danger),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('فاتورة لم تُحفظ'))),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _receiptLine(tr('رقم الفاتورة'), sale.invoiceNo),
                const Divider(),
                for (final line in receiptLines)
                  _receiptLine('${line.name} × ${line.qty}', line.total.toStringAsFixed(2)),
                const Divider(),
                Text(
                  reason.isEmpty ? tr('السيرفر رفض الفاتورة.') : reason,
                  style: const TextStyle(color: PharmColors.danger, fontSize: 12.5),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('الفاتورة دي مش محسوبة في الوردية ولا التقارير ولا الدرج، ومش هتتطبع.'),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final again = await widget.sales.retryRejected(sale.saleId, api: widget.api);
              if (!mounted) return;
              if (again) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(tr('اتحفظت الفاتورة على السيرفر بعد إعادة المحاولة.'))));
                return;
              }
              final fresh = await widget.sales.syncState(sale.saleId);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(trf('لسه مرفوضة: {reason}',
                    {'reason': fresh.error ?? tr('سبب غير معروف')})),
              ));
            },
            child: Text(tr('حاول تاني')),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await widget.sales.deleteRejected(sale.saleId);
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('اتشالت الفاتورة المرفوضة.'))));
            },
            child: Text(tr('احذف البند')),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('تمام'))),
        ],
      ),
    );
  }

  Future<void> _showReceipt(
      SaleResult sale, _CheckoutResult payment, SaleSyncState sync,
      [List<ReceiptLine>? receiptLines]) async {
    final items = await widget.sales.itemsOf(sale.saleId);
    if (!mounted) return;
    // رقم الفاتورة الرسمي من السيرفر لو المزامنة نجحت.
    final invoiceNo = (sync.invoiceNo ?? sale.invoiceNo);
    final shown = SaleResult(
      saleId: sale.saleId,
      invoiceNo: invoiceNo,
      total: sale.total,
      shortages: sale.shortages,
      deducted: sale.deducted,
    );
    // نفس شكل مستند المرتجع: ترويسة + بيانات + البنود + الإجمالي + نسخة مطبوعة.
    final data = _receiptFor(shown, payment, items, receiptLines ?? const []);
    final customer = data.customerName.trim().isEmpty ? tr('عميل نقدي') : data.customerName.trim();
    final dateText = '${data.dateTime.year}-${_two(data.dateTime.month)}-${_two(data.dateTime.day)} '
        '${_two(data.dateTime.hour)}:${_two(data.dateTime.minute)}';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.receipt_long_rounded, color: PharmColors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(tr('فاتورة'),
                  style: const TextStyle(color: PharmColors.primary, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _receiptLine(tr('رقم الفاتورة'), invoiceNo),
                _receiptLine(tr('التاريخ'), dateText),
                if (data.cashierName.isNotEmpty) _receiptLine(tr('الكاشير'), data.cashierName),
                _receiptLine(tr('العميل'), customer),
                if (data.customerPhone.trim().isNotEmpty)
                  _receiptLine(tr('تليفون العميل'), data.customerPhone.trim()),
                if (data.customerAddress.trim().isNotEmpty)
                  _receiptLine(tr('العنوان'), data.customerAddress.trim()),
                _receiptLine(tr('طريقة الدفع'), _methodText(payment.method)),
                const Divider(),
                for (final line in data.lines)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _receiptLine(
                          '${line.name} × ${line.qty == line.qty.roundToDouble() ? line.qty.toStringAsFixed(0) : line.qty.toStringAsFixed(2)}${line.unitLabel.isEmpty ? '' : ' ${line.unitLabel}'}',
                          line.total.toStringAsFixed(2)),
                      if (line.discount > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  line.discountLabel.isEmpty ? tr('خصم') : line.discountLabel,
                                  style: const TextStyle(fontSize: 11, color: PharmColors.danger),
                                ),
                              ),
                              Text('−${line.discount.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                      fontSize: 11,
                                      color: PharmColors.danger,
                                      fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                    ],
                  ),
                const Divider(),
                if (data.subtotal > 0 && data.discount > 0)
                  _receiptLine(tr('المجموع قبل الخصم'), data.subtotal.toStringAsFixed(2)),
                if (data.discount > 0) _receiptLine(tr('الخصم'), data.discount.toStringAsFixed(2)),
                if (data.showTax && data.taxAmount > 0)
                  _receiptLine(data.taxIncluded ? tr('الضريبة (داخل السعر)') : tr('الضريبة'),
                      data.taxAmount.toStringAsFixed(2)),
                if (data.rounding != 0) _receiptLine(tr('التقريب'), data.rounding.toStringAsFixed(2)),
                _receiptLine(tr('الإجمالي'),
                    trf('{amount} ج.م', {'amount': data.total.toStringAsFixed(2)})),
                _receiptLine(tr('المدفوع'),
                    trf('{amount} ج.م', {'amount': data.paid.toStringAsFixed(2)})),
                if (data.paid < data.total - 0.005)
                  _receiptLine(
                      tr('متبقي'),
                      trf('{amount} ج.م', {
                        'amount': (data.total - data.paid).toStringAsFixed(2),
                      }))
                else
                  _receiptLine(
                      tr('الباقي'),
                      trf('{amount} ج.م', {
                        'amount': (data.paid - data.total)
                            .clamp(0, double.infinity)
                            .toStringAsFixed(2),
                      })),
                const Divider(),
                // نفس نسخة الإيصال المطبوعة (تذييل الإعدادات وبيانات الصيدلية).
                Text(
                  formatText(data, width: 40),
                  style: TextStyle(fontFamily: 'monospace', fontSize: 10.5, color: PharmColors.mutedOf(ctx)),
                ),
                const SizedBox(height: 8),
                _syncNote(sync),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: formatText(data, width: 40)));
              Navigator.pop(ctx);
            },
            child: Text(tr('نسخ')),
          ),
          if (widget.printService != null)
            TextButton(
              onPressed: () async {
                try {
                  await widget.printService!.print(data);
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(trf('اتبعتت للطباعة — {printer}', {'printer': widget.printService!.label}))),
                    );
                  }
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(trf('تعذرت الطباعة: {error}', {'error': '$e'}))),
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

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// سطر حالة الحفظ: مؤكد على السيرفر / مستني المزامنة / مرفوض من السيرفر.
  Widget _syncNote(SaleSyncState sync) {
    if (sync.status == SaleSyncStatus.synced) {
      return Row(
        children: [
          const Icon(Icons.cloud_done_rounded, size: 14, color: PharmColors.primary),
          const SizedBox(width: 5),
          Expanded(
            child: Text(tr('اتحفظت على السيرفر واتأكدت.'),
                style: TextStyle(color: PharmColors.primary, fontSize: 11.5)),
          ),
        ],
      );
    }
    if (sync.status == SaleSyncStatus.rejected) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 14, color: Colors.red),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              trf('السيرفر رفض الفاتورة: {reason}', {
                'reason': sync.error ?? tr('سبب غير معروف'),
              }),
              style: const TextStyle(color: Colors.red, fontSize: 11.5),
            ),
          ),
        ],
      );
    }
    return Text(tr('الجهاز مش متصل — اتحفظت على الجهاز وهتتزامن لما النت يرجع.'),
        style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5));
  }

  /// اسم طريقة الدفع للعرض.
  String _methodText(String method) => switch (method) {
        'cash' => tr('كاش'),
        'card' => tr('كارت'),
        'wallet' => tr('محفظة'),
        'credit' => tr('آجل'),
        'split' => tr('دفع مقسّم'),
        _ => method,
      };

  /// تجميع سطور الفاتورة بالصنف: الصنف الواحد سطر واحد، والكمية والإجمالي
  /// بيتجمعوا — سواء اتباع بأكتر من وحدة أو اتصرف من أكتر من تشغيلة.
  List<({String name, double strips, double total})> _groupItems(
      List<Map<String, Object?>> items) {
    final order = <int>[];
    final map = <int, ({String name, double strips, double total})>{};
    for (final item in items) {
      final id = (item['product_id'] as num?)?.toInt() ?? 0;
      final name = (item['product_name'] ?? '').toString();
      final strips = (item['qty_strips'] as num?)?.toDouble() ?? 0;
      final total = (item['total'] as num?)?.toDouble() ?? 0;
      final prev = map[id];
      if (prev == null) {
        order.add(id);
        map[id] = (name: name, strips: strips, total: total);
      } else {
        map[id] = (name: prev.name, strips: prev.strips + strips, total: prev.total + total);
      }
    }
    return [for (final id in order) map[id]!];
  }

  ReceiptData _receiptFor(SaleResult sale, _CheckoutResult payment,
      List<Map<String, Object?>> items, List<ReceiptLine> receiptLines) {
    final customer = payment.customerId == null
        ? null
        : _customers.where((c) => c.id == payment.customerId).firstOrNull;
    final totals = payment.totals;
    return ReceiptData(
      pharmacyName: widget.pharmacyName.isNotEmpty
          ? widget.pharmacyName
          : (_settingsPharmacyName.isNotEmpty ? _settingsPharmacyName : tr('نظام الصيدلية')),
      phone: _settingsPhone,
      invoiceNo: sale.invoiceNo,
      dateTime: DateTime.now(),
      cashierName: widget.userName,
      customerName: customer?.name ?? '',
      customerPhone: customer?.phone ?? '',
      customerAddress: customer?.address ?? '',
      footer: _receiptFooter.isEmpty ? tr('شكرًا لتعاملكم معنا') : _receiptFooter,
      showTax: _receiptShowTax,
      paymentMethod: payment.method,
      lines: receiptLines.isNotEmpty
          ? receiptLines
          : [
              for (final item in _groupItems(items))
                ReceiptLine(
                  name: item.name,
                  qty: item.strips,
                  unitPrice: item.strips <= 0 ? 0 : item.total / item.strips,
                  total: item.total,
                )
            ],
      total: sale.total,
      paid: payment.paid,
      discount: totals?.discountApplied ?? 0,
      change: (payment.paid - sale.total).clamp(0, double.infinity),
      subtotal: totals?.subtotal ?? 0,
      taxAmount: totals?.taxAmount ?? 0,
      rounding: totals?.roundingAmount ?? 0,
      pharmacyCode: _pharmacyCode,
      branchName: _branchName,
      paidParts: {
        for (final e in (payment.paidParts ?? const <String, double>{}).entries)
          if (e.value > 0) e.key: e.value,
      },
    );
  }

  Widget _receiptLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context)))),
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
                title: Text(trf('{no} · {amount} ج.م', {
                  'no': row['invoice_no'] ?? tr('معلّقة'),
                  'amount': (row['total'] as num?)?.toStringAsFixed(2) ?? '0.00',
                })),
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

  /// أقصى عدد فواتير معلّقة على الجهاز.
  static const _maxHeld = 5;

  Future<void> _hold() async {
    if (_cart.isEmpty) return;
    final held = await widget.sales.heldSales();
    if (held.length >= _maxHeld) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(trf('وصلت للحد الأقصى ({max}) من الفواتير المعلّقة — اقفل واحدة الأول.',
            {'max': '$_maxHeld'})),
      ));
      return;
    }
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
          // شريط التحديث العائم — بيظهر في الكاشير كمان مش الرئيسية بس.
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: UpdateBar(),
          ),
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
          _productPanel(),
          Expanded(
            child: _cart.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.point_of_sale_outlined, size: 54, color: PharmColors.line),
                        const SizedBox(height: 12),
                        Text(tr('السلة فاضية — ابدأ بمسح صنف'),
                            style: TextStyle(color: PharmColors.mutedOf(context))),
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
                                  if (line.overStock)
                                    Container(
                                      margin: const EdgeInsets.only(top: 4),
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: PharmColors.danger.withValues(alpha: 0.10),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: PharmColors.danger.withValues(alpha: 0.4)),
                                      ),
                                      child: Text(
                                        trf('المتاح في فرعك {available} شريط وانت طالب {requested}',
                                            {
                                              'available': formatPacks(line.availableStrips.toDouble()),
                                              'requested': formatPacks(line.strips),
                                            }),
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: PharmColors.danger,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  Text(
                                    line.overStock
                                        ? trf('{price} ج.م × {qty} {unit} · المتاح {available} شريط', {
                                            'price': line.unitPrice.toStringAsFixed(2),
                                            'qty': line.qty,
                                            'unit': line.unitName,
                                            'available': line.availableStrips,
                                          })
                                        : trf('{price} ج.م × {qty} {unit}', {
                                            'price': line.unitPrice.toStringAsFixed(2),
                                            'qty': line.qty,
                                            'unit': line.unitName,
                                          }),
                                    style: TextStyle(
                                        color: line.overStock
                                            ? PharmColors.danger
                                            : PharmColors.mutedOf(context),
                                        fontSize: 11.5),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => setState(() =>
                                  _cart = _cart.updateQty(line.productId, line.unit, line.qty - 1)),
                              icon: Icon(Icons.remove_circle_outline, color: PharmColors.mutedOf(context)),
                            ),
                            InkWell(
                              onTap: () => _editQty(line),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                child: Text('${line.qty}',
                                    style: const TextStyle(fontWeight: FontWeight.w700)),
                              ),
                            ),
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
              Text(
                  trf('{items} صنف · {strips} شريط', {
                    'items': _cart.itemCount,
                    'strips': _cart.stripsCount,
                  }),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
              Text(trf('{amount} ج.م', {'amount': _totals.total.toStringAsFixed(2)}),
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
    this.paidParts,
    this.totals,
    this.creditOverride = false,
    this.creditOverrideBy = '',
    this.approvalPin = '',
    this.approvalPassword = '',
  });

  /// تجاوز حد الائتمان بموافقة مدير (بتتسجل مع الفاتورة).
  final bool creditOverride;
  final String creditOverrideBy;

  /// PIN المدير — بيتبعت للسيرفر للتحقق منه وقت الفاتورة، ومش بيتخزن.
  final String approvalPin;

  /// كلمة سر المدير لما ميكونش عنده PIN.
  final String approvalPassword;

  final String method;
  final double paid;

  /// توزيع المدفوع على طرق الدفع (كاش/كارت/محفظة/آجل) لو الدفع مقسّم.
  final Map<String, double>? paidParts;

  /// إجمالي الفاتورة بمعادلة السيرفر (عروض/خصم/ضريبة/تقريب).
  final CartTotals? totals;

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
    this.api,
  });

  final Cart cart;
  final List<PricingLine> lines;
  final List<Offer> offers;
  final PricingSettings pricing;
  final List<Customer> customers;

  /// عميل السيرفر — بيتحقق بيه من موافقة المدير (بريد + PIN).
  final ApiClient? api;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  String _method = 'cash';
  final _paid = TextEditingController();

  /// دفع مقسّم: المبلغ بيتوزّع على أكتر من طريقة، والباقي آجل لو فيه عميل.
  bool _split = false;
  final _cashPart = TextEditingController();
  final _cardPart = TextEditingController();
  final _walletPart = TextEditingController();
  String? _payError;
  final _coupon = TextEditingController();
  final _points = TextEditingController();
  int? _customerId;

  /// تجاوز حد الائتمان بموافقة مدير — السيرفر هو اللي بيتحقق من الـPIN،
  /// فبنبعت الـPIN مع الفاتورة (`approval_pin`) ومش بنخزنه على الجهاز.
  bool _creditOverrideOk = false;
  String _creditOverrideBy = '';
  String _approvalPin = '';
  String _approvalPassword = '';
  final _customerSearch = TextEditingController();
  late List<Customer> _customers = [...widget.customers];
  String? _customerError;
  bool _savingCustomer = false;

  Customer? get _selectedCustomer {
    final id = _customerId;
    if (id == null) return null;
    for (final c in _customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// نتائج البحث بالاسم أو رقم الموبايل.
  List<Customer> get _customerMatches {
    final q = _customerSearch.text.trim();
    if (q.isEmpty) return const [];
    return _customers
        .where((c) => c.name.contains(q) || (c.phone.isNotEmpty && c.phone.contains(q)))
        .take(6)
        .toList();
  }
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
    _cashPart.dispose();
    _cardPart.dispose();
    _walletPart.dispose();
    _customerSearch.dispose();
    _paid.dispose();
    _coupon.dispose();
    _points.dispose();
    super.dispose();
  }

  /// صندوق حد الائتمان: بيوضّح الأرقام، وبيعرض «تجاوز بموافقة المدير».
  Widget _creditLimitBox() {
    final c = _customer!;
    final available = CreditMath.availableCredit(c);
    final credit = _creditPart;
    final over = credit - available;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: PharmColors.danger.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: PharmColors.danger.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, size: 16, color: PharmColors.danger),
              const SizedBox(width: 6),
              Expanded(
                child: Text(tr('الفاتورة عدّت حد الائتمان للعميل'),
                    style: const TextStyle(
                        fontSize: 12, color: PharmColors.danger, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            trf('الحد {limit} · الرصيد {balance} · المتاح {available} · المطلوب آجل {credit}',
                {
                  'limit': c.creditLimit.toStringAsFixed(2),
                  'balance': c.balance.toStringAsFixed(2),
                  'available': available.toStringAsFixed(2),
                  'credit': credit.toStringAsFixed(2),
                }),
            style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
          ),
          if (over > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(trf('التجاوز {amount} ج.م', {'amount': over.toStringAsFixed(2)}),
                  style: const TextStyle(fontSize: 11, color: PharmColors.danger)),
            ),
          const SizedBox(height: 6),
          if (_creditOverrideOk)
            Row(
              children: [
                const Icon(Icons.verified_user_rounded, size: 15, color: PharmColors.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(trf('اتجاوز الحد بموافقة {name}', {'name': _creditOverrideBy}),
                      style: const TextStyle(
                          fontSize: 11.5, color: PharmColors.primary, fontWeight: FontWeight.w600)),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _creditOverrideOk = false;
                    _creditOverrideBy = '';
                  }),
                  child: Text(tr('إلغاء'), style: const TextStyle(fontSize: 11.5)),
                ),
              ],
            )
          else
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _askManagerApproval,
                style: OutlinedButton.styleFrom(
                  foregroundColor: PharmColors.danger,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.lock_open_rounded, size: 15),
                label: Text(tr('تجاوز الحد الائتماني بموافقة المدير'),
                    style: const TextStyle(fontSize: 11.5)),
              ),
            ),
        ],
      ),
    );
  }

  /// موافقة المدير: الـPIN بس — السيرفر هو اللي بيتحقق منه مع الفاتورة.
  Future<void> _askManagerApproval() async {
    final pin = TextEditingController();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('موافقة مدير على تجاوز حد الائتمان')),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('اكتب PIN المدير — السيرفر هو اللي بيتحقق منه وقت حفظ الفاتورة.'),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(ctx))),
              const SizedBox(height: 10),
              TextField(
                controller: pin,
                obscureText: true,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.number,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('PIN أو كلمة سر المدير')),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(fontSize: 11.5, color: PharmColors.danger)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
          FilledButton(
            onPressed: () {
              final value = pin.text.trim();
              if (value.isEmpty) {
                error = tr('اكتب PIN أو كلمة سر المدير');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: Text(tr('موافقة')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      final value = pin.text.trim();
      setState(() {
        _creditOverrideOk = true;
        // أرقام = PIN، وغير كده كلمة سر — والسيرفر هو اللي بيتحقق.
        _approvalPin = RegExp(r'^[0-9]+$').hasMatch(value) ? value : '';
        _approvalPassword = _approvalPin.isEmpty ? value : '';
        _creditOverrideBy = _approvalPin.isNotEmpty ? tr('موافقة مدير (PIN)') : tr('موافقة مدير (كلمة سر)');
        _payError = null;
      });
    }
    pin.dispose();
  }

  /// الجزء الآجل الحالي في الدفع.
  double get _creditPart {
    final total = _totals.total;
    final parts = _partsFor(total);
    return parts['credit'] ?? 0;
  }

  /// هل الجزء الآجل عدّى حد الائتمان بتاع العميل؟
  bool get _overCreditLimit {
    final c = _customer;
    final credit = _creditPart;
    if (c == null || credit <= 0) return false;
    return !CreditMath.canCharge(c, credit);
  }

  Customer? get _customer {
    final id = _customerId;
    if (id == null) return null;
    for (final c in _customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// قسم العميل: بحث بالاسم أو الموبايل، اختيار، أو إضافة عميل جديد.
  Widget _customerSection() {
    final selected = _selectedCustomer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (selected != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: PharmColors.mintSoft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: PharmColors.line),
            ),
            child: Row(
              children: [
                const Icon(Icons.person_outline, size: 18, color: PharmColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${selected.name}${selected.phone.isEmpty ? '' : ' · ${selected.phone}'}'
                    '${selected.loyaltyPoints > 0 ? ' · ${selected.loyaltyPoints} نقطة' : ''}',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _customerId = null;
                    _customerSearch.clear();
                    _points.clear();
                  }),
                  child: Text(tr('تغيير'), style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          )
        else ...[
          TextField(
            controller: _customerSearch,
            decoration: InputDecoration(
              labelText: tr('العميل (للآجل ونقاط الولاء)'),
              hintText: tr('ابحث بالاسم أو رقم الموبايل'),
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 18),
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_customerError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_customerError!, style: const TextStyle(fontSize: 11.5, color: PharmColors.danger)),
            ),
          if (_customerMatches.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              constraints: const BoxConstraints(maxHeight: 150),
              decoration: BoxDecoration(
                border: Border.all(color: PharmColors.line),
                borderRadius: BorderRadius.circular(10),
              ),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final c in _customerMatches)
                    ListTile(
                      dense: true,
                      title: Text(c.name, style: const TextStyle(fontSize: 12.5)),
                      subtitle: Text(
                        '${c.phone.isEmpty ? 'بدون تليفون' : c.phone}'
                        '${c.balance > 0 ? ' · آجل ${c.balance.toStringAsFixed(2)}' : ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      onTap: () => setState(() {
                        _customerId = c.id;
                        _customerSearch.clear();
                        _customerError = null;
                      }),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _savingCustomer ? null : _newCustomer,
                  icon: const Icon(Icons.person_add_alt_1, size: 16),
                  label: Text(
                    _customerSearch.text.trim().isEmpty
                        ? tr('عميل جديد')
                        : trf('أضفه كعميل جديد ({name})',
                            {'name': _customerSearch.text.trim()}),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// نموذج عميل جديد: الاسم والموبايل مطلوبين، العنوان والملاحظة اختياريين.
  Future<void> _newCustomer() async {
    final typed = _customerSearch.text.trim();
    final name = TextEditingController(text: int.tryParse(typed) == null ? typed : '');
    final phone = TextEditingController(text: int.tryParse(typed) == null ? '' : typed);
    final address = TextEditingController();
    final notes = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('عميل جديد')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: tr('الاسم')),
                ),
                TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: tr('رقم الموبايل')),
                ),
                TextField(
                  controller: address,
                  decoration: InputDecoration(labelText: tr('العنوان (اختياري)')),
                ),
                TextField(
                  controller: notes,
                  decoration: InputDecoration(labelText: tr('ملاحظة (اختياري)')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ'))),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final nameText = name.text.trim();
    final phoneText = phone.text.trim();
    if (nameText.isEmpty || phoneText.isEmpty) {
      setState(() => _customerError = tr('الاسم ورقم الموبايل مطلوبين.'));
      return;
    }
    // رقم مكرر → رسالة واضحة واقتراح العميل الموجود
    final existing = _customers.where((c) => c.phone.isNotEmpty && c.phone == phoneText).toList();
    if (existing.isNotEmpty) {
      setState(() => _customerError =
          trf('رقم الموبايل ده مستخدم للعميل «{name}». اختاره بدل ما تضيفه تاني.',
              {'name': existing.first.name}));
      return;
    }
    setState(() {
      _savingCustomer = true;
      _customerError = null;
    });
    try {
      final repo = PartyRepository();
      final id = await repo.saveCustomer(Customer(
        name: nameText,
        phone: phoneText,
        address: address.text.trim(),
        notes: notes.text.trim(),
      ));
      final created = await repo.customerById(id);
      if (!mounted) return;
      setState(() {
        _savingCustomer = false;
        if (created != null) {
          _customers = [..._customers, created];
          _customerId = created.id;
        } else {
          _customerId = id;
        }
        _customerSearch.clear();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingCustomer = false;
        _customerError = trf('مش قادر أضيف العميل: {error}', {'error': e});
      });
    }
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

  double get _paidValue {
    if (!_split) return double.tryParse(_paid.text.trim()) ?? 0;
    return (double.tryParse(_cashPart.text.trim()) ?? 0) +
        (double.tryParse(_cardPart.text.trim()) ?? 0) +
        (double.tryParse(_walletPart.text.trim()) ?? 0);
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;

  /// توزيع المدفوع على طرق الدفع بحيث مجموعه = الإجمالي بالظبط:
  /// الزيادة بتتحسب باقي للعميل، والنقص بيتحول آجل (أو كاش لو مفيش عميل).
  Map<String, double> _partsFor(double total) {
    final t = _round2(total);
    if (!_split) {
      if (_method == 'credit') return {'credit': t};
      // غير المقسّم: اللي اتكتب في «المدفوع» هو اللي بيتحسب على الطريقة دي.
      // لو الخانة فاضية بنعتبره الإجمالي بالظبط، والزيادة بترد باقي للعميل.
      final entered = _round2(_paidValue);
      final applied = entered <= 0 ? t : (entered > t ? t : entered);
      return {_method: applied};
    }
    return CashMath.split(
      total: t,
      cash: double.tryParse(_cashPart.text.trim()) ?? 0,
      card: double.tryParse(_cardPart.text.trim()) ?? 0,
      wallet: double.tryParse(_walletPart.text.trim()) ?? 0,
      allowCredit: _customer != null,
    ).parts;
  }

  /// المدفوع الفعلي (بدون الجزء الآجل) — للباقي وللطباعة.
  double _paidActualFor(double total) {
    final parts = _partsFor(total);
    return _round2((parts['cash'] ?? 0) + (parts['card'] ?? 0) + (parts['wallet'] ?? 0));
  }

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
            Text(trf('الإجمالي {amount} ج.م', {'amount': totals.total.toStringAsFixed(2)}),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            if (totals.discountApplied > 0 || totals.taxAmount > 0) ...[
              const SizedBox(height: 6),
              Text(
                [
                  trf('مجموع {amount}', {'amount': totals.subtotal.toStringAsFixed(2)}),
                  if (totals.offerDiscount > 0)
                    trf('خصم عروض −{amount}',
                        {'amount': totals.offerDiscount.toStringAsFixed(2)}),
                  if (totals.manualDiscount > 0)
                    trf('خصم يدوي −{amount}',
                        {'amount': totals.manualDiscount.toStringAsFixed(2)}),
                  if (totals.couponDiscount > 0)
                    trf('كود خصم −{amount}',
                        {'amount': totals.couponDiscount.toStringAsFixed(2)}),
                  if (totals.loyaltyDiscount > 0)
                    trf('نقاط ولاء −{amount}',
                        {'amount': totals.loyaltyDiscount.toStringAsFixed(2)}),
                  if (totals.taxAmount > 0)
                    trf('ضريبة {amount}', {'amount': totals.taxAmount.toStringAsFixed(2)}),
                  if (totals.roundingAmount != 0)
                    trf('تقريب {sign}{amount}', {
                      'sign': totals.roundingAmount > 0 ? '+' : '',
                      'amount': totals.roundingAmount.toStringAsFixed(2),
                    }),
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
              ),
            ],
            const SizedBox(height: 14),
            // ===== العميل: بحث بالاسم أو الموبايل + إضافة عميل جديد =====
            _customerSection(),
            const SizedBox(height: 10),
            if (true) ...[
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
                          labelText: trf('نقاط ({points})', {'points': _customer!.loyaltyPoints}),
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
                  ('credit', tr('آجل'), Icons.schedule),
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
                                  color: _method == m.$1 ? PharmColors.primary : PharmColors.mutedOf(context)),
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
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  height: 30,
                  child: Switch(
                    value: _split,
                    onChanged: (v) => setState(() {
                      _split = v;
                      _payError = null;
                      if (!v) _syncPaidToTotal();
                    }),
                  ),
                ),
                const SizedBox(width: 6),
                Text(tr('دفع مقسّم'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const Spacer(),
                if (_split)
                  Text(tr('الباقي بيتحسب آجل لو فيه عميل'),
                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
              ],
            ),
            const SizedBox(height: 6),
            if (_split)
              Row(
                children: [
                  for (final part in [
                    ('cash', tr('كاش'), _cashPart),
                    ('card', tr('كارت'), _cardPart),
                    ('wallet', tr('محفظة'), _walletPart),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: TextField(
                          key: ValueKey('split-${part.$1}'),
                          controller: part.$3,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(labelText: part.$2, isDense: true, hintText: '0.00'),
                        ),
                      ),
                    ),
                ],
              )
            else if (_method == 'credit')
              Text(
                tr('الفاتورة هتتسجل آجل على العميل — اختار العميل الأول.'),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
              )
            else ...[
              FieldLabel(tr('المدفوع')),
              TextField(
                controller: _paid,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(hintText: '0.00'),
              ),
            ],
            if (_overCreditLimit) _creditLimitBox(),
            if (_payError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_payError!,
                    style: const TextStyle(fontSize: 11.5, color: PharmColors.danger)),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                InfoPill(
                  text: payment.due > 0
                      ? trf('متبقي {amount}', {'amount': payment.due.toStringAsFixed(2)})
                      : trf('الباقي {amount}', {'amount': payment.change.toStringAsFixed(2)}),
                  color: payment.due > 0 ? PharmColors.danger : PharmColors.primary,
                ),
                Spacer(),
                Text(trf('{count} شريط', {'count': widget.cart.stripsCount}),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12)),
              ],
            ),
            const SizedBox(height: 16),
            PrimaryButton(
              label: tr('تأكيد الدفع'),
              icon: Icons.check_rounded,
              onPressed: () {
                final total = _totals.total;
                final parts = _partsFor(total);
                final credit = parts['credit'] ?? 0;
                if (credit > 0 && _customer == null) {
                  setState(() => _payError =
                      tr('الجزء الآجل محتاج عميل — اختار عميل أو اكمل المبلغ.'));
                  return;
                }
                // المدفوع لازم يغطي الإجمالي: الناقص يا إما آجل على عميل،
                // يا إما الفاتورة ماتتمّش (مفيش فاتورة بمدفوع أقل من الإجمالي).
                if (_overCreditLimit && !_creditOverrideOk) {
                  setState(() => _payError = tr(
                      'الفاتورة عدّت حد الائتمان للعميل — محتاج موافقة مدير للتجاوز.'));
                  return;
                }
                final missing = CashMath.shortfall(total: total, parts: parts);
                if (missing > 0) {
                  setState(() => _payError = trf(
                      'المدفوع أقل من الإجمالي بـ {amount} ج.م — اكمل المبلغ أو حوّل الباقي آجل على عميل.',
                      {'amount': missing.toStringAsFixed(2)}));
                  return;
                }
                setState(() => _payError = null);
                final method = _split
                    ? (credit > 0
                        ? 'split'
                        : parts.entries
                            .where((e) => e.value > 0)
                            .map((e) => e.key)
                            .toList()
                            .length > 1
                            ? 'split'
                            : parts.entries.firstWhere((e) => e.value > 0).key)
                    : _method;
                Navigator.pop(
                  context,
                  _CheckoutResult(
                    method: method,
                    paid: _split
                        ? _paidActualFor(total)
                        : (_method == 'credit' ? 0 : _paidValue),
                    total: total,
                    customerId: _customerId,
                    couponCode: _coupon.text.trim(),
                    loyaltyPoints: _pointsToUse,
                    paidParts: _split || _method == 'credit' ? parts : null,
                    totals: _totals,
                    creditOverride: _overCreditLimit && _creditOverrideOk,
                    creditOverrideBy: _creditOverrideBy,
                    approvalPin: _approvalPin,
                    approvalPassword: _approvalPassword,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
