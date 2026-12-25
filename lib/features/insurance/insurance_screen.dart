import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_repository.dart';
import '../../data/settings_repository.dart';
import '../../data/party_repository.dart';
import '../../data/product_repository.dart';
import '../../widgets/common.dart';

/// التأمين والمطالبات + الأدوية المزمنة + سجل المراقبة.
class InsuranceScreen extends StatefulWidget {
  const InsuranceScreen({super.key, required this.repository, this.role = ''});

  final InsuranceRepository repository;

  /// دور المستخدم — الإضافة/التعديل من «صيدلي» وطالع.
  final String role;

  @override
  State<InsuranceScreen> createState() => _InsuranceScreenState();
}

class _InsuranceScreenState extends State<InsuranceScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  List<InsuranceCompany> _companies = const [];
  List<Claim> _claims = const [];
  List<ChronicMed> _chronic = const [];
  List<ControlledEntry> _controlled = const [];
  double _pendingTotal = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final error = await widget.repository.pullAll();
    final companies = await widget.repository.companies();
    final claims = await widget.repository.claims();
    final chronic = await widget.repository.chronicMeds();
    final controlled = await widget.repository.controlledLog();
    final pending = await widget.repository.pendingClaimsTotal();
    if (!mounted) return;
    setState(() {
      _companies = companies;
      _claims = claims;
      _chronic = chronic;
      _controlled = controlled;
      _pendingTotal = pending;
      _error = error;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('التأمين والمزمنة والمراقبة')),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          tabs: [
            Tab(text: tr('المطالبات')),
            Tab(text: tr('المزمنة')),
            Tab(text: tr('المراقبة')),
          ],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      // الإضافة من دور «صيدلي» وطالع.
      floatingActionButton: roleAtLeast(widget.role, 'pharmacist')
          ? FloatingActionButton.extended(
              onPressed: _loading ? null : _addForTab,
              icon: Icon(_addIcon),
              label: Text(_addLabel),
            )
          : null,
      body: _loading
          ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
          : Column(
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: ErrorBanner(_error!),
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [_claimsTab(), _chronicTab(), _controlledTab()],
                  ),
                ),
              ],
            ),
    );
  }

  int get _tab => _tabs.index;

  String get _addLabel => switch (_tab) {
        0 => tr('شركة تأمين'),
        1 => tr('دواء مزمن'),
        _ => tr('قيد مراقبة'),
      };

  IconData get _addIcon => switch (_tab) {
        0 => Icons.add_business_outlined,
        1 => Icons.add_alert_outlined,
        _ => Icons.shield_outlined,
      };

  Future<void> _addForTab() async {
    switch (_tab) {
      case 0:
        await _addCompany();
      case 1:
        await _addChronic();
      default:
        await _addControlled();
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addCompany() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final coverage = TextEditingController(text: '0');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(tr('شركة تأمين جديدة')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: name, decoration: InputDecoration(labelText: tr('اسم الشركة'))),
              TextField(controller: phone, keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: tr('الهاتف'))),
              TextField(controller: coverage, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('نسبة التغطية %'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إضافة'))),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await widget.repository.addCompany(
        name: name.text,
        phone: phone.text,
        coveragePercent: double.tryParse(coverage.text.trim()) ?? 0,
      );
      _toast(tr('اتضافت شركة التأمين — هتتزامن مع السيرفر'));
      await _load();
    } catch (e) {
      _toast('مش قادر أضيف: $e');
    }
  }

  Future<void> _addChronic() async {
    final products = await ProductRepository().list();
    final customers = await PartyRepository().customers();
    if (!mounted) return;
    if (products.isEmpty) {
      _toast(tr('مفيش أصناف — اسحب الأصناف من السيرفر الأول'));
      return;
    }
    if (customers.isEmpty) {
      _toast(tr('مفيش عملاء — ضيف عميل من شاشة العملاء الأول'));
      return;
    }
    final dose = TextEditingController();
    final refill = TextEditingController(text: '30');
    var customerId = customers.first.id ?? 0;
    var productId = products.first.product.serverId ?? 0;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(tr('دواء مزمن جديد')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: customerId,
                    decoration: InputDecoration(labelText: tr('العميل')),
                    items: [
                      for (final c in customers)
                        DropdownMenuItem(value: c.id ?? 0, child: Text(c.name, style: const TextStyle(fontSize: 13))),
                    ],
                    onChanged: (v) => setLocal(() => customerId = v ?? 0),
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: productId,
                    decoration: InputDecoration(labelText: tr('الصنف')),
                    items: [
                      for (final p in products.where((p) => p.product.serverId != null))
                        DropdownMenuItem(
                            value: p.product.serverId!,
                            child: Text(p.product.name, style: const TextStyle(fontSize: 13))),
                    ],
                    onChanged: (v) => setLocal(() => productId = v ?? 0),
                  ),
                  TextField(controller: dose, decoration: InputDecoration(labelText: tr('الجرعة'))),
                  TextField(controller: refill, keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('كل كم يوم'))),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إضافة'))),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    final customer = customers.firstWhere((c) => (c.id ?? 0) == customerId, orElse: () => customers.first);
    final product = products.firstWhere((p) => p.product.serverId == productId, orElse: () => products.first);
    try {
      await widget.repository.addChronicMed(
        customerId: customerId,
        customerName: customer.name,
        productId: productId,
        productName: product.product.name,
        dose: dose.text,
        refillDays: int.tryParse(refill.text.trim()) ?? 30,
      );
      _toast(tr('اتضاف الدواء المزمن — هيتزامن مع السيرفر'));
      await _load();
    } catch (e) {
      _toast('مش قادر أضيف: $e');
    }
  }

  Future<void> _addControlled() async {
    final products = await ProductRepository().list();
    if (!mounted) return;
    final controlled = products.where((p) => p.product.serverId != null).toList();
    if (controlled.isEmpty) {
      _toast(tr('مفيش أصناف — اسحب الأصناف من السيرفر الأول'));
      return;
    }
    final qty = TextEditingController();
    final patient = TextEditingController();
    final doctor = TextEditingController();
    final rxNo = TextEditingController();
    final note = TextEditingController();
    var productId = controlled.first.product.serverId!;
    var type = 'receive';
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(tr('قيد مراقبة جديد')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    initialValue: productId,
                    decoration: InputDecoration(labelText: tr('الصنف')),
                    items: [
                      for (final p in controlled)
                        DropdownMenuItem(
                            value: p.product.serverId!, child: Text(p.product.name, style: const TextStyle(fontSize: 13))),
                    ],
                    onChanged: (v) => setLocal(() => productId = v ?? 0),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: type,
                    decoration: InputDecoration(labelText: tr('النوع')),
                    items: [
                      DropdownMenuItem(value: 'receive', child: Text(tr('استلام'))),
                      DropdownMenuItem(value: 'dispense', child: Text(tr('صرف'))),
                      DropdownMenuItem(value: 'adjust', child: Text(tr('تسوية'))),
                      DropdownMenuItem(value: 'destroy', child: Text(tr('إتلاف'))),
                    ],
                    onChanged: (v) => setLocal(() => type = v ?? 'receive'),
                  ),
                  TextField(controller: qty, keyboardType: const TextInputType.numberWithOptions(signed: true),
                      decoration: InputDecoration(labelText: tr('الكمية (+/-)'))),
                  TextField(controller: patient, decoration: InputDecoration(labelText: tr('المريض'))),
                  TextField(controller: doctor, decoration: InputDecoration(labelText: tr('الطبيب'))),
                  TextField(controller: rxNo, decoration: InputDecoration(labelText: tr('رقم الروشتة'))),
                  TextField(controller: note, decoration: InputDecoration(labelText: tr('ملاحظة'))),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إضافة'))),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    final product = controlled.firstWhere((p) => p.product.serverId == productId, orElse: () => controlled.first);
    try {
      await widget.repository.addControlledEntry(
        productId: productId,
        productName: product.product.name,
        type: type,
        qtyStrips: int.tryParse(qty.text.trim()) ?? 0,
        patientName: patient.text,
        doctorName: doctor.text,
        rxNo: rxNo.text,
        note: note.text,
      );
      _toast(tr('اتسجل القيد — هيتزامن مع السيرفر'));
      await _load();
    } catch (e) {
      _toast('مش قادر أسجل: $e');
    }
  }

  Widget _claimsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: PharmColors.mintOf(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: PharmColors.lineOf(context)),
          ),
          child: Row(
            children: [
              Icon(Icons.health_and_safety_outlined, color: PharmColors.primaryOf(context)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(trf('{count} مطالبة معلقة · {amount} ج.م', {
                  'count': _claims.where((c) => c.status == 'pending').length,
                  'amount': _pendingTotal.toStringAsFixed(2),
                }),
                    style: TextStyle(fontWeight: FontWeight.w700, color: PharmColors.primaryOf(context))),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_companies.isNotEmpty) ...[
          Text(tr('شركات التأمين'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _companies)
                InfoPill(text: '${c.name} · ${c.coveragePercent.toStringAsFixed(0)}%', color: PharmColors.primaryOf(context)),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Text(tr('المطالبات'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 8),
        if (_claims.isEmpty)
          Padding(
            padding: EdgeInsets.all(20),
            child: Text(tr('مفيش مطالبات'), style: TextStyle(color: PharmColors.mutedOf(context))),
          ),
        for (final claim in _claims) _claimTile(claim),
      ],
    );
  }

  Widget _claimTile(Claim claim) {
    final color = claim.status == 'settled'
        ? PharmColors.primaryOf(context)
        : (claim.status == 'rejected' ? PharmColors.dangerOf(context) : PharmColors.warnOf(context));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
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
                Text(claim.saleCode.isEmpty ? tr('فاتورة') : claim.saleCode,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                Text(
                    trf('{company} · {amount} ج.م', {
                      'company': claim.companyName,
                      'amount': claim.amount.toStringAsFixed(2),
                    }),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
              ],
            ),
          ),
          InfoPill(text: claim.statusLabel, color: color),
          if (claim.status == 'pending') ...[
            if (roleAtLeast(widget.role, 'pharmacist')) ...[
              IconButton(
                tooltip: tr('تسوية'),
                icon: Icon(Icons.check_circle_outline, color: PharmColors.primaryOf(context)),
                onPressed: () => _settle(claim, 'settled'),
              ),
              IconButton(
                tooltip: tr('رفض'),
                icon: Icon(Icons.cancel_outlined, color: PharmColors.dangerOf(context)),
                onPressed: () => _settle(claim, 'rejected'),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _settle(Claim claim, String status) async {
    await widget.repository.settleClaim(claim, status);
    _load();
  }

  Widget _chronicTab() {
    final due = _chronic.where((m) => m.isDue()).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Text(
            trf('{due} مستحق الصرف النهارده من {total}', {
              'due': due.length,
              'total': _chronic.length,
            }),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (_chronic.isEmpty)
          Text(tr('مفيش أدوية مزمنة مسجلة'), style: TextStyle(color: PharmColors.mutedOf(context))),
        for (final med in _chronic)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: med.isDue() ? PharmColors.warnOf(context) : PharmColors.lineOf(context)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(med.productName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      Text(
                          trf('{customer} · {dose} · كل {days} يوم', {
                            'customer': med.customerName,
                            'dose': med.dose,
                            'days': med.refillDays,
                          }),
                          style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                      Text(trf('الصرف القادم: {date}',
                              {'date': med.nextRefill.isEmpty ? '—' : med.nextRefill}),
                          style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11)),
                    ],
                  ),
                ),
                if (med.isDue()) InfoPill(text: tr('مستحق'), color: PharmColors.warnOf(context)),
                IconButton(
                  tooltip: tr('تسجيل صرف'),
                  icon: Icon(Icons.medication_outlined, color: PharmColors.primaryOf(context)),
                  onPressed: () async {
                    await widget.repository.dispenseChronic(med);
                    _load();
                  },
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _controlledTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Text(tr('سجل الأدوية المراقبة / الجدول'),
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 4),
        Text(tr('الصرف من الكاشير بيتسجل تلقائيًا، والقيد اليدوي للاستلام والجرد والإتلاف.'),
            style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
        const SizedBox(height: 12),
        if (_controlled.isEmpty)
          Text(tr('مفيش قيود'), style: TextStyle(color: PharmColors.mutedOf(context))),
        for (final entry in _controlled)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PharmColors.lineOf(context)),
            ),
            child: Row(
              children: [
                InfoPill(text: entry.typeLabel, color: PharmColors.primaryOf(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(entry.productName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ),
                Text(trf('{count} شريط', {'count': entry.qtyStrips}),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              ],
            ),
          ),
      ],
    );
  }
}
