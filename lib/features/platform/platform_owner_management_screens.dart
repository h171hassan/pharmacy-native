import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../data/platform_owner_repository.dart';
import '../../widgets/common.dart';
import '../settings/settings_screen.dart';

const ownerPlanLabels = <String, String>{
  'trial': 'تجريبي', // i18n-ignore
  'monthly': 'شهري', // i18n-ignore
  'quarterly': 'ربع سنوي', // i18n-ignore
  'semiannual': 'نصف سنوي', // i18n-ignore
  'annual': 'سنوي', // i18n-ignore
  'lifetime': 'دائم', // i18n-ignore
};

class OwnerPlanSelection {
  const OwnerPlanSelection({
    required this.plan,
    required this.addonBranches,
    required this.addonDevices,
  });

  final String plan;
  final int addonBranches;
  final int addonDevices;
}

Future<OwnerPlanSelection?> showOwnerPlanSelectionDialog({
  required BuildContext context,
  required List<PlatformPlanOption> serverPlans,
  String? initialPlan,
}) => showDialog<OwnerPlanSelection>(
  context: context,
  builder: (_) => _OwnerPlanSelectionDialog(
    serverPlans: serverPlans,
    initialPlan: initialPlan,
  ),
);

class _OwnerPlanSelectionDialog extends StatefulWidget {
  const _OwnerPlanSelectionDialog({
    required this.serverPlans,
    this.initialPlan,
  });

  final List<PlatformPlanOption> serverPlans;
  final String? initialPlan;

  @override
  State<_OwnerPlanSelectionDialog> createState() =>
      _OwnerPlanSelectionDialogState();
}

class _OwnerPlanSelectionDialogState extends State<_OwnerPlanSelectionDialog> {
  static const _codes = [
    'trial',
    'monthly',
    'quarterly',
    'semiannual',
    'annual',
    'lifetime',
  ];

  late String? _plan = _codes.contains(widget.initialPlan)
      ? widget.initialPlan
      : null;
  final _branches = TextEditingController(text: '0');
  final _devices = TextEditingController(text: '0');

  @override
  void dispose() {
    _branches.dispose();
    _devices.dispose();
    super.dispose();
  }

  PlatformPlanOption? _serverPlan(String id) =>
      widget.serverPlans.where((plan) => plan.id == id).firstOrNull;

  String _label(String code) {
    final server = _serverPlan(code);
    final name = server?.name.trim() ?? '';
    final price = server?.price ?? 0;
    if (name.isNotEmpty && price > 0) {
      return '$name · ${formatNumber(price)} ${server!.currency}';
    }
    return tr(ownerPlanLabels[code] ?? code);
  }

  int? _parseNonNegative(String value) {
    final number = int.tryParse(value.trim());
    if (number == null || number < 0) return null;
    return number;
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: AlertDialog(
      title: Text(tr('مدة الاشتراك والإضافات')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _plan,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('المدة')),
                items: [
                  for (final code in _codes)
                    DropdownMenuItem(value: code, child: Text(_label(code))),
                ],
                onChanged: (value) => setState(() => _plan = value),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _branches,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('إضافات الفروع'),
                  helperText: tr('اكتب ٠ إذا لم ترد إضافة فروع.'),
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _devices,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('إضافات الأجهزة'),
                  helperText: tr('اكتب ٠ إذا لم ترد إضافة أجهزة.'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          onPressed:
              _plan == null ||
                  _parseNonNegative(_branches.text) == null ||
                  _parseNonNegative(_devices.text) == null
              ? null
              : () => Navigator.pop(
                  context,
                  OwnerPlanSelection(
                    plan: _plan!,
                    addonBranches: _parseNonNegative(_branches.text)!,
                    addonDevices: _parseNonNegative(_devices.text)!,
                  ),
                ),
          child: Text(tr('متابعة')),
        ),
      ],
    ),
  );
}

class CreatePlatformTenantScreen extends StatefulWidget {
  const CreatePlatformTenantScreen({
    super.key,
    required this.repository,
    required this.serverPlans,
  });

  final PlatformOwnerRepository repository;
  final List<PlatformPlanOption> serverPlans;

  @override
  State<CreatePlatformTenantScreen> createState() =>
      _CreatePlatformTenantScreenState();
}

class _CreatePlatformTenantScreenState
    extends State<CreatePlatformTenantScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _slug = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _branches = TextEditingController(text: '0');
  final _devices = TextEditingController(text: '0');
  final _phone = TextEditingController();
  final _place = TextEditingController();
  final _maxDevices = TextEditingController();
  String? _plan;
  bool _saving = false;
  bool _obscurePassword = true;
  bool _created = false;
  String? _error;
  String? _licenseKey;

  @override
  void dispose() {
    _name.dispose();
    _slug.dispose();
    _email.dispose();
    _password.dispose();
    _branches.dispose();
    _devices.dispose();
    _phone.dispose();
    _place.dispose();
    _maxDevices.dispose();
    super.dispose();
  }

  String? _optionalNonNegativeValidator(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final number = int.tryParse(value.trim());
    if (number == null || number < 0) return tr('اكتب رقمًا صحيحًا غير سالب.');
    return null;
  }

  String? _nonNegativeValidator(String? value) {
    final number = int.tryParse((value ?? '').trim());
    if (number == null || number < 0) return tr('اكتب رقمًا صحيحًا غير سالب.');
    return null;
  }

  Future<void> _create() async {
    if (_created ||
        _formKey.currentState?.validate() != true ||
        _plan == null) {
      if (_plan == null && mounted) {
        setState(() => _error = tr('اختَر الباقة أولًا.'));
      }
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.repository.createTenant(
        name: _name.text.trim(),
        slug: _slug.text.trim(),
        ownerEmail: _email.text.trim(),
        ownerPassword: _password.text,
        plan: _plan!,
        addonBranches: int.parse(_branches.text.trim()),
        addonDevices: int.parse(_devices.text.trim()),
        ownerPhone: _phone.text.trim(),
        placeName: _place.text.trim(),
        maxDevices: int.tryParse(_maxDevices.text.trim()),
      );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _created = true;
        _password.clear();
        _licenseKey = '${result['license_key'] ?? ''}'.trim();
        _error = null;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.status == 404 || error.status == 501
            ? tr('إنشاء الصيدليات غير متاح من السيرفر حتى الآن.')
            : error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = tr('تعذر إنشاء الصيدلية. راجع البيانات وحاول مرة أخرى.');
      });
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(title: Text(tr('إنشاء صيدلية'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_created)
                PharmCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('تم إنشاء الصيدلية'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _licenseKey == null || _licenseKey!.isEmpty
                            ? tr(
                                'لم يرجع السيرفر مفتاح الترخيص. راجع الصيدلية قبل الإغلاق.',
                              )
                            : tr('انسخ مفتاح الترخيص واحتفظ به.'),
                      ),
                      if (_licenseKey != null && _licenseKey!.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        SelectableText(
                          _licenseKey!,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => Clipboard.setData(
                            ClipboardData(text: _licenseKey!),
                          ),
                          icon: const Icon(Icons.copy_rounded),
                          label: Text(tr('نسخ مفتاح الترخيص')),
                        ),
                      ],
                      const SizedBox(height: 10),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(tr('رجوع إلى لوحة المالك')),
                      ),
                    ],
                  ),
                )
              else
                PharmCard(
                  child: Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _name,
                          enabled: !_saving,
                          decoration: InputDecoration(
                            labelText: tr('اسم الصيدلية'),
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? tr('اسم الصيدلية مطلوب.')
                              : null,
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _slug,
                          enabled: !_saving,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            labelText: tr('رمز الصيدلية (slug)'),
                            helperText: tr(
                              'استخدم حروفًا صغيرة وأرقامًا وشرطة.',
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty)
                              return tr('رمز الصيدلية مطلوب.');
                            if (!RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$')
                                .hasMatch(value.trim())) {
                              return tr(
                                'استخدم حروفًا إنجليزية صغيرة وأرقامًا وشرطة بين الكلمات.',
                              );
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _email,
                          enabled: !_saving,
                          keyboardType: TextInputType.emailAddress,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(
                            labelText: tr('بريد مالك الصيدلية'),
                          ),
                          validator: (value) =>
                              value == null ||
                                  !RegExp(r'^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$')
                                      .hasMatch(value.trim())
                              ? tr('اكتب بريدًا إلكترونيًا صالحًا.')
                              : null,
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _password,
                          enabled: !_saving,
                          obscureText: _obscurePassword,
                          decoration: InputDecoration(
                            labelText: tr('كلمة المرور المبدئية'),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? tr('إظهار')
                                  : tr('إخفاء'),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) =>
                              value == null || value.length < 10
                              ? tr(
                                  'كلمة المرور المبدئية لازم تكون 10 أحرف على الأقل.',
                                )
                              : null,
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _phone,
                          enabled: !_saving,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: tr('موبايل المالك (اختياري)'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _place,
                          enabled: !_saving,
                          decoration: InputDecoration(
                            labelText: tr('المكان (اختياري)'),
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: _plan,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: tr('الباقة / المدة'),
                          ),
                          items: [
                            for (final entry in ownerPlanLabels.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(tr(entry.value)),
                              ),
                          ],
                          onChanged: _saving
                              ? null
                              : (value) => setState(() => _plan = value),
                          validator: (value) =>
                              value == null ? tr('اختَر الباقة.') : null,
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _branches,
                                enabled: !_saving,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: tr('إضافات الفروع'),
                                ),
                                validator: _nonNegativeValidator,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _devices,
                                enabled: !_saving,
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: tr('إضافات الأجهزة'),
                                ),
                                validator: _nonNegativeValidator,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _maxDevices,
                          enabled: !_saving,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: tr('الحد الأقصى للأجهزة (اختياري)'),
                          ),
                          validator: _optionalNonNegativeValidator,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          ErrorBanner(_error!),
                        ],
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _create,
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.add_business_outlined),
                            label: Text(tr('إنشاء الصيدلية')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class TenantUsersScreen extends StatefulWidget {
  const TenantUsersScreen({
    super.key,
    required this.repository,
    required this.tenant,
  });

  final PlatformOwnerRepository repository;
  final PlatformTenantSummary tenant;

  @override
  State<TenantUsersScreen> createState() => _TenantUsersScreenState();
}

class _TenantUsersScreenState extends State<TenantUsersScreen> {
  static const _roles = ['owner', 'manager', 'pharmacist', 'cashier'];
  List<PlatformTenantUser>? _users;
  bool _loading = true;
  bool _waitingForApi = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _waitingForApi = false;
    });
    try {
      final users = await widget.repository.fetchTenantUsers(widget.tenant.id);
      if (!mounted) return;
      setState(() {
        _users = users;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        // رسالة السيرفر الحقيقية هي اللي تتعرض. «لسه مش منشور» بتظهر بس لو
        // السيرفر رد 404/501 من غير أي نص من عنده.
        _waitingForApi =
            (error.status == 404 || error.status == 501) && error.message.trim().isEmpty;
        _error = _waitingForApi ? null : error.message;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل حسابات الصيدلية.');
        });
    }
  }

  String _roleLabel(String role) => switch (role) {
    'owner' => tr('مالك'),
    'manager' => tr('مدير'),
    'pharmacist' => tr('صيدلي'),
    'cashier' => tr('كاشير'),
    _ => role,
  };

  bool _isLastActiveOwner(PlatformTenantUser user) =>
      user.role == 'owner' &&
      user.active &&
      (_users ?? const [])
              .where((other) => other.role == 'owner' && other.active)
              .length <=
          1;

  Future<void> _updateUser(
    PlatformTenantUser user,
    Map<String, dynamic> changes,
  ) async {
    if (_isLastActiveOwner(user) &&
        ((changes['active'] == 0) ||
            (changes['role'] != null && changes['role'] != 'owner'))) {
      setState(
        () => _error = tr('لا يمكن تعطيل أو تغيير دور آخر مالك نشط للصيدلية.'),
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.updateTenantUser(
        widget.tenant.id,
        user.id,
        changes,
      );
      await _load();
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = error.message;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = tr('تعذر تحديث الحساب.');
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _chooseRole(PlatformTenantUser user) async {
    String selected = user.role;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('تغيير دور الحساب')),
          content: DropdownButtonFormField<String>(
            initialValue: selected,
            items: [
              for (final role in _roles)
                DropdownMenuItem(value: role, child: Text(_roleLabel(role))),
            ],
            onChanged: (value) =>
                setDialogState(() => selected = value ?? selected),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: Text(tr('حفظ')),
            ),
          ],
        ),
      ),
    );
    if (result == null || result == user.role || !mounted) return;
    await _updateUser(user, {'role': result});
  }

  Future<void> _addUser() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _CreateTenantUserDialog(),
    );
    if (result == null || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.createTenantUser(widget.tenant.id, result);
      await _load();
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = error.message;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = tr('تعذر إنشاء الحساب.');
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(
        title: Text(trf('حسابات {name}', {'name': widget.tenant.name})),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: tr('إضافة حساب'),
            onPressed: _saving || _waitingForApi ? null : _addUser,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: _loading && _users == null
          ? const Center(child: CircularProgressIndicator())
          : _waitingForApi
          ? _apiNotReady(
              context,
              tr('إدارة حسابات الصيدليات ستتاح بعد نشر واجهة الخادم.'),
            )
          : _error != null && _users == null
          ? _errorView(context, onOpenTeam: _teamManaged ? _openTeamScreen : null)
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ErrorBanner(_error!),
                if (_users == null || _users!.isEmpty)
                  PharmCard(child: Text(tr('لا توجد حسابات لعرضها.')))
                else
                  for (final user in _users!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: PharmCard(
                        child: Column(
                          children: [
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                child: Text(
                                  user.name.isEmpty
                                      ? '?'
                                      : user.name.characters.first,
                                ),
                              ),
                              title: Text(
                                user.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                [
                                      user.email,
                                      user.phone,
                                      if (user.branchName.isNotEmpty)
                                        user.branchName,
                                    ]
                                    .where((value) => value.isNotEmpty)
                                    .join(' · '),
                              ),
                              trailing: PopupMenuButton<String>(
                                enabled: !_saving,
                                onSelected: (value) {
                                  if (value == 'role') _chooseRole(user);
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'role',
                                    child: Text(tr('تغيير الدور')),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                Chip(label: Text(_roleLabel(user.role))),
                                const Spacer(),
                                Text(user.active ? tr('نشط') : tr('موقوف')),
                                Switch(
                                  value: user.active,
                                  onChanged: _saving
                                      ? null
                                      : (value) => _updateUser(user, {
                                          'active': value ? 1 : 0,
                                        }),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
    ),
  );

  /// السيرفر بيقول إن حسابات الصيدلية الرئيسية تُدار من شاشة الفريق.
  bool get _teamManaged =>
      (_error ?? '').contains(tr('الفريق')) || (_error ?? '').toLowerCase().contains('team');

  void _openTeamScreen() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(role: 'owner', userName: ''),
      ),
    );
  }

  Widget _apiNotReady(BuildContext context, String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_sync_outlined,
            size: 42,
            color: PharmColors.warnOf(context),
          ),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: PharmColors.inkOf(context)),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(tr('حاول تاني')),
          ),
        ],
      ),
    ),
  );

  Widget _errorView(BuildContext context, {VoidCallback? onOpenTeam}) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ErrorBanner(_error ?? tr('تعذر تحميل الحسابات.')),
          const SizedBox(height: 8),
          if (onOpenTeam != null) ...[
            FilledButton.icon(
              onPressed: onOpenTeam,
              icon: const Icon(Icons.groups_outlined),
              label: Text(tr('افتح شاشة الفريق')),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(tr('حاول تاني')),
          ),
        ],
      ),
    ),
  );
}

class _CreateTenantUserDialog extends StatefulWidget {
  const _CreateTenantUserDialog();
  @override
  State<_CreateTenantUserDialog> createState() =>
      _CreateTenantUserDialogState();
}

class _CreateTenantUserDialogState extends State<_CreateTenantUserDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _phone = TextEditingController();
  final _branch = TextEditingController();
  String _role = 'cashier';
  bool _hidePassword = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _phone.dispose();
    _branch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: AlertDialog(
      title: Text(tr('إضافة حساب للصيدلية')),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('الاسم')),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? tr('الاسم مطلوب.') : null,
                ),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: tr('البريد الإلكتروني'),
                  ),
                  validator: (v) => v == null || !v.contains('@')
                      ? tr('اكتب بريدًا صالحًا.')
                      : null,
                ),
                TextFormField(
                  controller: _password,
                  obscureText: _hidePassword,
                  decoration: InputDecoration(
                    labelText: tr('كلمة المرور'),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _hidePassword = !_hidePassword),
                      icon: Icon(
                        _hidePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) =>
                      v == null || v.isEmpty ? tr('كلمة المرور مطلوبة.') : null,
                ),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: tr('الموبايل (اختياري)'),
                  ),
                ),
                TextFormField(
                  controller: _branch,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('رقم الفرع (اختياري)'),
                  ),
                  validator: (v) =>
                      v == null ||
                          v.trim().isEmpty ||
                          int.tryParse(v.trim()) != null
                      ? null
                      : tr('رقم الفرع لازم يكون رقمًا.'),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  decoration: InputDecoration(labelText: tr('الدور')),
                  items: [
                    for (final role in const [
                      'owner',
                      'manager',
                      'pharmacist',
                      'cashier',
                    ])
                      DropdownMenuItem(
                        value: role,
                        child: Text(switch (role) {
                          'owner' => tr('مالك'),
                          'manager' => tr('مدير'),
                          'pharmacist' => tr('صيدلي'),
                          _ => tr('كاشير'),
                        }),
                      ),
                  ],
                  onChanged: (value) => setState(() => _role = value ?? _role),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          onPressed: () {
            if (_form.currentState?.validate() != true) return;
            final branch = int.tryParse(_branch.text.trim());
            Navigator.pop(context, <String, dynamic>{
              'name': _name.text.trim(),
              'email': _email.text.trim(),
              'password': _password.text,
              'role': _role,
              if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
              if (branch != null) 'branch_id': branch,
            });
          },
          child: Text(tr('إنشاء الحساب')),
        ),
      ],
    ),
  );
}

class TenantDevicesScreen extends StatefulWidget {
  const TenantDevicesScreen({
    super.key,
    required this.repository,
    required this.tenant,
  });
  final PlatformOwnerRepository repository;
  final PlatformTenantSummary tenant;
  @override
  State<TenantDevicesScreen> createState() => _TenantDevicesScreenState();
}

class _TenantDevicesScreenState extends State<TenantDevicesScreen> {
  List<PlatformDeviceSummary>? _devices;
  bool _loading = true;
  bool _waitingForApi = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _waitingForApi = false;
    });
    try {
      final devices = await widget.repository.fetchTenantDevices(
        widget.tenant.id,
      );
      if (mounted)
        setState(() {
          _devices = devices;
          _loading = false;
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _loading = false;
          _waitingForApi =
              (error.status == 404 || error.status == 501) && error.message.trim().isEmpty;
          _error = _waitingForApi ? null : error.message;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل الأجهزة.');
        });
    }
  }

  Future<void> _revoke(PlatformDeviceSummary device) async {
    final ok =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('إلغاء تفعيل الجهاز؟')),
            content: Text(
              trf('لن يستطيع {email} استخدام هذا الجهاز بعد إلغاء تفعيله.', {
                'email': device.userEmail.isEmpty
                    ? device.installId
                    : device.userEmail,
              }),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('إلغاء')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('إلغاء التفعيل')),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.revokeTenantDevice(
        widget.tenant.id,
        device.installId,
      );
      await _load();
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = error.message;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر إلغاء تفعيل الجهاز.');
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(
        title: Text(trf('أجهزة {name}', {'name': widget.tenant.name})),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading && _devices == null
          ? const Center(child: CircularProgressIndicator())
          : _waitingForApi
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cloud_sync_outlined,
                      size: 42,
                      color: PharmColors.warnOf(context),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr('إدارة الأجهزة ستتاح بعد نشر واجهة الخادم.'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(tr('حاول تاني')),
                    ),
                  ],
                ),
              ),
            )
          : _error != null && _devices == null
          ? Center(child: ErrorBanner(_error!))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ErrorBanner(_error!),
                if (_devices == null || _devices!.isEmpty)
                  PharmCard(child: Text(tr('مفيش أجهزة مسجلة على الصيدلية دي')))
                else
                  for (final d in _devices!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PharmCard(
                        child: ListTile(
                          leading: const Icon(Icons.devices_outlined),
                          title: Text(
                            d.deviceName.isEmpty ? d.installId : d.deviceName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            [
                              d.userEmail,
                              d.status,
                              if (d.firstSeenAt.isNotEmpty)
                                '${tr('أول ظهور')}: ${d.firstSeenAt}',
                              if (d.lastSeenAt.isNotEmpty)
                                '${tr('آخر ظهور')}: ${d.lastSeenAt}',
                            ].where((v) => v.isNotEmpty).join(' · '),
                          ),
                          trailing: TextButton(
                            onPressed: _busy ? null : () => _revoke(d),
                            child: Text(tr('إلغاء التفعيل')),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
    ),
  );
}

class PlatformLicensesScreen extends StatefulWidget {
  const PlatformLicensesScreen({super.key, required this.repository});
  final PlatformOwnerRepository repository;
  @override
  State<PlatformLicensesScreen> createState() => _PlatformLicensesScreenState();
}

class _PlatformLicensesScreenState extends State<PlatformLicensesScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<PlatformLicenseSummary> _licenses = const [];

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
      final licenses = await widget.repository.fetchLicenses();
      if (mounted)
        setState(() {
          _licenses = licenses;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل التراخيص. تحقق من اتصال المالك العام.');
        });
    }
  }

  Future<void> _create() async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) {
        final name = TextEditingController();
        final email = TextEditingController();
        final password = TextEditingController();
        final place = TextEditingController();
        String plan = 'standard';
        return StatefulBuilder(
          builder: (context, setDialog) => AlertDialog(
            title: Text(tr('إصدار ترخيص مستقل')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: InputDecoration(labelText: tr('اسم العميل')),
                  ),
                  TextField(
                    controller: place,
                    decoration: InputDecoration(
                      labelText: tr('المكان (اختياري)'),
                    ),
                  ),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(labelText: tr('بريد المالك')),
                  ),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: tr('كلمة مرور المالك، 10 أحرف على الأقل'),
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: plan,
                    decoration: InputDecoration(labelText: tr('الباقة والمدة')),
                    items: [
                      DropdownMenuItem(
                        value: 'free',
                        child: Text(tr('free · 30 يوم')),
                      ),
                      DropdownMenuItem(
                        value: 'trial',
                        child: Text(tr('trial · 14 يوم')),
                      ),
                      DropdownMenuItem(
                        value: 'standard',
                        child: Text(tr('standard · 365 يوم')),
                      ),
                      DropdownMenuItem(
                        value: 'pro',
                        child: Text(tr('pro · 365 يوم')),
                      ),
                      DropdownMenuItem(
                        value: 'lifetime',
                        child: Text(tr('lifetime · بلا انتهاء')),
                      ),
                    ],
                    onChanged: (v) => setDialog(() {
                      if (v != null) plan = v;
                    }),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('إلغاء')),
              ),
              FilledButton(
                onPressed: () {
                  if (name.text.trim().isEmpty ||
                      !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                          .hasMatch(email.text.trim()) ||
                      password.text.length < 10)
                    return;
                  Navigator.pop(context, {
                    'client_name': name.text.trim(),
                    'owner_email': email.text.trim(),
                    'owner_password': password.text,
                    'place_name': place.text.trim(),
                    'plan': plan,
                  });
                },
                child: Text(tr('إصدار')),
              ),
            ],
          ),
        );
      },
    );
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final response = await widget.repository.createStandaloneLicense(
        clientName: result['client_name']!,
        ownerEmail: result['owner_email']!,
        ownerPassword: result['owner_password']!,
        plan: result['plan']!,
        placeName: result['place_name']!,
      );
      final key = '${response['license_key'] ?? ''}';
      if (mounted) {
        setState(() => _saving = false);
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('تم إصدار الترخيص المحلي')),
            content: SelectableText(key, textDirection: TextDirection.ltr),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: key));
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.copy),
                label: Text(tr('نسخ المفتاح')),
              ),
            ],
          ),
        );
      }
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = tr('تعذر إصدار الترخيص.');
        });
    }
  }

  Future<void> _stateAction(
    PlatformLicenseSummary license,
    String action,
  ) async {
    if (license.isGrandfathered) {
      setState(
        () => _error = tr('ترخيص المالك الدائم لا يمكن تعطيله أو إلغاؤه.'),
      );
      return;
    }
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          tr(
            {
              'activate': 'تشغيل الترخيص؟', // i18n-ignore
              'deactivate': 'تعطيل الترخيص؟', // i18n-ignore
              'revoke': 'إلغاء الترخيص نهائيًا؟', // i18n-ignore
            }[action]!,
          ),
        ),
        content: TextField(
          controller: reasonController,
          decoration: InputDecoration(labelText: tr('السبب (اختياري)')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, reasonController.text.trim()),
            child: Text(tr('تأكيد')),
          ),
        ],
      ),
    );
    reasonController.dispose();
    if (reason == null) return;
    if (action == 'revoke' && !await _confirmRevoke(license.clientName)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.setLicenseState(
        license.id,
        action,
        reason: reason,
      );
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = tr('تعذر تحديث حالة الترخيص.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmRevoke(String name) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('تأكيد الإلغاء النهائي')),
          content: Text(
            trf('إلغاء ترخيص {name} لا يمكن التراجع عنه.', {'name': name}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('رجوع')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('إلغاء الترخيص')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _renew(PlatformLicenseSummary license) async {
    if (license.isTenantBound) {
      setState(
        () => _error = tr(
          'هذا الترخيص مربوط بصيدلية. استخدم شاشة الصيدلية لتجديده.',
        ),
      );
      return;
    }
    String plan = license.plan.isEmpty ? 'standard' : license.plan;
    String days = '365';
    final choice = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(tr('تجديد ترخيص مستقل')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue:
                    const [
                      'free',
                      'trial',
                      'standard',
                      'pro',
                      'lifetime',
                    ].contains(plan)
                    ? plan
                    : 'standard',
                items: const [
                  DropdownMenuItem(value: 'free', child: Text('free')),
                  DropdownMenuItem(value: 'trial', child: Text('trial')),
                  DropdownMenuItem(value: 'standard', child: Text('standard')),
                  DropdownMenuItem(value: 'pro', child: Text('pro')),
                  DropdownMenuItem(value: 'lifetime', child: Text('lifetime')),
                ],
                onChanged: (v) => setDialog(() {
                  if (v != null) plan = v;
                }),
              ),
              if (plan != 'lifetime')
                TextField(
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('عدد أيام التمديد'),
                  ),
                  onChanged: (v) => days = v,
                ),
              if (plan == 'lifetime')
                Text(tr('سيتم إصدار مفتاح بلا تاريخ انتهاء.')),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إلغاء')),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, {'plan': plan, 'days': days}),
              child: Text(tr('متابعة')),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    final extendDays = int.tryParse(choice['days'] ?? '');
    if (choice['plan'] != 'lifetime' &&
        (extendDays == null || extendDays < 1)) {
      setState(() => _error = tr('اكتب عدد أيام صحيحًا.'));
      return;
    }
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('تأكيد التجديد')),
            content: Text(
              trf('سيتم تمديد ترخيص {name}.', {'name': license.clientName}),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(tr('إلغاء')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(tr('تجديد')),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed) return;
    setState(() => _saving = true);
    try {
      final response = await widget.repository.renewStandaloneLicense(
        licenseId: license.id,
        plan: choice['plan'],
        expiresAt: choice['plan'] == 'lifetime' ? '' : null,
        extendDays: choice['plan'] == 'lifetime' ? null : extendDays,
      );
      final key = '${response['license_key'] ?? ''}';
      if (mounted && key.isNotEmpty)
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('مفتاح الترخيص الجديد')),
            content: SelectableText(key, textDirection: TextDirection.ltr),
            actions: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: key));
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.copy),
                label: Text(tr('نسخ')),
              ),
            ],
          ),
        );
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = tr('تعذر تجديد الترخيص.'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('التراخيص')),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving ? null : _create,
        icon: const Icon(Icons.add),
        label: Text(tr('ترخيص مستقل')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_error != null) ErrorBanner(_error!),
                    for (final license in _licenses)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: PharmCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                license.clientName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                '${license.plan} · ${license.effectiveStatus} · ${license.isPermanent ? tr('بلا انتهاء') : license.expiresAt}',
                              ),
                              if (license.isTenantBound)
                                Text(
                                  trf('مربوط بالصيدلية: {tenant}', {
                                    'tenant': license.tenantName,
                                  }),
                                ),
                              Text(
                                '${license.ownerEmail} · ${formatNumber(license.activations)}/${formatNumber(license.maxActivations)} ${tr('أجهزة')}',
                              ),
                              if (license.licenseKey.isNotEmpty)
                                SelectableText(
                                  license.licenseKey,
                                  textDirection: TextDirection.ltr,
                                ),
                              Wrap(
                                spacing: 6,
                                children: [
                                  if (license.status.toLowerCase() != 'active')
                                    TextButton(
                                      onPressed: _saving
                                          ? null
                                          : () => _stateAction(
                                              license,
                                              'activate',
                                            ),
                                      child: Text(tr('تشغيل')),
                                    ),
                                  if (license.status.toLowerCase() == 'active')
                                    TextButton(
                                      onPressed: _saving
                                          ? null
                                          : () => _stateAction(
                                              license,
                                              'deactivate',
                                            ),
                                      child: Text(tr('تعطيل')),
                                    ),
                                  TextButton(
                                    onPressed: _saving
                                        ? null
                                        : () => _renew(license),
                                    child: Text(tr('تجديد')),
                                  ),
                                  if (!license.isGrandfathered)
                                    TextButton(
                                      onPressed: _saving
                                          ? null
                                          : () =>
                                                _stateAction(license, 'revoke'),
                                      child: Text(tr('إلغاء نهائي')),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (_licenses.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(tr('لا توجد تراخيص.')),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    ),
  );
}

class PlatformSettingsScreen extends StatefulWidget {
  const PlatformSettingsScreen({super.key, required this.repository});
  final PlatformOwnerRepository repository;
  @override
  State<PlatformSettingsScreen> createState() => _PlatformSettingsScreenState();
}

class _PlatformSettingsScreenState extends State<PlatformSettingsScreen> {
  static const _textKeys = <String, String>{
    'pharmacy_name': 'اسم المنصة', // i18n-ignore
    'install_owner_email': 'بريد المالك العام', // i18n-ignore
    'phone': 'الهاتف', // i18n-ignore
    'address': 'العنوان', // i18n-ignore
    'currency': 'العملة', // i18n-ignore
    'notify_channel': 'قناة الإشعارات', // i18n-ignore
    'notify_whatsapp_number': 'رقم واتساب الإشعارات', // i18n-ignore
    'integration_sms_provider': 'مزود الرسائل', // i18n-ignore
    'backup_location': 'مكان النسخ الاحتياطي', // i18n-ignore
    'backup_retention_days':
        'مدة الاحتفاظ بالنسخ الاحتياطية بالأيام', // i18n-ignore
  };
  static const _choiceKeys = <String, List<String>>{
    'integration_einvoice_status': ['not_connected', 'configured', 'connected'],
    'integration_payment_status': ['not_connected', 'configured', 'connected'],
    'integration_sms_status': ['not_connected', 'configured', 'connected'],
    'integration_payment_gateway': [
      'none',
      'paymob',
      'fawry',
      'stripe',
      'other',
    ],
  };
  static const _choiceLabels = <String, String>{
    'integration_einvoice_status': 'حالة الفاتورة الإلكترونية', // i18n-ignore
    'integration_payment_status': 'حالة الدفع', // i18n-ignore
    'integration_sms_status': 'حالة الرسائل', // i18n-ignore
    'integration_payment_gateway': 'بوابة الدفع', // i18n-ignore
    'not_connected': 'غير متصل', // i18n-ignore
    'configured': 'تم الإعداد', // i18n-ignore
    'connected': 'متصل', // i18n-ignore
    'none': 'بدون بوابة', // i18n-ignore
    'paymob': 'Paymob',
    'fawry': 'Fawry',
    'stripe': 'Stripe',
    'other': 'أخرى', // i18n-ignore
  };
  final Map<String, TextEditingController> _controllers = {};
  final _apiKeyController = TextEditingController();
  final _webhookController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _backupAuto = false;
  String? _error;
  Map<String, dynamic> _settings = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _apiKeyController.dispose();
    _webhookController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.repository.fetchPlatformSettings();
      if (!mounted) return;
      for (final entry in _textKeys.entries) {
        _controllers.putIfAbsent(entry.key, () => TextEditingController());
        _controllers[entry.key]!.text = '${data[entry.key] ?? ''}';
      }
      for (final entry in _choiceKeys.entries) {
        if (!entry.value.contains('${data[entry.key]}')) {
          data[entry.key] = entry.value.first;
        }
      }
      setState(() {
        _settings = data;
        _backupAuto =
            '${data['backup_auto']}' == '1' || data['backup_auto'] == true;
        _loading = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل إعدادات المنصة.');
        });
    }
  }

  Future<void> _save() async {
    final nextOwner = _controllers['install_owner_email']!.text.trim();
    final oldOwner = '${_settings['install_owner_email'] ?? ''}'.trim();
    if (!RegExp(r'^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$').hasMatch(nextOwner)) {
      setState(() => _error = tr('اكتب بريدًا صالحًا للمالك العام.'));
      return;
    }
    if (nextOwner != oldOwner) {
      final controller = TextEditingController();
      final typed = await showDialog<String>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(tr('تغيير المالك العام')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  trf(
                    'سيتم نقل صلاحية المالك العام إلى {email} وإزالتها من المالك الحالي.',
                    {'email': nextOwner},
                  ),
                ),
                TextField(
                  controller: controller,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: InputDecoration(
                    labelText: tr('اكتب البريد الجديد للتأكيد'),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('رجوع')),
              ),
              FilledButton(
                onPressed: controller.text.trim() == nextOwner
                    ? () => Navigator.pop(context, controller.text.trim())
                    : null,
                child: Text(tr('تأكيد نقل الملكية')),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
      if (typed != nextOwner) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final changes = <String, dynamic>{
        for (final key in _textKeys.keys) key: _controllers[key]!.text.trim(),
        'backup_auto': _backupAuto ? 1 : 0,
        for (final key in _choiceKeys.keys) key: _settings[key],
      };
      if (_apiKeyController.text.isNotEmpty) {
        changes['integration_api_key'] = _apiKeyController.text;
      }
      if (_webhookController.text.isNotEmpty) {
        changes['notify_webhook_url'] = _webhookController.text;
      }
      _settings = await widget.repository.updatePlatformSettings(changes);
      _apiKeyController.clear();
      _webhookController.clear();
      if (mounted)
        setState(() {
          _saving = false;
          _error = null;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = tr('تعذر حفظ الإعدادات.');
        });
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('إعدادات المنصة')),
        actions: [
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_error != null) ErrorBanner(_error!),
                    PharmCard(
                      child: Column(
                        children: [
                          for (final entry in _textKeys.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TextField(
                                controller: _controllers[entry.key],
                                keyboardType: entry.key == 'install_owner_email'
                                    ? TextInputType.emailAddress
                                    : TextInputType.text,
                                textDirection:
                                    entry.key == 'install_owner_email'
                                    ? TextDirection.ltr
                                    : null,
                                decoration: InputDecoration(
                                  labelText: tr(entry.value),
                                  helperText: entry.key == 'install_owner_email'
                                      ? tr('التغيير ينقل صلاحية المالك العام')
                                      : null,
                                ),
                              ),
                            ),
                          for (final entry in _choiceKeys.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: DropdownButtonFormField<String>(
                                initialValue: '${_settings[entry.key]}',
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: tr(_choiceLabels[entry.key]!),
                                ),
                                items: [
                                  for (final value in entry.value)
                                    DropdownMenuItem(
                                      value: value,
                                      child: Text(tr(_choiceLabels[value]!)),
                                    ),
                                ],
                                onChanged: _saving
                                    ? null
                                    : (value) {
                                        if (value != null) {
                                          setState(
                                            () => _settings[entry.key] = value,
                                          );
                                        }
                                      },
                              ),
                            ),
                          SwitchListTile(
                            title: Text(tr('النسخ الاحتياطي التلقائي')),
                            value: _backupAuto,
                            onChanged: _saving
                                ? null
                                : (value) =>
                                      setState(() => _backupAuto = value),
                          ),
                          if (_settings['integration_api_key'] != null)
                            TextField(
                              controller: _apiKeyController,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: tr('مفتاح التكامل'),
                                helperText: tr(
                                  'اتركه فارغًا للإبقاء على القيمة الحالية المقنّعة.',
                                ),
                              ),
                            ),
                          if (_settings['notify_webhook_url'] != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: TextField(
                                controller: _webhookController,
                                keyboardType: TextInputType.url,
                                textDirection: TextDirection.ltr,
                                decoration: InputDecoration(
                                  labelText: tr('Webhook الإشعارات'),
                                  helperText: tr(
                                    'اتركه فارغًا للإبقاء على القيمة الحالية المقنّعة.',
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _saving ? null : _save,
                              icon: const Icon(Icons.save_outlined),
                              label: Text(tr('حفظ إعدادات المنصة')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    ),
  );
}

class PlatformAuditScreen extends StatefulWidget {
  const PlatformAuditScreen({super.key, required this.repository});
  final PlatformOwnerRepository repository;
  @override
  State<PlatformAuditScreen> createState() => _PlatformAuditScreenState();
}

class _PlatformAuditScreenState extends State<PlatformAuditScreen> {
  final _query = TextEditingController();
  final _tenantId = TextEditingController();
  final _action = TextEditingController();
  final _from = TextEditingController();
  final _to = TextEditingController();
  PlatformAuditPage? _page;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  static const _pageSize = 100;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _tenantId.dispose();
    _action.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  int? get _parsedTenantId {
    final value = _tenantId.text.trim();
    return value.isEmpty ? null : int.tryParse(value);
  }

  bool _validDates() {
    final pattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
    return [
      _from.text.trim(),
      _to.text.trim(),
    ].every((value) => value.isEmpty || pattern.hasMatch(value));
  }

  Future<void> _load() async {
    final tenantText = _tenantId.text.trim();
    if ((tenantText.isNotEmpty && _parsedTenantId == null) || !_validDates()) {
      setState(() {
        _loading = false;
        _error = tr('اكتب رقم صيدلية وتاريخًا بصيغة صحيحة.');
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.fetchAudit(
        tenantId: _parsedTenantId,
        action: _action.text,
        from: _from.text,
        to: _to.text,
        query: _query.text,
        limit: _pageSize,
      );
      if (mounted)
        setState(() {
          _page = page;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل سجل التدقيق.');
        });
    }
  }

  Future<void> _loadMore() async {
    final page = _page;
    if (page == null || page.rows.length >= page.total || _loadingMore) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final next = await widget.repository.fetchAudit(
        tenantId: _parsedTenantId,
        action: _action.text,
        from: _from.text,
        to: _to.text,
        query: _query.text,
        limit: _pageSize,
        offset: page.offset + page.rows.length,
      );
      if (mounted)
        setState(() {
          _page = PlatformAuditPage(
            total: next.total,
            limit: next.limit,
            offset: page.offset,
            rows: [...page.rows, ...next.rows],
          );
          _loadingMore = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingMore = false;
          _error = tr('تعذر تحميل المزيد من السجل.');
        });
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('سجل التدقيق')),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && _page == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ErrorBanner(_error!),
                PharmCard(
                  child: Column(
                    children: [
                      TextField(
                        controller: _query,
                        decoration: InputDecoration(labelText: tr('بحث')),
                        onSubmitted: (_) => _load(),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          SizedBox(
                            width: 150,
                            child: TextField(
                              controller: _tenantId,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: tr('رقم الصيدلية'),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 190,
                            child: TextField(
                              controller: _action,
                              decoration: InputDecoration(
                                labelText: tr('الإجراء'),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 165,
                            child: TextField(
                              controller: _from,
                              decoration: InputDecoration(
                                labelText: tr('من تاريخ YYYY-MM-DD'),
                              ),
                              textDirection: TextDirection.ltr,
                            ),
                          ),
                          SizedBox(
                            width: 165,
                            child: TextField(
                              controller: _to,
                              decoration: InputDecoration(
                                labelText: tr('إلى تاريخ YYYY-MM-DD'),
                              ),
                              textDirection: TextDirection.ltr,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.search),
                          label: Text(tr('تطبيق الفلاتر')),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_page != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      trf('إجمالي النتائج: {count}', {
                        'count': formatNumber(_page!.total),
                      }),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                for (final record
                    in _page?.rows ?? const <PlatformAuditRecord>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PharmCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            record.action.isEmpty
                                ? tr('إجراء غير محدد')
                                : record.action,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${record.createdAt} · ${record.tenantName} · ${record.userName}',
                          ),
                          if (record.entity.isNotEmpty ||
                              record.entityId.isNotEmpty)
                            Text('${record.entity} ${record.entityId}'),
                          if (record.branchId > 0)
                            Text(
                              trf('الفرع: {id}', {
                                'id': formatNumber(record.branchId),
                              }),
                            ),
                          if (record.details.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: SelectableText(record.details),
                            ),
                          if (record.ip.isNotEmpty)
                            Text(
                              '${tr('عنوان IP')}: ${record.ip}',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                fontSize: 11,
                                color: PharmColors.mutedOf(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                if (!_loading && (_page?.rows.isEmpty ?? true))
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('لا توجد حركات مطابقة.')),
                    ),
                  ),
                if ((_page?.rows.length ?? 0) < (_page?.total ?? 0))
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: OutlinedButton(
                        onPressed: _loadingMore ? null : _loadMore,
                        child: Text(
                          _loadingMore
                              ? tr('جارٍ التحميل…')
                              : tr('تحميل المزيد'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    ),
  );
}

class PlatformSupportScreen extends StatefulWidget {
  const PlatformSupportScreen({super.key, required this.repository});
  final PlatformOwnerRepository repository;
  @override
  State<PlatformSupportScreen> createState() => _PlatformSupportScreenState();
}

class _PlatformSupportScreenState extends State<PlatformSupportScreen> {
  final _query = TextEditingController();
  final _tenantId = TextEditingController();
  String _status = 'all';
  PlatformSupportPage? _page;
  bool _loading = true;
  bool _saving = false;
  bool _loadingMore = false;
  String? _error;
  static const _statuses = ['all', 'new', 'resolved', 'closed'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _tenantId.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rawTenant = _tenantId.text.trim();
    if (rawTenant.isNotEmpty && int.tryParse(rawTenant) == null) {
      setState(() {
        _loading = false;
        _error = tr('رقم الصيدلية لازم يكون رقمًا.');
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.repository.fetchSupport(
        tenantId: rawTenant.isEmpty ? null : int.parse(rawTenant),
        status: _status,
        query: _query.text,
        limit: 100,
      );
      if (mounted)
        setState(() {
          _page = page;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل رسائل الدعم.');
        });
    }
  }

  Future<void> _loadMore() async {
    final page = _page;
    if (page == null || page.rows.length >= page.total || _loadingMore) return;
    final rawTenant = _tenantId.text.trim();
    if (rawTenant.isNotEmpty && int.tryParse(rawTenant) == null) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final next = await widget.repository.fetchSupport(
        tenantId: rawTenant.isEmpty ? null : int.parse(rawTenant),
        status: _status,
        query: _query.text,
        limit: 100,
        offset: page.offset + page.rows.length,
      );
      if (mounted)
        setState(() {
          _page = PlatformSupportPage(
            total: next.total,
            limit: next.limit,
            offset: page.offset,
            stats: next.stats,
            rows: [...page.rows, ...next.rows],
          );
          _loadingMore = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingMore = false;
          _error = tr('تعذر تحميل المزيد من رسائل الدعم.');
        });
    }
  }

  Future<void> _editCase(PlatformSupportCase item) async {
    final result = await showDialog<({String status, String reply})>(
      context: context,
      builder: (_) => _PlatformSupportReplyDialog(item: item),
    );
    if (result == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.updateSupportCase(
        item.id,
        status: result.status,
        reply: result.reply,
      );
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = tr('تعذر حفظ الرد.');
        });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: I18n.direction,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('الدعم')),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && _page == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) ErrorBanner(_error!),
                if (_page != null)
                  PharmCard(
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        _supportCount(
                          context,
                          tr('جديدة'),
                          _page!.stats.newCount,
                        ),
                        _supportCount(
                          context,
                          tr('تم الحل'),
                          _page!.stats.resolved,
                        ),
                        _supportCount(
                          context,
                          tr('مغلقة'),
                          _page!.stats.closed,
                        ),
                        _supportCount(context, tr('الإجمالي'), _page!.total),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                PharmCard(
                  child: Column(
                    children: [
                      TextField(
                        controller: _query,
                        decoration: InputDecoration(labelText: tr('بحث')),
                        onSubmitted: (_) => _load(),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          SizedBox(
                            width: 160,
                            child: TextField(
                              controller: _tenantId,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: tr('رقم الصيدلية'),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 220,
                            child: DropdownButtonFormField<String>(
                              initialValue: _status,
                              decoration: InputDecoration(
                                labelText: tr('الحالة'),
                              ),
                              items: [
                                for (final value in _statuses)
                                  DropdownMenuItem(
                                    value: value,
                                    child: Text(tr(_supportStatusLabel(value))),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null)
                                  setState(() => _status = value);
                              },
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.search),
                            label: Text(tr('تطبيق الفلاتر')),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                for (final item in _page?.rows ?? const <PlatformSupportCase>[])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PharmCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.code.isEmpty ? '${item.id}' : item.code,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(tr(_supportStatusLabel(item.status))),
                            ],
                          ),
                          Text(
                            trf('الصيدلية: {name}', {'name': item.tenantName}),
                          ),
                          Text(trf('الاسم: {name}', {'name': item.name})),
                          if (item.phone.isNotEmpty)
                            Text(item.phone, textDirection: TextDirection.ltr),
                          if (item.type.isNotEmpty)
                            Text(trf('النوع: {type}', {'type': item.type})),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: SelectableText(item.message),
                          ),
                          if (item.reply.isNotEmpty)
                            Text(
                              trf('الرد الحالي: {reply}', {
                                'reply': item.reply,
                              }),
                            ),
                          Text(
                            item.createdAt,
                            style: TextStyle(
                              fontSize: 11,
                              color: PharmColors.mutedOf(context),
                            ),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: OutlinedButton.icon(
                              onPressed: _saving ? null : () => _editCase(item),
                              icon: const Icon(Icons.reply),
                              label: Text(tr('رد وتحديث الحالة')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!_loading && (_page?.rows.isEmpty ?? true))
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(tr('لا توجد رسائل دعم مطابقة.')),
                    ),
                  ),
                if ((_page?.rows.length ?? 0) < (_page?.total ?? 0))
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: OutlinedButton(
                        onPressed: _loadingMore ? null : _loadMore,
                        child: Text(
                          _loadingMore
                              ? tr('جارٍ التحميل…')
                              : tr('تحميل المزيد'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    ),
  );

  Widget _supportCount(BuildContext context, String label, int value) =>
      Chip(label: Text('$label: ${formatNumber(value)}'));
}

class _PlatformSupportReplyDialog extends StatefulWidget {
  const _PlatformSupportReplyDialog({required this.item});
  final PlatformSupportCase item;
  @override
  State<_PlatformSupportReplyDialog> createState() =>
      _PlatformSupportReplyDialogState();
}

class _PlatformSupportReplyDialogState
    extends State<_PlatformSupportReplyDialog> {
  late final TextEditingController _reply = TextEditingController(
    text: widget.item.reply,
  );
  late String _status =
      const {'new', 'resolved', 'closed'}.contains(widget.item.status)
      ? widget.item.status
      : 'new';

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return AlertDialog(
      title: Text(
        trf('رد على الرسالة {code}', {
          'code': item.code.isEmpty ? '${item.id}' : item.code,
        }),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.message),
            if (item.reply.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(trf('الرد الحالي: {reply}', {'reply': item.reply})),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _reply,
              minLines: 3,
              maxLines: 7,
              decoration: InputDecoration(labelText: tr('الرد')),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: InputDecoration(labelText: tr('الحالة')),
              items: [
                for (final value in const ['new', 'resolved', 'closed'])
                  DropdownMenuItem(
                    value: value,
                    child: Text(tr(_supportStatusLabel(value))),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _status = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('إلغاء')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            status: _status,
            reply: _reply.text.trim(),
          )),
          child: Text(tr('حفظ الرد')),
        ),
      ],
    );
  }
}

String _supportStatusLabel(String value) => switch (value) {
  'new' => 'جديدة', // i18n-ignore
  'resolved' => 'تم الحل', // i18n-ignore
  'closed' => 'مغلقة', // i18n-ignore
  _ => 'الكل', // i18n-ignore
};
