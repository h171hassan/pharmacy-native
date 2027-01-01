import '../settings/unsynced_sales_screen.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/auto_sync.dart';
import '../../data/local_db.dart';
import '../../data/pricing_math.dart';
import '../../data/pharmacy_code.dart';
import '../../data/print_service.dart';
import '../../data/receipt_from_records.dart';
import '../../data/return_math.dart';
import '../../data/return_repository.dart';
import '../../data/sale_repository.dart';
import '../../data/api_client.dart';
import '../../data/settings_repository.dart';
import '../../data/sync_engine.dart';
import '../../widgets/common.dart';
import '../../widgets/invoice_document.dart';

/// الفواتير والمرتجعات: قائمة الفواتير، تفاصيلها، وتنفيذ مرتجع.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({
    super.key,
    required this.returns,
    this.sales,
    this.printService,
    this.userName = '',
    this.role = '',
  });

  final ReturnRepository returns;

  /// تحصيل الآجل («تم الدفع») — بيستخدم نفس مستودع الفواتير.
  final SaleRepository? sales;

  /// طباعة الإيصال من صفحة الفواتير — نفس خدمة الطباعة بتاعة الكاشير.
  final PrintService? printService;
  final String userName;

  /// دور المستخدم — بيحدد مين يقدر يعمل مرتجع.
  final String role;

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  final _search = TextEditingController();
  List<InvoiceRow> _rows = const [];
  /// إجمالي الفواتير المكتملة من قاعدة البيانات (SQL) مش من الصفوف المعروضة.
  double _total = 0;
  bool _todayOnly = true;
  bool _loading = true;
  int _unsyncedCount = 0;

  /// الفواتير اللي لسه ما اتزامنتش — العدد على أيقونة الشريط.
  Future<void> _refreshUnsyncedCount() async {
    final repo = widget.sales;
    if (repo == null) return;
    try {
      final rows = await repo.unsyncedSales();
      if (!mounted) return;
      setState(() => _unsyncedCount = rows.length);
    } catch (_) {
      // مش مشكلة — الأيقونة تفضل من غير رقم.
    }
  }

  Future<void> _openUnsynced() async {
    final repo = widget.sales;
    if (repo == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => UnsyncedSalesScreen(sales: repo),
    ));
    await _refreshUnsyncedCount();
    _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
    unawaited(_refreshUnsyncedCount());
    _loadReturnPolicy();
    // فتح الشاشة = سحب فوري للفواتير من السيرفر عشان فواتير الأجهزة التانية
    // تبان من غير ما نستنى الدورة، وبعد ما يخلص بنعيد القراءة من المحلي.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_pullThenReload()));
  }

  bool _refreshing = false;

  /// زر التحديث: سحب من السيرفر (مش قراءة محلية) وبعدين تحديث الشاشة.
  Future<void> _refreshFromServer() async {
    setState(() => _refreshing = true);
    AutoSyncResult? result;
    try {
      result = await AutoSync.instance.pullNow();
    } catch (e) {
      result = AutoSyncResult(at: DateTime.now(), error: '$e');
    }
    if (!mounted) return;
    setState(() => _refreshing = false);
    await _load();
    if (!mounted) return;
    final error = result?.error;
    final sales = result?.sales ?? 0;
    // لو الفواتير وصلت، بنقول العدد — وأي خطأ تاني (زي الأصناف) بيتحكى معاه
    // بدل ما يخبّي إن الفواتير اتسحبت فعلًا.
    final text = sales > 0 || error == null
        ? trf('تم السحب من السيرفر: {count} فاتورة', {'count': '$sales'}) +
            (error == null ? '' : ' · $error')
        : trf('تعذر السحب من السيرفر: {error}', {'error': error});
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
  }

  /// سحب مرة واحدة عند فتح الشاشة (بعدين نعيد قراءة المحلي).
  bool _pulled = false;
  Future<void> _pullThenReload() async {
    if (_pulled) return;
    _pulled = true;
    try {
      await AutoSync.instance.pullSoon();
    } catch (_) {
      // الخطأ بيتسجل في شريط المزامنة — الشاشة بتعرض المحلي زي ما هو.
    }
    if (mounted) await _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// فيه فواتير أقدم من النهارده؟ (عشان الشاشة توضّح بدل ما تبان فاضية).
  bool _hasOlder = false;

  Future<void> _load() async {
    // تنظيف صفوف المعلّقة اللي اتقفلت (مش فواتير) قبل القراءة — عشان ما
    // تظهرش جنب فاتورة حقيقية بنفس المبلغ فيبان تكرار.
    try {
      await widget.sales?.purgePhantomSales();
    } catch (_) {}
    setState(() => _loading = true);
    final rows = await widget.returns.invoices(query: _search.text, todayOnly: _todayOnly);
    final total = await widget.returns.invoicesTotal(query: _search.text, todayOnly: _todayOnly);
    // لو فلتر «النهارده» فاضي، بنشوف لو فيه فواتير أقدم عشان نقول للمستخدم.
    var older = false;
    if (_todayOnly && rows.isEmpty) {
      final all = await widget.returns.invoicesTotal(query: _search.text, todayOnly: false);
      older = all > 0;
    }
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _total = total;
      _hasOlder = older;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = _total;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الفواتير والمرتجعات')),
        // زر التحديث = سحب فعلي من السيرفر ثم إعادة قراءة المحلي، والنتيجة
        // بتظهر في رسالة قصيرة (عدد الفواتير أو نص خطأ السيرفر).
        actions: [
          // الفواتير اللي ما اتزامنتش: العدد على الأيقونة، والضغط يفتح الشاشة
          // اللي بتقول سبب كل فاتورة وتعيد المحاولة.
          IconButton(
            onPressed: _openUnsynced,
            icon: Badge(
              isLabelVisible: _unsyncedCount > 0,
              label: Text('$_unsyncedCount'),
              child: const Icon(Icons.cloud_off_outlined),
            ),
            tooltip: tr('الفواتير اللي ما اتزامنتش'),
          ),
          IconButton(
            onPressed: _refreshing ? null : _refreshFromServer,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: tr('تحديث من السيرفر'),
          )
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: tr('ابحث برقم الفاتورة'),
                prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            // Wrap مش Row: الشريحتين + الإجمالي أوسع من شاشة 360px (كان
            // بيطلع overflow 187px على الموبايلات الصغيرة).
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: Text(tr('النهارده')),
                  selected: _todayOnly,
                  onSelected: (_) {
                    setState(() => _todayOnly = true);
                    _load();
                  },
                  selectedColor: PharmColors.primaryOf(context),
                  labelStyle: TextStyle(color: _todayOnly ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
                  showCheckmark: false,
                ),
                ChoiceChip(
                  label: Text(tr('كل الفواتير')),
                  selected: !_todayOnly,
                  onSelected: (_) {
                    setState(() => _todayOnly = false);
                    _load();
                  },
                  selectedColor: PharmColors.primaryOf(context),
                  labelStyle: TextStyle(color: !_todayOnly ? Colors.white : PharmColors.mutedOf(context), fontSize: 12.5),
                  showCheckmark: false,
                ),
                Text(trf('إجمالي: {amount} ج.م', {'amount': total.toStringAsFixed(2)}),
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PharmColors.primaryOf(context))),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
                : _rows.isEmpty
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          EmptyState(tr('مفيش فواتير'), icon: Icons.receipt_long_outlined, onRefresh: _load),
                          if (_hasOlder) ...[
                            const SizedBox(height: 8),
                            Text(tr('فيه فواتير بتاريخ أقدم — اضغط «كل الفواتير» لعرضها'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
                            TextButton(
                              onPressed: () {
                                setState(() => _todayOnly = false);
                                _load();
                              },
                              child: Text(tr('عرض كل الفواتير')),
                            ),
                          ],
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: _rows.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => _tile(_rows[i]),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _tile(InvoiceRow row) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openDetail(row),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: row.hasReturns
                    ? PharmColors.dangerOf(context).withValues(alpha: 0.10)
                    : PharmColors.mintSoftOf(context),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                row.hasReturns ? Icons.assignment_return_rounded : Icons.receipt_long_outlined,
                color: row.hasReturns ? PharmColors.dangerOf(context) : PharmColors.primaryOf(context),
                size: 20,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(row.invoiceNo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      if (row.hasReturns) ...[
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _openReturns(row),
                          child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: PharmColors.dangerOf(context).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: PharmColors.dangerOf(context).withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.assignment_return_rounded,
                                  size: 12, color: PharmColors.dangerOf(context)),
                              const SizedBox(width: 3),
                              Text(trf('مرتجع {count}', {'count': '${row.returnsCount}'}),
                                  style: TextStyle(
                                      fontSize: 10.5,
                                      color: PharmColors.dangerOf(context),
                                      fontWeight: FontWeight.w700)),
                            ],
                          ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    '${row.createdAt.replaceFirst('T', ' ').split('.').first} · ${row.statusLabel}'
                    '${row.paymentMethod == 'credit' ? ' · ${tr('آجل')}' : ''}'
                    '${row.customerName.isEmpty ? ' · ${tr('عميل نقدي')}' : ' · ${row.customerName}'}'
                    '${row.hasReturns ? ' · ${trf('مرتجع {amount} ج.م', {'amount': row.returnedTotal.toStringAsFixed(2)})}' : ''}',
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
                  ),
                ],
              ),
            ),
            if (!row.synced)
              Padding(
                padding: EdgeInsetsDirectional.only(end: 8),
                child: Icon(Icons.cloud_off_rounded, size: 16, color: PharmColors.warnOf(context)),
              ),
            Text(row.total.toStringAsFixed(2),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
          ],
        ),
      ),
    );
  }

  /// أقل دور مسموح له بالمرتجعات من إعدادات السيرفر (افتراضيًا: الكل).
  String _returnMinRole = '';
  bool get _canReturn => roleAtLeast(widget.role, _returnMinRole);

  Future<void> _loadReturnPolicy() async {
    try {
      final bundle = await SettingsRepository().cached();
      final min = bundle?.text('return_min_role') ?? '';
      if (!mounted || min.isEmpty) return;
      setState(() => _returnMinRole = min);
    } catch (_) {
      // مفيش إعدادات مخزنة — الكل مسموح.
    }
  }

  /// فتح الفاتورة: مستند كامل بنفس شكل إيصال الكاشير (ترويسة الصيدلية، بيانات
  /// العميل، البنود بخصم كل سطر، الضريبة والتقريب، المدفوع والباقي، والتذييل)،
  /// وتحته المرتجعات اللي على الفاتورة وأزرار «مرتجع» و«تم الدفع».
  Future<void> _openDetail(InvoiceRow row) async {
    final items = await widget.returns.itemsOf(row.id);
    final returns = await widget.returns.returnsOf(row.id);
    final profile = await _profileFor(row);
    if (!mounted) return;
    final data = receiptDataFromSale(
      sale: row.row,
      items: items,
      profile: profile,
      fallbackCashier: widget.userName,
    );
    await showInvoiceDocument(
      context,
      data: data,
      printer: widget.printService,
      below: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (returns.isNotEmpty) _returnsSection(row, returns),
          if (_canReturn)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: () async {
                  Navigator.pop(ctx);
                  await _openReturn(row);
                },
                icon: const Icon(Icons.assignment_return_outlined, size: 18),
                label: Text(tr('مرتجع')),
              ),
            ),
          if (row.hasCreditDue)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      trf('آجل متبقي {amount} ج.م',
                          {'amount': row.creditRemaining.toStringAsFixed(2)}),
                      style: TextStyle(fontSize: 11.5, color: PharmColors.warnOf(context)),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await _collect(row);
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    icon: const Icon(Icons.price_check_rounded, size: 16),
                    label: Text(tr('تم الدفع'), style: const TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          if (!row.synced)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr('الفاتورة لسه ما اتزامنتش — المرتجع هيتاح بعد المزامنة.'),
                  style: TextStyle(color: PharmColors.warnOf(context), fontSize: 11.5)),
            ),
        ],
      ),
    );
  }

  /// إعدادات الإيصال المشتركة (اسم الصيدلية، التليفون، الكود، الفرع، التذييل،
  /// الضريبة) — نفس اللي الكاشير بيطبع بيها.
  Future<ReceiptProfile> _profileFor(InvoiceRow row) async {
    var settings = <String, dynamic>{};
    try {
      final bundle = await SettingsRepository().cached();
      if (bundle != null) settings = bundle.settings;
    } catch (_) {
      // مفيش إعدادات مخزنة — الافتراضي.
    }
    var code = '';
    try {
      code = await PharmacyCode.current();
    } catch (_) {
      // مفيش كود محلي.
    }
    var branch = '';
    final branchId = (row.row['branch_id'] as num?)?.toInt();
    if (branchId != null) {
      try {
        final cache = await LocalDb.get('branch_names_cache');
        if (cache != null && cache.isNotEmpty) {
          final map = jsonDecode(cache);
          if (map is Map) branch = (map['$branchId'] ?? '').toString();
        }
      } catch (_) {
        // مفيش كاش لأسماء الفروع.
      }
    }
    return ReceiptProfile.fromSettings(settings, pharmacyCode: code, branchName: branch);
  }

  /// المرتجعات اللي على الفاتورة — كل واحد بيفتح مستند مرتجع كامل.
  Widget _returnsSection(InvoiceRow row, List<Map<String, Object?>> returns) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text(tr('المرتجعات على الفاتورة'),
            style: TextStyle(
                fontSize: 12.5, fontWeight: FontWeight.w700, color: PharmColors.dangerOf(context))),
        const SizedBox(height: 2),
        for (final ret in returns)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => _openReturnDoc(row, ret),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.assignment_return_rounded, size: 14, color: PharmColors.dangerOf(context)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${returnDocNumber(sale: row.row, ret: ret)} · '
                      '${(ret['created_at'] ?? '').toString().replaceFirst('T', ' ').split('.').first}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  Text(((ret['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  const Icon(Icons.chevron_left_rounded, size: 16),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// مستند مرتجع كامل (زي إيصال المرتجع اللي بيتعرض بعد التنفيذ).
  Future<void> _openReturnDoc(InvoiceRow row, Map<String, Object?> ret) async {
    final retId = (ret['id'] as num?)?.toInt();
    final items = retId == null ? const <Map<String, Object?>>[] : await widget.returns.returnItemsOf(retId);
    final profile = await _profileFor(row);
    if (!mounted) return;
    final data = receiptDataFromReturn(
      sale: row.row,
      ret: ret,
      items: items,
      profile: profile,
      fallbackCashier: widget.userName,
    );
    await showInvoiceDocument(context, data: data, printer: widget.printService);
  }

  /// الضغط على شارة «مرتجع» في القايمة: مرتجع واحد بيتفتح على طول، وأكتر من
  /// واحد بيتعرضوا في قايمة صغيرة تختار منها.
  Future<void> _openReturns(InvoiceRow row) async {
    final returns = await widget.returns.returnsOf(row.id);
    if (!mounted || returns.isEmpty) return;
    if (returns.length == 1) {
      await _openReturnDoc(row, returns.first);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
              child: Text(tr('المرتجعات على الفاتورة'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            for (final ret in returns)
              ListTile(
                leading: Icon(Icons.assignment_return_rounded, color: PharmColors.dangerOf(context)),
                title: Text(returnDocNumber(sale: row.row, ret: ret)),
                subtitle: Text((ret['created_at'] ?? '').toString().replaceFirst('T', ' ').split('.').first),
                trailing: Text(((ret['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(ctx);
                  _openReturnDoc(row, ret);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// «تم الدفع» على فاتورة آجل: المبلغ (افتراضيًا الباقي) + طريقة التحصيل،
  /// وبعدها بتتسجل في الطابور على `POST /api/sales/:id/collect`.
  Future<void> _collect(InvoiceRow row) async {
    final sales = widget.sales;
    if (sales == null) return;
    // الباقي الحقيقي من السيرفر (بيقل بالمرتجعات) — والتطبيق مايحسبهوش بنفسه.
    double remaining = row.creditRemaining;
    var fromServer = false;
    final customerId = row.customerId;
    final serverSaleId = row.serverId;
    if (customerId != null && serverSaleId != null) {
      final server = await sales.creditRemainingFromServer(
        customerId: customerId,
        saleId: serverSaleId,
      );
      if (server != null) {
        remaining = server;
        fromServer = true;
      }
    }
    if (!mounted) return;
    if (remaining <= 0.005) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('الفاتورة دي متحصلة بالفعل'))));
      return;
    }
    final amount = TextEditingController(text: remaining.toStringAsFixed(2));
    String method = 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('تحصيل آجل الفاتورة')),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    trf('الفاتورة {no} · آجل متبقي {amount} ج.م',
                        {'no': row.invoiceNo, 'amount': remaining.toStringAsFixed(2)}) +
                        (fromServer ? ' · ${tr('من السيرفر')}' : ''),
                    style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(ctx))),
                const SizedBox(height: 10),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                  decoration: InputDecoration(labelText: tr('المبلغ المحصل')),
                ),
                const SizedBox(height: 10),
                Text(tr('طريقة التحصيل'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(ctx))),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in const ['cash', 'card', 'wallet'])
                      ChoiceChip(
                        label: Text(
                          m == 'cash' ? tr('كاش') : m == 'card' ? tr('كارت') : tr('محفظة'),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        selected: method == m,
                        onSelected: (_) => setLocal(() => method = m),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('تحصيل'))),
          ],
        ),
      ),
    );
    final value = double.tryParse(amount.text.trim()) ?? 0;
    amount.dispose();
    if (ok != true || !mounted) return;
    try {
      final balance = await sales.collectCredit(
        row.id,
        method: method,
        userName: widget.userName,
      );
      // بنرفع الطابور فورًا ونقرا حالة التحصيل: السيرفر بيحدد سقف الباقي
      // ولو رفض، بنعرض رفضه بدل ما نقول «اتحصل».
      String? rejection;
      String status = 'pending';
      try {
        final api = await ApiClient.fromSettings();
        await SyncEngine(api: api).push();
        final state = await sales.collectState(row.id);
        status = state.status;
        rejection = state.status == 'failed'
            ? (state.error ?? tr('السيرفر رفض التحصيل'))
            : null;
      } catch (e) {
        // مفيش نت — التحصيل مستني المزامنة، وده مش رفض.
        status = 'pending';
      }
      if (!mounted) return;
      if (rejection != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: PharmColors.dangerOf(context),
          content: Text(trf('السيرفر رفض التحصيل: {reason} — المبلغ رجع زي ما كان', {
            'reason': rejection,
          })),
        ));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(status == 'done'
              ? trf('اتحصل {amount} ج.م — رصيد العميل بقى {balance} ج.م', {
                  'amount': value.toStringAsFixed(2),
                  'balance': balance.toStringAsFixed(2),
                })
              : trf('التحصيل اتسجل ({amount} ج.م) ومستني المزامنة', {
                  'amount': value.toStringAsFixed(2),
                })),
        ));
      }
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// مستند المرتجع بعد التنفيذ: نفس مستند الفاتورة المشترك بترويسة «فاتورة
  /// مرتجع»، وبيتقري من الصف المحفوظ فلو اتبعت للسيرفر بيتطبع برقم المرتجع الرسمي.
  Future<void> _showReturnDoc(InvoiceRow row, ReturnResult done) async {
    final returns = await widget.returns.returnsOf(row.id);
    final ret = returns.firstWhere(
      (r) => (r['id'] as num?)?.toInt() == done.returnId,
      orElse: () => <String, Object?>{'id': done.returnId, 'total': done.total},
    );
    await _openReturnDoc(row, ret);
  }

  Future<void> _openReturn(InvoiceRow row) async {
    final lines = await widget.returns.returnableLines(row.id);
    if (!mounted) return;
    if (lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('مفيش سطور قابلة للمرتجع'))));
      return;
    }
    final result = await showModalBottomSheet<_ReturnInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReturnSheet(lines: lines),
    );
    if (result == null) return;

    final plan = ReturnMath.plan(result.qtyByProduct, lines);
    if (!plan.ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plan.errors.join(' · '))));
      return;
    }
    try {
      final done = await widget.returns.createReturn(
        invoice: row,
        plan: plan,
        reason: result.reason,
        userName: widget.userName,
        refundMethod: result.refundMethod,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trf('تم المرتجع: {amount} ج.م ({qty} شريط)', {
            'amount': done.total.toStringAsFixed(2),
            'qty': done.stripsLabel,
          })),
        ),
      );
      await _showReturnDoc(row, done);
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }
}

class _ReturnInput {
  const _ReturnInput({required this.qtyByProduct, required this.reason, this.refundMethod = 'cash'});

  final Map<int, double> qtyByProduct;
  final String reason;
  final String refundMethod;
}

class _ReturnSheet extends StatefulWidget {
  const _ReturnSheet({required this.lines});

  final List<ReturnableLine> lines;

  @override
  State<_ReturnSheet> createState() => _ReturnSheetState();
}

class _ReturnSheetState extends State<_ReturnSheet> {
  late final Map<int, TextEditingController> _controllers = {
    for (final l in widget.lines) l.productId: TextEditingController(text: '0')
  };
  final _reason = TextEditingController();

  /// طريقة استرداد المبلغ — الكاش بس هو اللي بيتخصم من الدرج،
  /// والآجل هو الوحيد اللي بيخصم من رصيد العميل (زي السيرفر).
  String _refund = 'cash';

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  /// الوحدة المختارة لكل سطر (شريط دايمًا متاح، والوحدة اللي اتباع بيها السطر كمان).
  final Map<int, String> _unitChoice = {};

  String _unitOf(ReturnableLine line) => _unitChoice[line.productId] ?? 'strip';

  /// معامل الوحدة المختارة بالشرائط (علبة = شرائط العلبة، قرص = ١÷أقراص الشريط).
  double _factorOf(ReturnableLine line) {
    switch (_unitOf(line)) {
      case 'box':
        return line.stripsPerBox > 1 ? line.stripsPerBox : 1;
      case 'unit':
        return line.unitsPerStrip > 0 ? 1 / line.unitsPerStrip : 1;
      default:
        return 1;
    }
  }

  /// الوحدات المتاحة للسطر: شريط دايمًا، والعلبة والوحدة لو الصنف بيدعمهم.
  List<String> _unitOptions(ReturnableLine line) => [
        'strip',
        if (line.stripsPerBox > 1) 'box',
        if (line.unitsPerStrip > 0) 'unit',
      ];

  /// الكمية المدخلة (بالوحدة المختارة) → شرائط.
  Map<int, double> get _qty => {
        for (final line in widget.lines)
          if ((double.tryParse(_controllers[line.productId]?.text.trim() ?? '') ?? 0) > 0)
            line.productId: (double.tryParse(_controllers[line.productId]!.text.trim()) ?? 0) * _factorOf(line)
      };

  double get _preview {
    var total = 0.0;
    for (final l in widget.lines) {
      final q = double.tryParse(_controllers[l.productId]?.text.trim() ?? '') ?? 0;
      // تقريب كل سطر لقرشين قبل الجمع — جمع double خام بيطلّع فروق قرش.
      total += round2(l.pricePerStrip * q * _factorOf(l));
    }
    return round2(total);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('تنفيذ مرتجع'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(tr('اختار الوحدة (علبة/شريط/قرص) واكتب الكمية بيها — التحويل للشرائط تلقائي.'),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
              const SizedBox(height: 12),
              for (final line in widget.lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(line.productName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                            Text(
                                trf('مباع {sold} · متبقي {left} شريط', {
                                  'sold': line.display,
                                  'left': line.remaining == line.remaining.roundToDouble()
                                      ? line.remaining.toStringAsFixed(0)
                                      : line.remaining.toStringAsFixed(2),
                                }),
                                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11)),
                            if (_unitOptions(line).length > 1)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    for (final option in _unitOptions(line))
                                      ChoiceChip(
                                        label: Text(
                                          option == 'strip'
                                              ? tr('شريط')
                                              : option == 'box'
                                                  ? tr('علبة')
                                                  : line.singleUnitLabel,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        selected: _unitOf(line) == option,
                                        onSelected: (_) => setState(() {
                                          _unitChoice[line.productId] = option;
                                          _controllers[line.productId]?.clear();
                                        }),
                                      ),
                                  ],
                                ),
                              ),
                            if (_unitOf(line) != 'strip')
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  trf('الوحدة = {factor} شريط', {
                                    'factor': _factorOf(line) == _factorOf(line).roundToDouble()
                                        ? _factorOf(line).toStringAsFixed(0)
                                        : _factorOf(line).toStringAsFixed(2),
                                  }),
                                  style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 70,
                        child: TextField(
                          controller: _controllers[line.productId],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _reason,
                decoration: InputDecoration(hintText: tr('سبب المرتجع')),
              ),
              const SizedBox(height: 10),
              Text(tr('طريقة استرداد المبلغ'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: PharmColors.mutedOf(context))),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final m in const ['cash', 'card', 'wallet', 'credit'])
                    ChoiceChip(
                      label: Text(
                        m == 'cash'
                            ? tr('كاش')
                            : m == 'card'
                                ? tr('كارت')
                                : m == 'wallet'
                                    ? tr('محفظة')
                                    : tr('آجل (رصيد العميل)'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: _refund == m,
                      onSelected: (_) => setState(() => _refund = m),
                    ),
                ],
              ),
              if (_refund == 'credit')
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(tr('الآجل بيخصم المبلغ من رصيد العميل، ومش بيخرج من الدرج.'),
                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  InfoPill(
                      text: trf('الإجمالي {amount} ج.م',
                          {'amount': _preview.toStringAsFixed(2)}),
                      color: PharmColors.primaryOf(context)),
                  Spacer(),
                  Text(
                      trf('{qty} شريط', {
                        'qty': _qty.values.fold<double>(0, (a, b) => a + b).toStringAsFixed(2),
                      }),
                      style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12)),
                ],
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: tr('تنفيذ المرتجع'),
                icon: Icons.assignment_return_rounded,
                onPressed: () async {
                  // تأكيد نهائي بالمبلغ قبل ما المرتجع يتنفذ ويتزامن.
                  final navigator = Navigator.of(context);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text(tr('تنفيذ المرتجع؟')),
                      content: Text(trf('هيترجع بمبلغ {amount} ج.م والمخزون هيزيد بالكميات دي.',
                          {'amount': _preview.toStringAsFixed(2)})),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(tr('تنفيذ'))),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  navigator.pop(
                    _ReturnInput(
                      qtyByProduct: _qty,
                      reason: _reason.text.trim(),
                      refundMethod: _refund,
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
