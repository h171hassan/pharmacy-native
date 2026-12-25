import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/branch_admin_repository.dart';
import '../../widgets/common.dart';

/// شاشة الفروع — للمالك فقط.
///
/// بتعرض كل الفروع (اسم، كود، مستخدمين، أصناف ومخزون، حالة)، وإضافة/تعديل فرع،
/// وربط/فصل مستخدم بفرع. أي دور أقل بيشوف رسالة واضحة ومفيش تعديل.
class BranchesScreen extends StatefulWidget {
  const BranchesScreen({super.key, required this.role, this.repository});

  final String role;
  final BranchAdminRepository? repository;

  @override
  State<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends State<BranchesScreen> {
  late final BranchAdminRepository _repo = widget.repository ?? BranchAdminRepository();

  List<BranchInfo> _branches = const [];
  List<BranchUser> _users = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

  bool get _allowed => canManageBranches(widget.role);

  @override
  void initState() {
    super.initState();
    if (_allowed) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final branches = await _repo.branches();
      final users = await _repo.users();
      if (!mounted) return;
      setState(() {
        _branches = branches;
        _users = users;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _short(e);
      });
    }
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  /// رسالة واضحة لحد الفروع في الترخيص بدل خطأ غامض.
  String _branchError(Object e) {
    final text = _short(e);
    if (text.contains(tr('حد الفروع')) || text.contains(tr('ترخيصك'))) {
      return trf('{message}. عشان تفتح فرع جديد لازم تزوّد حد الفروع في ترخيص الصيدلية. الفروع الحالية شغالة عادي.',
          {'message': text});
    }
    return text;
  }

  Future<void> _openForm({BranchInfo? branch}) async {
    final name = TextEditingController(text: branch?.name ?? '');
    final code = TextEditingController(text: branch?.code ?? '');
    final address = TextEditingController(text: branch?.address ?? '');
    final phone = TextEditingController(text: branch?.phone ?? '');
    final hours = TextEditingController(text: branch?.openingHours ?? '');
    final notes = TextEditingController(text: branch?.notes ?? '');
    int? managerId = branch?.managerId;
    bool active = branch?.active ?? true;
    final managers = _users.where((u) => u.role == 'manager' || u.role == 'owner').toList();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(branch == null ? tr('فرع جديد') : tr('تعديل فرع')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: InputDecoration(labelText: tr('اسم الفرع'))),
                TextField(controller: code, decoration: InputDecoration(labelText: tr('كود الفرع'))),
                TextField(controller: address, decoration: InputDecoration(labelText: tr('العنوان'))),
                TextField(controller: phone, decoration: InputDecoration(labelText: tr('الهاتف'))),
                TextField(controller: hours, decoration: InputDecoration(labelText: tr('مواعيد العمل'))),
                DropdownButtonFormField<int?>(
                  initialValue: managerId,
                  decoration: InputDecoration(labelText: tr('مدير الفرع')),
                  items: [
                    const DropdownMenuItem<int?>(value: null, child: Text('—')),
                    for (final u in managers) DropdownMenuItem<int?>(value: u.id, child: Text(u.name)),
                  ],
                  onChanged: (v) => setLocal(() => managerId = v),
                ),
                TextField(controller: notes, decoration: InputDecoration(labelText: tr('ملاحظات'))),
                SwitchListTile(
                  value: active,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('نشط')),
                  onChanged: (v) => setLocal(() => active = v),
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
    if (name.text.trim().isEmpty) {
      setState(() => _error = tr('اسم الفرع مطلوب.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = <String, dynamic>{
        'name': name.text.trim(),
        'code': code.text.trim(),
        'address': address.text.trim(),
        'phone': phone.text.trim(),
        'opening_hours': hours.text.trim(),
        'notes': notes.text.trim(),
        'manager_id': managerId,
        'active': active ? 1 : 0,
      };
      if (branch == null) {
        await _repo.createBranch(body);
      } else {
        await _repo.updateBranch(branch.id, body);
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = branch == null ? tr('الفرع اتضاف.') : tr('الفرع اتعدّل.');
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أحفظ الفرع ({error}).', {'error': _branchError(e)});
      });
    }
  }

  Future<void> _deactivate(BranchInfo branch) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('تعطيل {name}؟', {'name': branch.name})),
        content: Text(tr('الفرع هيتعطّل ومش هيظهر في البيع. المستخدمين والبيانات بتفضل زي ما هي.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('تعطيل'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _repo.deactivateBranch(branch.id);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = trf('الفرع {name} اتعطّل.', {'name': branch.name});
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أعطّل الفرع ({error}).', {'error': _branchError(e)});
      });
    }
  }

  Future<void> _openUsers() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.7,
            builder: (ctx, scroll) => ListView(
              controller: scroll,
              padding: const EdgeInsets.all(14),
              children: [
                Text(tr('ربط المستخدمين بالفروع'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 4),
                Text(tr('اختار الفرع لكل مستخدم. «بدون فرع» بيفصل المستخدم.'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                const SizedBox(height: 10),
                for (final u in _users)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                              Text('${u.email} · ${u.role}', style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                            ],
                          ),
                        ),
                        DropdownButton<int?>(
                          value: _branches.any((b) => b.id == u.branchId) ? u.branchId : null,
                          items: [
                            DropdownMenuItem<int?>(value: null, child: Text(tr('بدون فرع'), style: TextStyle(fontSize: 12))),
                            for (final b in _branches)
                              DropdownMenuItem<int?>(value: b.id, child: Text(b.name, style: const TextStyle(fontSize: 12))),
                          ],
                          onChanged: _busy
                              ? null
                              : (v) async {
                                  setSheet(() => _busy = true);
                                  try {
                                    await _repo.setUserBranch(u, v);
                                    if (!mounted) return;
                                    setSheet(() => _busy = false);
                                    await _load();
                                    setSheet(() {});
                                  } catch (e) {
                                    if (!mounted) return;
                                    setSheet(() {
                                      _busy = false;
                                      _error =
                                          trf('مش قادر أربط المستخدم ({error}).', {'error': _short(e)});
                                    });
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('الفروع'))),
          body: Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text(tr('شاشة الفروع لمالك الصيدلية فقط. حسابك مش مسموح له يعدّل الفروع أو يربط مستخدمين.'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14)),
            ),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('الفروع')),
          actions: [
            IconButton(onPressed: _busy ? null : _openUsers, icon: const Icon(Icons.people_outline), tooltip: tr('ربط المستخدمين')),
            IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: tr('تحديث')),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _busy ? null : () => _openForm(),
          icon: const Icon(Icons.add_business_outlined),
          label: Text(tr('إضافة فرع')),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
                  if (_notice != null) ...[
                    PharmCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Icon(Icons.check_circle_outline, color: PharmColors.primaryOf(context), size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_notice!, style: const TextStyle(fontSize: 12))),
                      ]),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final b in _branches) _branchCard(b),
                  if (_branches.isEmpty) Center(child: Text(tr('مفيش فروع'))),
                  const SizedBox(height: 70),
                ],
              ),
      ),
    );
  }

  Widget _branchCard(BranchInfo b) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: b.active ? PharmColors.primaryOf(context) : PharmColors.lineOf(context),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(b.active ? tr('نشط') : tr('معطّل'),
                      style: TextStyle(color: b.active ? Colors.white : PharmColors.mutedOf(context), fontSize: 10.5)),
                ),
              ],
            ),
            if (b.code.isNotEmpty)
              Text(trf('كود: {code}', {'code': b.code}),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            const SizedBox(height: 6),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Text(trf('مستخدمين: {count}', {'count': b.users}), style: const TextStyle(fontSize: 12)),
                Text(trf('أصناف: {count}', {'count': b.products}), style: const TextStyle(fontSize: 12)),
                Text(trf('مخزون: {count} شريط', {'count': b.stock.toStringAsFixed(0)}),
                    style: const TextStyle(fontSize: 12)),
              ],
            ),
            if (b.managerName.isNotEmpty)
              Text(trf('المدير: {name}', {'name': b.managerName}),
                  style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
            if (b.address.isNotEmpty)
              Text(b.address, style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            const SizedBox(height: 6),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _openForm(branch: b),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(tr('تعديل'), style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 8),
                if (b.active)
                  TextButton(
                    onPressed: _busy ? null : () => _deactivate(b),
                    child: Text(tr('تعطيل'), style: TextStyle(fontSize: 12, color: Colors.red)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
