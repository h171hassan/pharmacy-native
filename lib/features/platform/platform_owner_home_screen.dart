import 'package:flutter/material.dart';

import '../../app/app_prefs.dart';
import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/account_repository.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../data/platform_owner_repository.dart';
import '../../data/storage.dart';
import '../../widgets/app_sidebar.dart';
import '../../widgets/common.dart';
import '../../widgets/user_avatar.dart';
import 'platform_owner_management_screens.dart';

/// واجهة المالك العام: محتوى منصة بحت — مفيش أي محتوى صيدلية، حتى لو فيه
/// صيدلية مفعّلة على الجهاز. تحت كارت الترخيص بتظهر مؤشرات المنصة.
class PlatformOwnerHomeScreen extends StatefulWidget {
  const PlatformOwnerHomeScreen({
    super.key,
    required this.user,
    required this.settings,
    required this.api,
    required this.prefs,
    required this.onLogout,
    this.onProfileUpdated,
    this.repository,
    this.accountRepository,
  });

  final SessionUser user;
  final AppSettings settings;
  final ApiClient api;
  final AppPrefs prefs;
  final Future<void> Function() onLogout;
  final ValueChanged<AccountProfile>? onProfileUpdated;
  final PlatformOwnerRepository? repository;
  final AccountRepository? accountRepository;

  @override
  State<PlatformOwnerHomeScreen> createState() => _PlatformOwnerHomeScreenState();
}

class _PlatformOwnerHomeScreenState extends State<PlatformOwnerHomeScreen> {
  late final PlatformOwnerRepository _repo = widget.repository ?? PlatformOwnerRepository(widget.api);
  PlatformOwnerSnapshot? _snapshot;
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
      final snapshot = await _repo.fetchSummary();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _push(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      drawer: AppSidebar(
        user: widget.user,
        settings: widget.settings,
        isSuper: true,
        onLogout: widget.onLogout,
        ownerRepository: _repo,
        accountRepository: widget.accountRepository,
        prefs: widget.prefs,
        onProfileUpdated: widget.onProfileUpdated,
        api: widget.api,
      ),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('لوحة تحكم المنصة')),
            Text(tr('مالك عام'),
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w400, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: tr('تسجيل الخروج'),
            onPressed: () => widget.onLogout(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            _headerCard(),
            const SizedBox(height: 12),
            _licenseCard(),
            const SizedBox(height: 14),
            if (_error != null) ...[
              ErrorBanner(_error!),
              const SizedBox(height: 10),
              FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
            ] else if (_loading && _snapshot == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              _metrics(),
            const SizedBox(height: 14),
            _shortcuts(),
          ],
        ),
      ),
    );
  }

  Widget _headerCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [PharmColors.accentOf(context), PharmColors.primaryOf(context)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          UserAvatar(user: widget.user, size: 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.user.name.isEmpty ? tr('مالك عام') : widget.user.name,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.user.email,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _licenseCard() {
    return PharmCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('الترخيص والمنصة'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 8),
          _kv(tr('السيرفر'), widget.settings.serverUrl.isEmpty ? '—' : widget.settings.serverUrl, mono: true),
          _kv(tr('الجهاز'), widget.settings.deviceName.isEmpty ? '—' : widget.settings.deviceName),
          _kv(tr('نوع الحساب'), tr('مالك عام')),
        ],
      ),
    );
  }

  Widget _kv(String label, String value, {bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
          ),
          Expanded(
            child: Text(
              value,
              textDirection: mono ? TextDirection.ltr : null,
              style: TextStyle(fontSize: mono ? 11.5 : 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metrics() {
    final stats = _snapshot?.stats;
    final tenants = _snapshot?.tenants ?? const <PlatformTenantSummary>[];
    final users = tenants.fold<int>(0, (sum, t) => sum + t.usersCount);
    final devices = tenants.fold<int>(0, (sum, t) => sum + t.devicesCount);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        final cards = <Widget>[
          _stat(tr('الصيدليات'), '${stats?.total ?? 0}', tr('إجمالي المسجل'), accent: true),
          _stat(tr('نشطة'), '${stats?.active ?? 0}', ''),
          _stat(tr('قربت تنتهي'), '${stats?.expiringSoon ?? 0}', ''),
          _stat(tr('منتهية'), '${stats?.expired ?? 0}', ''),
          _stat(tr('بانتظار التفعيل'), '${stats?.pendingActivation ?? 0}', ''),
          _stat(tr('موقوفة'), '${stats?.disabled ?? 0}', ''),
          _stat(tr('المستخدمون'), '$users', tr('على كل الصيدليات')),
          _stat(tr('الأجهزة'), '$devices', tr('على كل الصيدليات')),
        ];
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [for (final card in cards) SizedBox(width: width, child: card)],
        );
      },
    );
  }

  Widget _stat(String label, String value, String note, {bool accent = false}) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: accent ? PharmColors.primaryOf(context) : PharmColors.inkOf(context),
            ),
          ),
          if (note.isNotEmpty)
            Text(note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
        ],
      ),
    );
  }

  Widget _shortcuts() {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('أدوات المالك'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 6),
          _link(Icons.vpn_key_outlined, tr('التراخيص المستقلة'),
              () => _push(PlatformLicensesScreen(repository: _repo))),
          _link(Icons.tune_rounded, tr('إعدادات المنصة'),
              () => _push(PlatformSettingsScreen(repository: _repo))),
          _link(Icons.receipt_long_outlined, tr('سجل تدقيق المنصة'),
              () => _push(PlatformAuditScreen(repository: _repo))),
          _link(Icons.support_agent_rounded, tr('رسائل الدعم'),
              () => _push(PlatformSupportScreen(repository: _repo))),
        ],
      ),
    );
  }

  Widget _link(IconData icon, String label, VoidCallback onTap) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: PharmColors.primaryOf(context)),
      title: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
      trailing: Icon(Icons.chevron_left, color: PharmColors.mutedOf(context)),
      onTap: onTap,
    );
  }
}
