import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/insurance_models.dart';
import '../../data/insurance_repository.dart';
import '../../widgets/common.dart';

/// التأمين والمطالبات + الأدوية المزمنة + سجل المراقبة.
class InsuranceScreen extends StatefulWidget {
  const InsuranceScreen({super.key, required this.repository});

  final InsuranceRepository repository;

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
        title: const Text('التأمين والمزمنة والمراقبة'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(text: 'المطالبات'),
            Tab(text: 'المزمنة'),
            Tab(text: 'المراقبة'),
          ],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: PharmColors.primary))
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

  Widget _claimsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: PharmColors.mint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: PharmColors.line),
          ),
          child: Row(
            children: [
              const Icon(Icons.health_and_safety_outlined, color: PharmColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text('${_claims.where((c) => c.status == 'pending').length} مطالبة معلقة · '
                    '${_pendingTotal.toStringAsFixed(2)} ج.م',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_companies.isNotEmpty) ...[
          const Text('شركات التأمين', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _companies)
                InfoPill(text: '${c.name} · ${c.coveragePercent.toStringAsFixed(0)}%', color: PharmColors.primaryDark),
            ],
          ),
          const SizedBox(height: 16),
        ],
        const Text('المطالبات', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 8),
        if (_claims.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Text('مفيش مطالبات', style: TextStyle(color: PharmColors.muted)),
          ),
        for (final claim in _claims) _claimTile(claim),
      ],
    );
  }

  Widget _claimTile(Claim claim) {
    final color = claim.status == 'settled'
        ? PharmColors.primary
        : (claim.status == 'rejected' ? PharmColors.danger : PharmColors.warn);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(13),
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
                Text(claim.saleCode.isEmpty ? 'فاتورة' : claim.saleCode,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                Text('${claim.companyName} · ${claim.amount.toStringAsFixed(2)} ج.م',
                    style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
              ],
            ),
          ),
          InfoPill(text: claim.statusLabel, color: color),
          if (claim.status == 'pending') ...[
            IconButton(
              tooltip: 'تسوية',
              icon: const Icon(Icons.check_circle_outline, color: PharmColors.primary),
              onPressed: () => _settle(claim, 'settled'),
            ),
            IconButton(
              tooltip: 'رفض',
              icon: const Icon(Icons.cancel_outlined, color: PharmColors.danger),
              onPressed: () => _settle(claim, 'rejected'),
            ),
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
        Text('${due.length} مستحق الصرف النهارده من ${_chronic.length}',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (_chronic.isEmpty)
          const Text('مفيش أدوية مزمنة مسجلة', style: TextStyle(color: PharmColors.muted)),
        for (final med in _chronic)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: med.isDue() ? PharmColors.warn : PharmColors.line),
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
                      Text('${med.customerName} · ${med.dose} · كل ${med.refillDays} يوم',
                          style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
                      Text('الصرف القادم: ${med.nextRefill.isEmpty ? '—' : med.nextRefill}',
                          style: const TextStyle(color: PharmColors.muted, fontSize: 11)),
                    ],
                  ),
                ),
                if (med.isDue()) const InfoPill(text: 'مستحق', color: PharmColors.warn),
                IconButton(
                  tooltip: 'تسجيل صرف',
                  icon: const Icon(Icons.medication_outlined, color: PharmColors.primary),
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
        const Text('سجل الأدوية المراقبة / الجدول',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 4),
        const Text('الصرف من الكاشير بيتسجل تلقائيًا، والقيد اليدوي للاستلام والجرد والإتلاف.',
            style: TextStyle(color: PharmColors.muted, fontSize: 11.5)),
        const SizedBox(height: 12),
        if (_controlled.isEmpty)
          const Text('مفيش قيود', style: TextStyle(color: PharmColors.muted)),
        for (final entry in _controlled)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PharmColors.line),
            ),
            child: Row(
              children: [
                InfoPill(text: entry.typeLabel, color: PharmColors.primaryDark),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(entry.productName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                ),
                Text('${entry.qtyStrips} شريط',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
              ],
            ),
          ),
      ],
    );
  }
}
