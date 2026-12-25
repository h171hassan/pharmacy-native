import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/marketing_repository.dart';
import '../../data/party_models.dart';
import '../../data/party_repository.dart';
import '../../widgets/common.dart';

/// العروض والولاء — نفس تبويب الموقع: عروض، أكواد خصم، وتعديل نقاط الولاء.
class OffersScreen extends StatefulWidget {
  const OffersScreen({super.key, this.repository, this.customers});

  final MarketingRepository? repository;
  final PartyRepository? customers;

  @override
  State<OffersScreen> createState() => _OffersScreenState();
}

class _OffersScreenState extends State<OffersScreen> {
  late final MarketingRepository _repo = widget.repository ?? MarketingRepository();
  late final PartyRepository _customers = widget.customers ?? PartyRepository();
  List<Map<String, dynamic>>? _offers;
  List<Map<String, dynamic>> _coupons = const [];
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
      final offers = await _repo.offers();
      List<Map<String, dynamic>> coupons = const [];
      try {
        coupons = await _repo.coupons();
      } catch (_) {
        coupons = const [];
      }
      if (!mounted) return;
      setState(() {
        _offers = offers;
        _coupons = coupons;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = MarketingRepository.errorText(e);
        _loading = false;
      });
    }
  }

  String _money(dynamic v) {
    final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim()) ?? 0;
    return n.toStringAsFixed(2);
  }

  String _str(dynamic v) => v == null ? '' : v.toString();

  Future<void> _newOffer() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewOfferSheet(repository: _repo),
    );
    if (ok == true) await _load();
  }

  Future<void> _newCoupon() async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _NewCouponSheet(repository: _repo),
    );
    if (ok == true) await _load();
  }

  Future<void> _adjustPoints() async {
    List<Customer> list = const [];
    try {
      list = await _customers.customers();
    } catch (_) {
      list = const [];
    }
    if (!mounted) return;
    if (list.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('مفيش عملاء على الجهاز — اسحب العملاء الأول.'))));
      return;
    }
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LoyaltySheet(repository: _repo, customers: list),
    );
    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('تم تعديل النقاط'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('العروض والولاء')),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (_loading && _offers == null) return const Center(child: CircularProgressIndicator());
          if (_error != null && _offers == null) {
            return ListView(padding: const EdgeInsets.all(20), children: [
              ErrorBanner(_error!),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
            ]);
          }
          final offers = _offers ?? const <Map<String, dynamic>>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              _sectionHeader(tr('العروض'), tr('إضافة عرض'), _newOffer),
              for (final o in offers)
                _row([
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_str(o['title']), style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (_str(o['description']).isNotEmpty)
                          Text(_str(o['description']),
                              style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                      ],
                    ),
                  ),
                  Text('${_str(o['discount_percent'])}%'),
                  const SizedBox(width: 8),
                  InfoPill(text: _str(o['category']).isEmpty ? tr('كل الأصناف') : _str(o['category'])),
                ], empty: tr('مفيش عروض')),
              const SizedBox(height: 16),
              _sectionHeader(tr('أكواد الخصم'), tr('إضافة كود'), _newCoupon),
              for (final c in _coupons)
                _row([
                  Expanded(child: Text(_str(c['code']), style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text(
                    (c['discount_percent'] ?? 0).toString() != '0'
                        ? '${_str(c['discount_percent'])}%'
                        : trf('{amount} ج.م', {'amount': _money(c['discount_amount'])}),
                  ),
                  const SizedBox(width: 8),
                  // «1/∞» بتتقلب بصريًا في RTL، فبنكتبها كلام.
                  InfoPill(text: trf('استخدام {used} من {max}', {
                    'used': _str(c['used_count']),
                    'max': (c['max_uses'] ?? '').toString().isEmpty ? '∞' : _str(c['max_uses']),
                  })),
                ], empty: tr('مفيش أكواد خصم')),
              const SizedBox(height: 16),
              _sectionHeader(tr('نقاط الولاء'), tr('تعديل النقاط'), _adjustPoints),
              Text(
                tr('العميل بيكسب نقطة لكل ١٠ ج.م، والنقطة بـ٠.٥ ج.م خصم في الكاشير.'),
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionHeader(String title, String action, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            TextButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(action),
            ),
          ],
        ),
      );

  Widget _row(List<Widget> children, {required String empty}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PharmCard(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: children),
        ),
      );
}

class _NewOfferSheet extends StatefulWidget {
  const _NewOfferSheet({required this.repository});
  final MarketingRepository repository;

  @override
  State<_NewOfferSheet> createState() => _NewOfferSheetState();
}

class _NewOfferSheetState extends State<_NewOfferSheet> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _percent = TextEditingController();
  final _category = TextEditingController();
  final _endsAt = TextEditingController();
  bool _active = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _percent.dispose();
    _category.dispose();
    _endsAt.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = tr('عنوان العرض مطلوب.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.createOffer(
        title: _title.text.trim(),
        description: _description.text,
        discountPercent: double.tryParse(_percent.text.trim()) ?? 0,
        category: _category.text,
        endsAt: _endsAt.text,
        active: _active,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = MarketingRepository.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: tr('عرض جديد'),
        saving: _saving,
        error: _error,
        onSave: _save,
        children: [
          TextField(controller: _title, decoration: InputDecoration(labelText: tr('العنوان'))),
          TextField(controller: _description, decoration: InputDecoration(labelText: tr('الوصف'))),
          TextField(
            controller: _percent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('نسبة الخصم')),
          ),
          TextField(controller: _category, decoration: InputDecoration(labelText: tr('الفئة'))),
          TextField(controller: _endsAt, decoration: InputDecoration(labelText: tr('ينتهي في'))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('نشط')),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        ],
      );
}

class _NewCouponSheet extends StatefulWidget {
  const _NewCouponSheet({required this.repository});
  final MarketingRepository repository;

  @override
  State<_NewCouponSheet> createState() => _NewCouponSheetState();
}

class _NewCouponSheetState extends State<_NewCouponSheet> {
  final _code = TextEditingController();
  final _percent = TextEditingController();
  final _amount = TextEditingController();
  final _minTotal = TextEditingController();
  final _maxUses = TextEditingController();
  final _expiresAt = TextEditingController();
  bool _active = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _percent.dispose();
    _amount.dispose();
    _minTotal.dispose();
    _maxUses.dispose();
    _expiresAt.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_code.text.trim().isEmpty) {
      setState(() => _error = tr('كود الخصم مطلوب.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.createCoupon(
        code: _code.text,
        discountPercent: double.tryParse(_percent.text.trim()) ?? 0,
        discountAmount: double.tryParse(_amount.text.trim()) ?? 0,
        minTotal: double.tryParse(_minTotal.text.trim()) ?? 0,
        maxUses: int.tryParse(_maxUses.text.trim()),
        expiresAt: _expiresAt.text,
        active: _active,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = MarketingRepository.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: tr('كود خصم'),
        saving: _saving,
        error: _error,
        onSave: _save,
        children: [
          TextField(controller: _code, decoration: InputDecoration(labelText: tr('الكود'))),
          TextField(
            controller: _percent,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('نسبة الخصم')),
          ),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('أو مبلغ ثابت')),
          ),
          TextField(
            controller: _minTotal,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('حد أدنى')),
          ),
          TextField(
            controller: _maxUses,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: tr('أقصى استخدام')),
          ),
          TextField(controller: _expiresAt, decoration: InputDecoration(labelText: tr('انتهاء'))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('نشط')),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        ],
      );
}

class _LoyaltySheet extends StatefulWidget {
  const _LoyaltySheet({required this.repository, required this.customers});
  final MarketingRepository repository;
  final List<Customer> customers;

  @override
  State<_LoyaltySheet> createState() => _LoyaltySheetState();
}

class _LoyaltySheetState extends State<_LoyaltySheet> {
  final _points = TextEditingController();
  int? _customerId;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _points.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final points = int.tryParse(_points.text.trim());
    if (_customerId == null || points == null) {
      setState(() => _error = tr('اختر عميل واكتب عدد النقاط (+/−).'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.adjustLoyalty(customerId: _customerId!, points: points);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = MarketingRepository.errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: tr('تعديل النقاط'),
        saving: _saving,
        error: _error,
        onSave: _save,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _customerId,
            decoration: InputDecoration(labelText: tr('العميل')),
            items: [
              for (final c in widget.customers)
                DropdownMenuItem(
                  value: c.serverId ?? c.id ?? 0,
                  child: Text('${c.name}${c.phone.isEmpty ? '' : ' · ${c.phone}'}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _customerId = v),
          ),
          TextField(
            controller: _points,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            decoration: InputDecoration(labelText: tr('نقاط (+/−)')),
          ),
        ],
      );
}

/// غلاف موحّد للشيتات: عنوان + حقول + زرار حفظ + رسالة خطأ.
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.title,
    required this.children,
    required this.onSave,
    required this.saving,
    this.error,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final bool saving;
  final String? error;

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
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              ...children,
              if (error != null) ...[
                const SizedBox(height: 8),
                ErrorBanner(error!),
              ],
              const SizedBox(height: 12),
              FilledButton(onPressed: saving ? null : onSave, child: Text(tr('حفظ'))),
            ],
          ),
        ),
      ),
    );
  }
}
