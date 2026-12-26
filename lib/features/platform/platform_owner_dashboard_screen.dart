import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_prefs.dart';
import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/account_repository.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/platform_owner_repository.dart';
import 'platform_owner_management_screens.dart';
import '../../features/settings/my_account_screen.dart';
import '../../widgets/common.dart';

class PlatformOwnerDashboardScreen extends StatefulWidget {
  const PlatformOwnerDashboardScreen({
    super.key,
    required this.user,
    required this.api,
    required this.prefs,
    required this.onLogout,
    this.onProfileUpdated,
    this.repository,
    this.accountRepository,
  });

  final SessionUser user;
  final ApiClient api;
  final AppPrefs prefs;
  final Future<void> Function() onLogout;
  final ValueChanged<AccountProfile>? onProfileUpdated;
  final PlatformOwnerRepository? repository;
  final AccountRepository? accountRepository;

  @override
  State<PlatformOwnerDashboardScreen> createState() =>
      _PlatformOwnerDashboardScreenState();
}

class _PlatformOwnerDashboardScreenState
    extends State<PlatformOwnerDashboardScreen> {
  late final PlatformOwnerRepository _repo =
      widget.repository ?? PlatformOwnerRepository(widget.api);
  late final AccountRepository _accountRepo =
      widget.accountRepository ?? AccountRepository(widget.api);
  final _search = TextEditingController();
  PlatformOwnerSnapshot? _snapshot;
  List<PlatformPlanOption> _plans = const [];
  bool _loading = true;
  bool _waitingForApi = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _loadPlanNames();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadPlanNames() async {
    try {
      final plans = await _repo.fetchPlans();
      if (mounted) setState(() => _plans = plans);
    } catch (_) {
      // The tenant summary remains usable if the optional plan catalogue is offline.
    }
  }

  Future<void> _createTenant() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            CreatePlatformTenantScreen(repository: _repo, serverPlans: _plans),
      ),
    );
    if (created == true && mounted) await _load();
  }

  Future<void> _openLicenses() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlatformLicensesScreen(repository: _repo),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openAudit() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlatformAuditScreen(repository: _repo),
      ),
    );
  }

  Future<void> _openSupport() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlatformSupportScreen(repository: _repo),
      ),
    );
  }

  Future<void> _openPlatformSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlatformSettingsScreen(repository: _repo),
      ),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _waitingForApi = false;
    });
    try {
      final data = await _repo.fetchSummary();
      if (!mounted) return;
      setState(() {
        _snapshot = data;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _waitingForApi =
            e.status == 404 ||
            e.status == 501 ||
            e.code == 'owner_summary_not_ready';
        _error = _waitingForApi
            ? null
            : e.status == 403
            ? tr('لوحة إدارة الصيدليات متاحة للمالك العام فقط.')
            : e.message;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = tr('تعذر تحميل لوحة المالك. حاول مرة أخرى.');
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: widget.prefs.direction,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('لوحة تحكم المنصة')),
              Text(
                widget.user.name,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: tr('حسابي'),
              onPressed: () => _openAccount(context),
              icon: const Icon(Icons.account_circle_outlined),
            ),
            IconButton(
              tooltip: tr('تحديث'),
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
            IconButton(
              tooltip: tr('تسجيل الخروج'),
              onPressed: widget.onLogout,
              icon: const Icon(Icons.logout_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: _loading && _snapshot == null
              ? const Center(child: CircularProgressIndicator())
              : _waitingForApi
              ? _waitingView()
              : _error != null
              ? _errorView(_error!)
              : _snapshot == null
              ? _errorView(tr('مفيش بيانات لعرضها.'))
              : _dashboard(context, _snapshot!),
        ),
      ),
    );
  }

  Widget _dashboard(BuildContext context, PlatformOwnerSnapshot snapshot) {
    final query = _search.text.trim().toLowerCase();
    final rows = snapshot.tenants.where((tenant) {
      if (query.isEmpty) return true;
      return tenant.name.toLowerCase().contains(query) ||
          tenant.slug.toLowerCase().contains(query) ||
          tenant.ownerEmail.toLowerCase().contains(query);
    }).toList();
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 850;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _sectionHeader(
              context,
              tr('حالة الاشتراكات'),
              tr('ملخص الصيدليات المسجلة على المنصة'),
            ),
            const SizedBox(height: 12),
            _statsGrid(context, snapshot.stats, wide: wide),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('الصيدليات'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  trf('{count} صيدلية', {'count': formatNumber(rows.length)}),
                  style: TextStyle(
                    color: PharmColors.mutedOf(context),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 8),
                if (wide)
                  FilledButton.icon(
                    onPressed: _createTenant,
                    icon: const Icon(Icons.add_business_outlined),
                    label: Text(tr('إنشاء صيدلية')),
                  )
                else
                  IconButton.filledTonal(
                    tooltip: tr('إنشاء صيدلية'),
                    onPressed: _createTenant,
                    icon: const Icon(Icons.add_business_outlined),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: _openLicenses,
                  icon: const Icon(Icons.vpn_key_outlined),
                  label: Text(tr('التراخيص')),
                ),
                OutlinedButton.icon(
                  onPressed: _openPlatformSettings,
                  icon: const Icon(Icons.settings_outlined),
                  label: Text(tr('إعدادات المنصة')),
                ),
                OutlinedButton.icon(
                  onPressed: _openAudit,
                  icon: const Icon(Icons.history_rounded),
                  label: Text(tr('سجل التدقيق')),
                ),
                OutlinedButton.icon(
                  onPressed: _openSupport,
                  icon: const Icon(Icons.support_agent_outlined),
                  label: Text(tr('الدعم')),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: tr('ابحث باسم الصيدلية أو الكود أو البريد'),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: tr('مسح البحث'),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            if (rows.isEmpty)
              PharmCard(
                padding: const EdgeInsets.all(18),
                child: Text(
                  query.isEmpty
                      ? tr('مفيش صيدليات مسجلة.')
                      : tr('مفيش نتيجة للبحث ده.'),
                ),
              )
            else if (wide)
              _desktopTenantTable(context, rows)
            else
              ...rows.map(
                (tenant) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _mobileTenantCard(context, tenant),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _sectionHeader(BuildContext context, String title, String subtitle) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
          ),
        ],
      );

  Widget _statsGrid(
    BuildContext context,
    PlatformTenantStats stats, {
    required bool wide,
  }) {
    final entries = <({String label, int value, IconData icon, Color color})>[
      (
        label: tr('الإجمالي'),
        value: stats.total,
        icon: Icons.storefront_outlined,
        color: PharmColors.primaryOf(context),
      ),
      (
        label: tr('نشطة'),
        value: stats.active,
        icon: Icons.check_circle_outline_rounded,
        color: PharmColors.primaryOf(context),
      ),
      (
        label: tr('قربت تنتهي'),
        value: stats.expiringSoon,
        icon: Icons.schedule_rounded,
        color: PharmColors.warnOf(context),
      ),
      (
        label: tr('منتهية'),
        value: stats.expired,
        icon: Icons.event_busy_outlined,
        color: PharmColors.dangerOf(context),
      ),
      (
        label: tr('بانتظار التفعيل'),
        value: stats.pendingActivation,
        icon: Icons.hourglass_top_rounded,
        color: PharmColors.warnOf(context),
      ),
      (
        label: tr('موقوفة'),
        value: stats.disabled,
        icon: Icons.pause_circle_outline_rounded,
        color: PharmColors.muted,
      ),
    ];
    final columns = wide ? 6 : 2;
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = 9.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in entries)
              SizedBox(
                width: width,
                child: PharmCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Icon(item.icon, size: 19, color: item.color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                color: PharmColors.mutedOf(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              formatNumber(item.value),
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _mobileTenantCard(
    BuildContext context,
    PlatformTenantSummary tenant,
  ) => PharmCard(
    padding: EdgeInsets.zero,
    onTap: () => _openTenant(tenant),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tenant.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              _statusChip(context, tenant),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            tenant.slug,
            style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
          ),
          const Divider(height: 18),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _compactInfo(
                context,
                Icons.card_membership_outlined,
                tr('الباقة'),
                _planName(tenant.plan),
              ),
              _compactInfo(
                context,
                Icons.event_outlined,
                tr('الانتهاء'),
                _expiryText(tenant),
              ),
              _compactInfo(
                context,
                Icons.people_outline_rounded,
                tr('المستخدمون'),
                formatNumber(tenant.usersCount),
              ),
              _compactInfo(
                context,
                Icons.devices_outlined,
                tr('الأجهزة'),
                formatNumber(tenant.devicesCount),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _desktopTenantTable(
    BuildContext context,
    List<PlatformTenantSummary> rows,
  ) => PharmCard(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 28,
        headingRowHeight: 44,
        dataRowMinHeight: 54,
        dataRowMaxHeight: 66,
        columns: [
          DataColumn(label: Text(tr('الصيدلية'))),
          DataColumn(label: Text(tr('الحالة'))),
          DataColumn(label: Text(tr('الباقة'))),
          DataColumn(label: Text(tr('تاريخ الانتهاء'))),
          DataColumn(label: Text(tr('المستخدمون'))),
          DataColumn(label: Text(tr('الأجهزة'))),
        ],
        rows: [
          for (final tenant in rows)
            DataRow(
              onSelectChanged: (_) => _openTenant(tenant),
              cells: [
                DataCell(
                  SizedBox(
                    width: 210,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tenant.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          tenant.slug,
                          style: TextStyle(
                            fontSize: 11,
                            color: PharmColors.mutedOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                DataCell(_statusChip(context, tenant)),
                DataCell(Text(_planName(tenant.plan))),
                DataCell(Text(_expiryText(tenant))),
                DataCell(Text(formatNumber(tenant.usersCount))),
                DataCell(Text(formatNumber(tenant.devicesCount))),
              ],
            ),
        ],
      ),
    ),
  );

  Widget _compactInfo(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: PharmColors.mutedOf(context)),
      const SizedBox(width: 4),
      Text(
        '$label: ',
        style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
      ),
      Text(
        value,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    ],
  );

  Widget _statusChip(BuildContext context, PlatformTenantSummary tenant) {
    final status = _statusText(tenant);
    final disabled = tenant.isDisabled;
    final danger =
        tenant.pendingDelete ||
        tenant.effectiveStatus.toLowerCase() == 'expired' ||
        (tenant.daysLeft != null && tenant.daysLeft! < 0);
    final color = disabled || danger
        ? PharmColors.dangerOf(context)
        : (tenant.daysLeft != null && tenant.daysLeft! <= 7
              ? PharmColors.warnOf(context)
              : PharmColors.primaryOf(context));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _statusText(PlatformTenantSummary tenant) {
    final status = tenant.effectiveStatus.toLowerCase();
    if (tenant.pendingDelete) return tr('حذف مجدول');
    if (tenant.isDisabled) return tr('موقوفة');
    if (status == 'expired' || tenant.daysLeft != null && tenant.daysLeft! < 0)
      return tr('منتهية');
    if (status == 'pending_activation' ||
        status == 'pending' ||
        status == 'awaiting_activation')
      return tr('بانتظار التفعيل');
    if (tenant.daysLeft != null && tenant.daysLeft! <= 7)
      return trf('قربت تنتهي · {days} يوم', {
        'days': formatNumber(tenant.daysLeft!),
      });
    if (status == 'active') return tr('نشطة');
    return tenant.effectiveStatus.isEmpty
        ? tr('غير محددة')
        : tenant.effectiveStatus;
  }

  String _planName(String planId) {
    for (final plan in _plans) {
      if (plan.id == planId) return plan.name;
    }
    return planId.isEmpty ? tr('غير محددة') : planId;
  }

  String _expiryText(PlatformTenantSummary tenant) {
    if (tenant.neverExpires) return tr('بلا انتهاء');
    if (tenant.expiresAt.length >= 10) return tenant.expiresAt.substring(0, 10);
    return tenant.expiresAt.isEmpty ? tr('غير محدد') : tenant.expiresAt;
  }

  Widget _waitingView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: PharmCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.pending_actions_rounded,
                size: 38,
                color: PharmColors.warnOf(context),
              ),
              const SizedBox(height: 12),
              Text(
                tr('لوحة المالك لسه تحت الإعداد'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                tr(
                  'الخادم لسه ما جهزش ملخص الصيدليات. جرّب التحديث بعد ما يكتمل إعداد الـAPI.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: PharmColors.mutedOf(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('تحقق مرة أخرى')),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _errorView(String error) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: PharmCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 38,
                color: PharmColors.warnOf(context),
              ),
              const SizedBox(height: 12),
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: PharmColors.inkOf(context),
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(tr('حاول تاني')),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _openAccount(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MyAccountScreen(
          repository: _accountRepo,
          initialUser: widget.user,
          onProfileUpdated: widget.onProfileUpdated,
        ),
      ),
    );
  }

  Future<void> _openTenant(PlatformTenantSummary tenant) async {
    final deleted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _TenantDetailScreen(
          tenant: tenant,
          repository: _repo,
          plans: _plans,
        ),
      ),
    );
    if (!mounted) return;
    await _load();
    if (deleted == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr('تم حذف الصيدلية نهائيًا.'))));
    }
  }
}

class _TenantDetailScreen extends StatefulWidget {
  const _TenantDetailScreen({
    required this.tenant,
    required this.repository,
    required this.plans,
  });

  final PlatformTenantSummary tenant;
  final PlatformOwnerRepository repository;
  final List<PlatformPlanOption> plans;

  @override
  State<_TenantDetailScreen> createState() => _TenantDetailScreenState();
}

class _TenantDetailScreenState extends State<_TenantDetailScreen> {
  bool _busy = false;
  bool _pendingDelete = false;
  bool _loadingDetail = true;
  bool _waitingForDetailApi = false;
  String _deleteScheduledAt = '';
  Map<String, dynamic>? _fullTenant;
  String? _detailError;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _pendingDelete = widget.tenant.pendingDelete;
    _deleteScheduledAt = widget.tenant.deleteScheduledAt;
    _loadTenantDetails();
  }

  Future<void> _loadTenantDetails() async {
    setState(() {
      _loadingDetail = true;
      _detailError = null;
      _waitingForDetailApi = false;
    });
    try {
      final details = await widget.repository.fetchTenantDetails(
        widget.tenant.id,
      );
      if (mounted)
        setState(() {
          _fullTenant = details;
          _loadingDetail = false;
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _loadingDetail = false;
          _waitingForDetailApi = error.status == 404 || error.status == 501;
          _detailError = _waitingForDetailApi ? null : error.message;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loadingDetail = false;
          _detailError = tr('تعذر تحميل بيانات الصيدلية.');
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tenant = widget.tenant;
    return Directionality(
      textDirection: I18n.direction,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            tenant.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tenant.name,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    tenant.slug,
                    style: TextStyle(
                      color: PharmColors.mutedOf(context),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 18,
                    runSpacing: 12,
                    children: [
                      _detailItem(tr('الحالة'), _statusText(tenant)),
                      _detailItem(tr('الباقة'), _planName(tenant.plan)),
                      _detailItem(
                        tr('تاريخ الانتهاء'),
                        tenant.neverExpires
                            ? tr('بلا انتهاء')
                            : _date(tenant.expiresAt),
                      ),
                      _detailItem(
                        tr('المستخدمون'),
                        formatNumber(tenant.usersCount),
                      ),
                      _detailItem(
                        tr('الأجهزة'),
                        formatNumber(tenant.devicesCount),
                      ),
                      if (tenant.ownerEmail.isNotEmpty)
                        _detailItem(tr('بريد المالك'), tenant.ownerEmail),
                      if (tenant.disableReason.isNotEmpty)
                        _detailItem(tr('سبب الإيقاف'), tenant.disableReason),
                      if (_pendingDelete)
                        _detailItem(
                          tr('الحذف المجدول'),
                          _deleteScheduledAt.isEmpty
                              ? tr('مجدول')
                              : _date(_deleteScheduledAt),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _tenantDataCard(context),
            if (tenant.devices.isNotEmpty) ...[
              const SizedBox(height: 12),
              PharmCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('الأجهزة'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final device in tenant.devices)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.devices_outlined),
                        title: Text(
                          device.deviceName.isEmpty
                              ? device.installId
                              : device.deviceName,
                        ),
                        subtitle: Text(
                          [
                            device.userEmail,
                            if (device.lastSeenAt.isNotEmpty) device.lastSeenAt,
                          ].where((v) => v.isNotEmpty).join(' · '),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (_notice != null) ...[
              const SizedBox(height: 10),
              _noticeBox(context, _notice!),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              ErrorBanner(_error!),
            ],
            const SizedBox(height: 14),
            Text(
              tr('إجراءات الاشتراك'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _busy ? null : _renew,
              icon: const Icon(Icons.key_rounded),
              label: Text(tr('تجديد / إصدار مفتاح')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy || tenant.id == 1 ? null : _choosePlan,
              icon: const Icon(Icons.swap_horiz_rounded),
              label: Text(tr('تغيير الباقة')),
            ),
            const SizedBox(height: 8),
            if (tenant.isDisabled)
              OutlinedButton.icon(
                onPressed: _busy ? null : _activate,
                icon: const Icon(Icons.play_circle_outline_rounded),
                label: Text(tr('تشغيل الصيدلية')),
              )
            else
              OutlinedButton.icon(
                onPressed: _busy ? null : _suspend,
                icon: const Icon(Icons.pause_circle_outline_rounded),
                label: Text(tr('إيقاف الصيدلية')),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _openTenantUsers,
              icon: const Icon(Icons.people_alt_outlined),
              label: Text(tr('حسابات الصيدلية')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _openTenantDevices,
              icon: const Icon(Icons.devices_outlined),
              label: Text(tr('أجهزة الصيدلية')),
            ),
            const SizedBox(height: 14),
            Text(
              tr('حذف الصيدلية'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (tenant.id == 1)
              Text(
                tr('لا يمكن جدولة أو تنفيذ حذف الصيدلية الرئيسية.'),
                style: TextStyle(color: PharmColors.mutedOf(context)),
              )
            else if (_pendingDelete)
              OutlinedButton.icon(
                onPressed: _busy ? null : _cancelDelete,
                icon: const Icon(Icons.undo_rounded),
                label: Text(tr('إلغاء الحذف المجدول')),
              )
            else
              OutlinedButton.icon(
                onPressed: _busy ? null : _scheduleDelete,
                icon: const Icon(Icons.event_busy_outlined),
                label: Text(tr('جدولة الحذف')),
              ),
            if (tenant.id != 1) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _purge,
                icon: const Icon(Icons.delete_forever_outlined),
                label: Text(tr('حذف نهائي')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: PharmColors.dangerOf(context),
                ),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 14),
              const Center(child: CircularProgressIndicator()),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tenantDataCard(BuildContext context) {
    if (_loadingDetail) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_waitingForDetailApi) {
      return PharmCard(
        child: Text(
          tr(
            'تفاصيل المفتاح وروابط الدخول والتنزيل ستظهر بعد نشر واجهة بيانات الصيدلية.',
          ),
          style: TextStyle(color: PharmColors.mutedOf(context)),
        ),
      );
    }
    if (_detailError != null) return ErrorBanner(_detailError!);
    final data = _fullTenant;
    if (data == null) return const SizedBox.shrink();
    final rawPrice = data['license_price'] ?? data['price'];
    final price = rawPrice is num
        ? formatNumber(rawPrice)
        : _detailString(rawPrice);
    final days = data['days_left'];
    final daysLabel = days == null
        ? (widget.tenant.neverExpires ? tr('بلا انتهاء') : '')
        : formatNumber(days is num ? days : int.tryParse('$days') ?? 0);
    final key = _detailString(data['license_key']);
    final entries = <({String label, String value})>[
      (label: tr('كود الصيدلية'), value: _detailString(data['code'])),
      (
        label: tr('بادئة الباركود'),
        value: _detailString(data['barcode_prefix']),
      ),
      (label: tr('السعر'), value: price),
      (label: tr('الأيام المتبقية'), value: daysLabel),
      (label: tr('رابط الدخول'), value: _detailString(data['login_url'])),
      (label: tr('تنزيل أندرويد'), value: _detailString(data['app_android'])),
      (label: tr('تنزيل ويندوز'), value: _detailString(data['app_windows'])),
    ].where((entry) => entry.value.trim().isNotEmpty).toList();
    return PharmCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('بيانات الصيدلية'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final entry in entries)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                entry.label,
                style: TextStyle(
                  fontSize: 11,
                  color: PharmColors.mutedOf(context),
                ),
              ),
              subtitle: SelectableText(
                entry.value,
                textDirection: TextDirection.ltr,
              ),
            ),
          if (key.isNotEmpty) ...[
            const Divider(),
            Text(
              tr('مفتاح التفعيل'),
              style: TextStyle(
                fontSize: 11,
                color: PharmColors.mutedOf(context),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    key,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: tr('نسخ المفتاح'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: key));
                    if (context.mounted)
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(tr('تم نسخ مفتاح التفعيل.'))),
                      );
                  },
                  icon: const Icon(Icons.copy_rounded),
                ),
              ],
            ),
          ],
          if (key.isEmpty)
            Text(
              tr('مفتاح التفعيل غير متاح في رد الخادم.'),
              style: TextStyle(
                color: PharmColors.mutedOf(context),
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }

  String _detailString(Object? value) => value == null ? '' : value.toString();

  Widget _detailItem(String label, String value) => SizedBox(
    width: 210,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );

  String _date(String value) =>
      value.length >= 10 ? value.substring(0, 10) : value;
  String _planName(String id) =>
      widget.plans.where((p) => p.id == id).map((p) => p.name).firstOrNull ??
      id;

  String _statusText(PlatformTenantSummary tenant) {
    if (tenant.isDisabled) return tr('موقوفة');
    final status = tenant.effectiveStatus.toLowerCase();
    if (status == 'expired' || tenant.daysLeft != null && tenant.daysLeft! < 0)
      return tr('منتهية');
    if (status == 'pending_activation' ||
        status == 'pending' ||
        status == 'awaiting_activation')
      return tr('بانتظار التفعيل');
    if (tenant.daysLeft != null && tenant.daysLeft! <= 7)
      return tr('قربت تنتهي');
    if (status == 'active') return tr('نشطة');
    return tenant.effectiveStatus;
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('إلغاء')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr('تأكيد')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _openTenantUsers() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TenantUsersScreen(
          repository: widget.repository,
          tenant: widget.tenant,
        ),
      ),
    );
  }

  Future<void> _openTenantDevices() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TenantDevicesScreen(
          repository: widget.repository,
          tenant: widget.tenant,
        ),
      ),
    );
  }

  /// تأكيد الحذف النهائي بباسورد المالك — السيرفر هو اللي بيتحقق منه.
  Future<String?> _askOwnerPassword() async {
    final controller = TextEditingController();
    var obscure = true;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('التأكيد الأخير للحذف النهائي')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('الحذف نهائي ولا يمكن التراجع عنه. اكتب باسورد حساب المالك للتأكيد.'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                obscureText: obscure,
                autofocus: true,
                onChanged: (_) => setDialogState(() {}),
                decoration: InputDecoration(
                  labelText: tr('باسورد المالك'),
                  suffixIcon: IconButton(
                    tooltip: obscure ? tr('إظهار') : tr('إخفاء'),
                    icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setDialogState(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إلغاء')),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text),
              style: FilledButton.styleFrom(
                backgroundColor: PharmColors.dangerOf(context),
              ),
              child: Text(tr('حذف نهائي')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return (result ?? '').trim().isEmpty ? null : result!.trim();
  }

  Future<void> _scheduleDelete() async {
    if (!await _confirm(
      tr('جدولة حذف الصيدلية؟'),
      trf(
        'سيتم تعطيل {name} وإلغاء تفعيل أجهزتها وتراخيصها فورًا، ثم حذفها نهائيًا بعد ٢٤ ساعة. تقدر تلغي الجدولة خلال المهلة.',
        {'name': widget.tenant.name},
      ),
    ))
      return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await widget.repository.scheduleTenantDelete(
        widget.tenant.id,
        widget.tenant.slug,
      );
      if (mounted)
        setState(() {
          _busy = false;
          _pendingDelete = true;
          _deleteScheduledAt = '${response['delete_scheduled_at'] ?? ''}';
          _notice = tr('تمت جدولة الحذف.');
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(error);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر جدولة الحذف.');
        });
    }
  }

  Future<void> _cancelDelete() async {
    if (!await _confirm(
      tr('إلغاء الحذف المجدول؟'),
      tr('ستبقى الصيدلية متاحة حسب حالة اشتراكها.'),
    ))
      return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.cancelTenantDelete(widget.tenant.id);
      if (mounted)
        setState(() {
          _busy = false;
          _pendingDelete = false;
          _deleteScheduledAt = '';
          _notice = tr('تم إلغاء الحذف المجدول.');
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(error);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر إلغاء الحذف.');
        });
    }
  }

  Future<void> _purge() async {
    final tenant = widget.tenant;
    if (tenant.id == 1) return;
    if (!await _confirm(
      tr('حذف نهائي غير قابل للتراجع'),
      trf('سيتم حذف بيانات {name} نهائيًا. تابع للتأكيد الثاني.', {
        'name': tenant.name,
      }),
    ))
      return;
    final password = await _askOwnerPassword();
    if (password == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.purgeTenant(tenant.id, password);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = tr('تم حذف الصيدلية نهائيًا.');
      });
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(error);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر حذف الصيدلية نهائيًا.');
        });
    }
  }

  Future<void> _renew() async {
    final selection = await showOwnerPlanSelectionDialog(
      context: context,
      serverPlans: widget.plans,
      initialPlan: widget.tenant.plan,
    );
    if (selection == null || !mounted) return;
    final planLabel = tr(ownerPlanLabels[selection.plan] ?? selection.plan);
    final confirmed = await _confirm(
      tr('تأكيد التجديد وإصدار المفتاح'),
      trf(
        'هيتجدد اشتراك {name} بباقة {plan}. إضافات الفروع: {branches}، إضافات الأجهزة: {devices}.',
        {
          'name': widget.tenant.name,
          'plan': planLabel,
          'branches': formatNumber(selection.addonBranches),
          'devices': formatNumber(selection.addonDevices),
        },
      ),
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final response = await widget.repository.renewTenant(
        widget.tenant.id,
        plan: selection.plan,
        addonBranches: selection.addonBranches,
        addonDevices: selection.addonDevices,
      );
      final key = '${response['license_key'] ?? ''}'.trim();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = key.isEmpty
            ? tr('تم التجديد، لكن الخادم لم يرجّع المفتاح.')
            : tr('تم التجديد وإصدار المفتاح.');
      });
      if (key.isNotEmpty) await _showLicenseKey(key);
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(error);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر إصدار المفتاح. حاول مرة أخرى.');
        });
    }
  }

  Future<void> _showLicenseKey(String key) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('مفتاح الصيدلية')),
        content: SelectableText(key, textDirection: TextDirection.ltr),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: key));
              if (context.mounted) Navigator.pop(context);
            },
            icon: const Icon(Icons.copy_rounded),
            label: Text(tr('نسخ وإغلاق')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إغلاق')),
          ),
        ],
      ),
    );
  }

  Future<void> _choosePlan() async {
    if (widget.tenant.id == 1) {
      setState(() => _error = tr('لا يمكن تغيير باقة الصيدلية الرئيسية.'));
      return;
    }
    final selection = await showOwnerPlanSelectionDialog(
      context: context,
      serverPlans: widget.plans,
      initialPlan: widget.tenant.plan,
    );
    if (selection == null || !mounted) return;
    final planLabel = tr(ownerPlanLabels[selection.plan] ?? selection.plan);
    if (!await _confirm(
      tr('تأكيد تغيير الباقة'),
      trf(
        'هيتغير الاشتراك إلى {plan}. هيتفعل الحساب. إضافات الفروع: {branches}، إضافات الأجهزة: {devices}.',
        {
          'plan': planLabel,
          'branches': formatNumber(selection.addonBranches),
          'devices': formatNumber(selection.addonDevices),
        },
      ),
    ))
      return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.changePlan(
        widget.tenant.id,
        selection.plan,
        addonBranches: selection.addonBranches,
        addonDevices: selection.addonDevices,
      );
      if (mounted)
        setState(() {
          _busy = false;
          _notice = tr(
            'تم تغيير الباقة. حدّث لوحة المالك لمراجعة الحالة الجديدة.',
          );
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(error);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر تغيير الباقة. حاول مرة أخرى.');
        });
    }
  }

  Future<void> _suspend() async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('إيقاف الصيدلية؟')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'المستخدمون في الصيدلية مش هيقدروا يستخدموا النظام لحد ما تشغّله تاني.',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                onChanged: (_) => setDialogState(() {}),
                decoration: InputDecoration(labelText: tr('سبب الإيقاف')),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('إلغاء')),
            ),
            FilledButton(
              onPressed: controller.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, controller.text.trim()),
              child: Text(tr('إيقاف')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.suspendTenant(widget.tenant.id, reason: reason);
      if (mounted)
        setState(() {
          _busy = false;
          _notice = tr(
            'تم إيقاف الصيدلية. حدّث لوحة المالك لمراجعة الحالة الجديدة.',
          );
        });
    } on ApiException catch (error) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(error);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر إيقاف الصيدلية. حاول مرة أخرى.');
        });
    }
  }

  Future<void> _activate() async {
    if (!await _confirm(
      tr('تشغيل الصيدلية؟'),
      tr('السماح للحسابات باستخدام النظام مرة أخرى.'),
    ))
      return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.activateTenant(widget.tenant.id);
      if (mounted)
        setState(() {
          _busy = false;
          _notice = tr(
            'تم تشغيل الصيدلية. حدّث لوحة المالك لمراجعة الحالة الجديدة.',
          );
        });
    } on ApiException catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _waitingForActionApi(e);
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = tr('تعذر تشغيل الصيدلية. حاول مرة أخرى.');
        });
    }
  }

  void _waitingForActionApi(ApiException error) {
    if (error.status == 404 || error.status == 501) {
      _notice = tr(
        'الإجراء لسه مش متاح من السيرفر. جرّب بعد ما يكتمل إعداد الـAPI.',
      );
    } else {
      _error = error.message;
    }
  }

  Widget _noticeBox(BuildContext context, String text) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: PharmColors.mintSoftOf(context),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      text,
      style: TextStyle(color: PharmColors.inkOf(context), fontSize: 12.5),
    ),
  );
}
