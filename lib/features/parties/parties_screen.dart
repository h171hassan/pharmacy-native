import 'package:flutter/material.dart';
import '../../app/i18n.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../data/input_rules.dart';
import '../../data/party_models.dart';
import '../../data/party_repository.dart';
import '../../widgets/common.dart';

/// الموردون والعملاء والآجل — تبويبين + تحصيل/سداد + أرصدة.
class PartiesScreen extends StatefulWidget {
  const PartiesScreen({super.key, required this.repository});

  final PartyRepository repository;

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();
  List<Customer> _customers = const [];
  List<Supplier> _suppliers = const [];
  ({double receivable, double payable}) _totals = (receivable: 0, payable: 0);
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final customers = await widget.repository.customers(query: _search.text);
    final suppliers = await widget.repository.suppliers(query: _search.text);
    final totals = await widget.repository.totals();
    if (!mounted) return;
    setState(() {
      _customers = customers;
      _suppliers = suppliers;
      _totals = totals;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الموردون والعملاء')),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          tabs: [Tab(text: tr('العملاء')), Tab(text: tr('الموردون'))],
        ),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: Column(
        children: [
          _totalsBar(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: TextField(
              controller: _search,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: tr('ابحث بالاسم أو التليفون'),
                prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: PharmColors.primaryOf(context)))
                : TabBarView(
                    controller: _tabs,
                    children: [_customersTab(), _suppliersTab()],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _tabs.index == 0 ? _addCustomer() : _addSupplier(),
        backgroundColor: PharmColors.primaryOf(context),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(_tabs.index == 0 ? tr('عميل جديد') : tr('مورد جديد')),
      ),
    );
  }

  Widget _totalsBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [PharmColors.accentOf(context), PharmColors.primaryOf(context)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('آجل العملاء'), style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                Text(trf('{amount} ج.م', {'amount': _totals.receivable.toStringAsFixed(2)}),
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          Container(width: 1, height: 34, color: Colors.white24),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('مستحق للموردين'), style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                  Text(trf('{amount} ج.م', {'amount': _totals.payable.toStringAsFixed(2)}),
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _customersTab() {
    if (_customers.isEmpty) {
      return EmptyState(tr('مفيش عملاء'), icon: Icons.people_outline, hint: tr('اضغط + لإضافة عميل'), onRefresh: _load);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      itemCount: _customers.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final c = _customers[i];
        final available = CreditMath.availableCredit(c);
        return _partyTile(
          name: c.name,
          subtitle: c.phone.isEmpty ? tr('بدون تليفون') : c.phone,
          balance: c.balance,
          extra: trf('متاح {amount}', {'amount': available.toStringAsFixed(2)}),
          isDebt: c.balance > 0,
          onEdit: () => _editCustomer(c),
          onPay: () => _pay(
            title: trf('تحصيل من {name}', {'name': c.name}),
            balance: c.balance,
            onPay: (amount) => widget.repository.payCustomer(c.id!, amount),
          ),
        );
      },
    );
  }

  Widget _suppliersTab() {
    if (_suppliers.isEmpty) {
      return EmptyState(tr('مفيش موردين'), icon: Icons.local_shipping_outlined, hint: tr('اضغط + لإضافة مورد'), onRefresh: _load);
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
      itemCount: _suppliers.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final s = _suppliers[i];
        return _partyTile(
          name: s.name,
          subtitle: s.phone.isEmpty ? (s.email.isEmpty ? tr('بدون بيانات') : s.email) : s.phone,
          balance: s.balance,
          extra: s.bonusTerms.isEmpty ? '' : trf('بونص: {terms}', {'terms': s.bonusTerms}),
          isDebt: s.balance > 0,
          onEdit: () => _editSupplier(s),
          onPay: () => _pay(
            title: trf('سداد لـ{name}', {'name': s.name}),
            balance: s.balance,
            onPay: (amount) => widget.repository.paySupplier(s.id!, amount),
          ),
        );
      },
    );
  }

  Widget _partyTile({
    required String name,
    required String subtitle,
    required double balance,
    required String extra,
    required bool isDebt,
    required VoidCallback onEdit,
    required VoidCallback onPay,
  }) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PharmColors.lineOf(context)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: PharmColors.mintSoftOf(context),
            child: Text(name.isEmpty ? tr('؟') : name.characters.first,
                style: TextStyle(color: PharmColors.primaryOf(context), fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                Text(subtitle, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                if (extra.isNotEmpty)
                  Text(extra, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(trf('{amount} ج.م', {'amount': balance.toStringAsFixed(2)}),
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: isDebt ? PharmColors.dangerOf(context) : PharmColors.primaryOf(context))),
              Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.edit_outlined, size: 18, color: PharmColors.mutedOf(context)),
                    onPressed: onEdit,
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.payments_outlined, size: 18, color: PharmColors.primaryOf(context)),
                    onPressed: onPay,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pay({
    required String title,
    required double balance,
    required Future<double> Function(double amount) onPay,
  }) async {
    final controller = TextEditingController(text: balance > 0 ? balance.toStringAsFixed(2) : '');
    final amount = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(trf('الرصيد الحالي: {amount} ج.م', {'amount': balance.toStringAsFixed(2)}),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(hintText: tr('المبلغ')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('إلغاء'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, double.tryParse(controller.text.trim())),
            child: Text(tr('تأكيد')),
          ),
        ],
      ),
    );
    if (amount == null) return;
    try {
      final newBalance = await onPay(amount);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trf('تم. الرصيد بقى {amount} ج.م',
              {'amount': newBalance.toStringAsFixed(2)})),
        ),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _addCustomer() => _editCustomer(null);

  Future<void> _addSupplier() => _editSupplier(null);

  Future<void> _editCustomer(Customer? initial) async {
    final result = await showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CustomerSheet(initial: initial),
    );
    if (result == null) return;
    await widget.repository.saveCustomer(result);
    _load();
  }

  Future<void> _editSupplier(Supplier? initial) async {
    final result = await showModalBottomSheet<Supplier>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SupplierSheet(initial: initial),
    );
    if (result == null) return;
    await widget.repository.saveSupplier(result);
    _load();
  }
}

class _SheetBase extends StatelessWidget {
  const _SheetBase({required this.title, required this.child});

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
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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

class _CustomerSheet extends StatefulWidget {
  const _CustomerSheet({this.initial});

  final Customer? initial;

  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _phone = TextEditingController(text: widget.initial?.phone ?? '');
  late final _address = TextEditingController(text: widget.initial?.address ?? '');
  late final _limit = TextEditingController(
      text: widget.initial == null ? '' : widget.initial!.creditLimit.toStringAsFixed(2));

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SheetBase(
      title: widget.initial == null ? tr('عميل جديد') : tr('تعديل عميل'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(tr('الاسم')),
          TextField(controller: _name, decoration: InputDecoration(hintText: tr('اسم العميل'))),
          const SizedBox(height: 12),
          FieldLabel(tr('التليفون')),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
          ),
          const SizedBox(height: 12),
          FieldLabel(tr('العنوان')),
          TextField(controller: _address, inputFormatters: [
            LengthLimitingTextInputFormatter(InputRules.addressMax)
          ]),
          const SizedBox(height: 12),
          FieldLabel(tr('حد الائتمان (جنيه)')),
          TextField(
            controller: _limit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          ),
          const SizedBox(height: 18),
          PrimaryButton(
            label: tr('حفظ'),
            icon: Icons.save_outlined,
            onPressed: () {
              if (_name.text.trim().isEmpty) return;
              Navigator.pop(
                context,
                (widget.initial ??
                        const Customer(name: ''))
                    .copyWith(
                      name: _name.text.trim(),
                      phone: _phone.text.trim(),
                      address: _address.text.trim(),
                      creditLimit: double.tryParse(_limit.text.trim()) ?? 0,
                    ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SupplierSheet extends StatefulWidget {
  const _SupplierSheet({this.initial});

  final Supplier? initial;

  @override
  State<_SupplierSheet> createState() => _SupplierSheetState();
}

class _SupplierSheetState extends State<_SupplierSheet> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _phone = TextEditingController(text: widget.initial?.phone ?? '');
  late final _email = TextEditingController(text: widget.initial?.email ?? '');
  late final _bonus = TextEditingController(text: widget.initial?.bonusTerms ?? '');

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _bonus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SheetBase(
      title: widget.initial == null ? tr('مورد جديد') : tr('تعديل مورد'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(tr('الاسم')),
          TextField(controller: _name, decoration: InputDecoration(hintText: tr('اسم المورد'))),
          const SizedBox(height: 12),
          FieldLabel(tr('التليفون')),
          TextField(controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr),
          const SizedBox(height: 12),
          FieldLabel(tr('البريد')),
          TextField(controller: _email, textDirection: TextDirection.ltr, inputFormatters: [
            LengthLimitingTextInputFormatter(InputRules.emailMax)
          ]),
          const SizedBox(height: 12),
          FieldLabel(tr('شروط البونص')),
          TextField(controller: _bonus, decoration: InputDecoration(hintText: tr('مثال: ١٠+١'))),
          const SizedBox(height: 18),
          PrimaryButton(
            label: tr('حفظ'),
            icon: Icons.save_outlined,
            onPressed: () {
              if (_name.text.trim().isEmpty) return;
              Navigator.pop(
                context,
                (widget.initial ?? const Supplier(name: '')).copyWith(
                  name: _name.text.trim(),
                  phone: _phone.text.trim(),
                  email: _email.text.trim(),
                  bonusTerms: _bonus.text.trim(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
