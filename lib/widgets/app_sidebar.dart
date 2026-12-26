import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/app_prefs.dart';
import '../app/i18n.dart';
import '../app/site_link.dart';
import '../app/theme.dart';
import '../data/account_repository.dart';
import '../data/models.dart';
import '../data/platform_owner_repository.dart';
import '../data/storage.dart';
import '../data/api_client.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/inventory/shortages_screen.dart';
import '../data/shortages_repository.dart';
import '../data/dashboard_repository.dart';
import '../features/platform/platform_owner_dashboard_screen.dart';
import '../features/platform/platform_owner_management_screens.dart';
import '../features/settings/my_account_screen.dart';
import '../features/settings/telegram_link_screen.dart';
import '../features/settings/general_settings_screen.dart';
import '../data/settings_repository.dart';
import 'user_avatar.dart';

/// اختصار لقسم من أقسام البرنامج جوه السايدبار.
class SidebarShortcut {
  const SidebarShortcut({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final void Function(BuildContext context) onTap;
}

/// السايدبار الجانبي — إضافة فوق الشاشات الموجودة، مش بديل عنها.
/// فيه أدوات المالك العام (لو الحساب `is_super`) + الانتقال للموقع + الحساب.
class AppSidebar extends StatelessWidget {
  const AppSidebar({
    super.key,
    required this.user,
    required this.settings,
    required this.isSuper,
    required this.onLogout,
    this.ownerRepository,
    this.accountRepository,
    this.prefs,
    this.onProfileUpdated,
    this.api,
    this.shortcuts = const [],
    this.openUrl,
  });

  final SessionUser user;
  final AppSettings settings;
  final bool isSuper;
  final Future<void> Function() onLogout;
  final PlatformOwnerRepository? ownerRepository;
  final AccountRepository? accountRepository;
  final dynamic prefs;
  final ValueChanged<AccountProfile>? onProfileUpdated;
  final ApiClient? api;

  /// أقسام البرنامج — بتظهر في سايدبار حسابات الصيدليات عشان مايبقاش فاضي.
  final List<SidebarShortcut> shortcuts;

  /// فتح رابط خارجي — قابل للحقن في الاختبارات.
  final Future<bool> Function(Uri url, {LaunchMode mode})? openUrl;

  void _push(BuildContext context, Widget screen) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  /// «الإعدادات العامة» — بتفتح لكل حساب (صيدلية أو مالك).
  Future<void> _openGeneralSettings(BuildContext context) async {
    final appPrefs = prefs is AppPrefs ? prefs as AppPrefs : await AppPrefs.load();
    if (!context.mounted) return;
    _push(
      context,
      GeneralSettingsScreen(
        prefs: appPrefs,
        settings: settings,
        role: user.role,
        userName: user.name,
        repository: SettingsRepository(api: api),
        accountRepository: accountRepository,
      ),
    );
  }

  Future<void> _openSite(BuildContext context) async {
    // لينك الصيدلية نفسها (نفس الدومين + `?t=<slug>`) مش السيرفر العام.
    final link = pharmacySiteUrl(settings);
    final messenger = ScaffoldMessenger.of(context);
    if (settings.serverUrl.trim().isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('مفيش عنوان سيرفر محفوظ على الجهاز.'))));
      return;
    }
    final uri = Uri.tryParse(link);
    if (uri == null || link.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(tr('عنوان السيرفر غير صالح.'))));
      return;
    }
    Navigator.of(context).pop();
    var ok = false;
    try {
      ok = await (openUrl ?? launchUrl)(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok) {
      messenger.showSnackBar(SnackBar(content: Text(tr('مش قادر أفتح المتصفح على الجهاز ده.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ownerRepository;
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            _header(context),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  if (isSuper && repo != null) ...[
                    _sectionTitle(context, tr('أدوات المالك')),
                    _tile(
                      context,
                      icon: Icons.admin_panel_settings_outlined,
                      label: tr('لوحة المالك'),
                      onTap: () => _push(
                        context,
                        PlatformOwnerDashboardScreen(
                          user: user,
                          api: repo.api,
                          prefs: prefs,
                          onLogout: onLogout,
                          onProfileUpdated: onProfileUpdated,
                          repository: repo,
                          accountRepository: accountRepository,
                        ),
                      ),
                    ),
                    _tile(
                      context,
                      icon: Icons.groups_outlined,
                      label: tr('المستخدمون والأجهزة'),
                      onTap: () => _push(context, _TenantPickerScreen(repository: repo, mode: _TenantPickerMode.users)),
                    ),
                    _tile(
                      context,
                      icon: Icons.devices_other_outlined,
                      label: tr('أجهزة الصيدليات'),
                      onTap: () => _push(context, _TenantPickerScreen(repository: repo, mode: _TenantPickerMode.devices)),
                    ),
                    _tile(
                      context,
                      icon: Icons.vpn_key_outlined,
                      label: tr('التراخيص المستقلة'),
                      onTap: () => _push(context, PlatformLicensesScreen(repository: repo)),
                    ),
                    _tile(
                      context,
                      icon: Icons.tune_rounded,
                      label: tr('إعدادات المنصة'),
                      onTap: () => _push(context, PlatformSettingsScreen(repository: repo)),
                    ),
                    _tile(
                      context,
                      icon: Icons.receipt_long_outlined,
                      label: tr('سجل تدقيق المنصة'),
                      onTap: () => _push(context, PlatformAuditScreen(repository: repo)),
                    ),
                    _tile(
                      context,
                      icon: Icons.support_agent_rounded,
                      label: tr('رسائل الدعم'),
                      onTap: () => _push(context, PlatformSupportScreen(repository: repo)),
                    ),
                    const Divider(height: 18),
                  ],
                  if (!isSuper && shortcuts.isNotEmpty) ...[
                    _sectionTitle(context, tr('أقسام النظام')),
                    for (final shortcut in shortcuts)
                      _tile(
                        context,
                        icon: shortcut.icon,
                        label: shortcut.label,
                        onTap: () {
                          Navigator.of(context).pop();
                          shortcut.onTap(context);
                        },
                      ),
                    const Divider(height: 18),
                  ],
                  // محتوى الصيدلية (لوحة المؤشرات والنواقص) لغير المالك بس —
                  // المالك العام واجهته منصة بحتة ومفيش أي طريق لمحتوى صيدلية.
                  if (!isSuper) ...[
                    _sectionTitle(context, tr('الصيدلية')),
                    _tile(
                      context,
                      icon: Icons.dashboard_outlined,
                      label: tr('لوحة المؤشرات'),
                      onTap: () => _push(context, DashboardScreen(repository: DashboardRepository(api: api))),
                    ),
                    _tile(
                      context,
                      icon: Icons.warning_amber_rounded,
                      label: tr('النواقص'),
                      onTap: () => _push(context, ShortagesScreen(repository: ShortagesRepository(api: api))),
                    ),
                    const Divider(height: 18),
                  ],
                  _sectionTitle(context, tr('الموقع')),
                  _tile(
                    context,
                    icon: Icons.public_rounded,
                    label: tr('الانتقال للموقع'),
                    subtitle: settings.serverUrl.isEmpty ? null : settings.serverUrl,
                    onTap: () => _openSite(context),
                  ),
                  const Divider(height: 18),
                  _sectionTitle(context, tr('الحساب')),
                  _tile(
                    context,
                    icon: Icons.settings_outlined,
                    label: tr('الإعدادات العامة'),
                    onTap: () => _openGeneralSettings(context),
                  ),
                  _tile(
                    context,
                    icon: Icons.send_rounded,
                    label: tr('الربط بتليجرام'),
                    onTap: () => _push(
                      context,
                      TelegramLinkScreen(
                        role: user.role,
                        repository: SettingsRepository(api: api),
                        settings: settings,
                      ),
                    ),
                  ),
                  _tile(
                    context,
                    icon: Icons.person_outline_rounded,
                    label: tr('حسابي'),
                    onTap: () => _push(
                      context,
                      MyAccountScreen(
                        repository: accountRepository,
                        initialUser: user,
                        onProfileUpdated: onProfileUpdated,
                      ),
                    ),
                  ),
                  _tile(
                    context,
                    icon: Icons.logout_rounded,
                    label: tr('تسجيل الخروج'),
                    danger: true,
                    onTap: () async {
                      Navigator.of(context).pop();
                      await onLogout();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [PharmColors.accentOf(context), PharmColors.primaryOf(context)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UserAvatar(user: user, size: 48),
          const SizedBox(height: 10),
          Text(
            user.name.isEmpty ? tr('مستخدم') : user.name,
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          if (user.email.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              user.email,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isSuper ? tr('مالك عام') : tr('مستخدم صيدلية'),
              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: PharmColors.mutedOf(context),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    String? subtitle,
    bool danger = false,
  }) {
    final color = danger ? const Color(0xFFB3261E) : PharmColors.inkOf(context);
    return ListTile(
      leading: Icon(icon, color: danger ? color : PharmColors.primaryOf(context)),
      title: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color)),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
            ),
      onTap: onTap,
    );
  }
}

enum _TenantPickerMode { users, devices }

/// اختيار صيدلية قبل فتح مستخدميها أو أجهزتها.
class _TenantPickerScreen extends StatefulWidget {
  const _TenantPickerScreen({required this.repository, required this.mode});

  final PlatformOwnerRepository repository;
  final _TenantPickerMode mode;

  @override
  State<_TenantPickerScreen> createState() => _TenantPickerScreenState();
}

class _TenantPickerScreenState extends State<_TenantPickerScreen> {
  List<PlatformTenantSummary>? _tenants;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _tenants = null;
    });
    try {
      final snapshot = await widget.repository.fetchSummary();
      if (!mounted) return;
      setState(() => _tenants = snapshot.tenants);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.mode == _TenantPickerMode.users ? tr('المستخدمون والأجهزة') : tr('أجهزة الصيدليات');
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Builder(
        builder: (context) {
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
                  ],
                ),
              ),
            );
          }
          final tenants = _tenants;
          if (tenants == null) return const Center(child: CircularProgressIndicator());
          if (tenants.isEmpty) {
            return Center(child: Text(tr('مفيش صيدليات مسجلة.')));
          }
          return ListView.separated(
            itemCount: tenants.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final t = tenants[i];
              return ListTile(
                title: Text(t.name),
                subtitle: Text('${t.slug} · ${t.effectiveStatus}'),
                trailing: const Icon(Icons.chevron_left),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => widget.mode == _TenantPickerMode.users
                      ? TenantUsersScreen(repository: widget.repository, tenant: t)
                      : TenantDevicesScreen(repository: widget.repository, tenant: t),
                )),
              );
            },
          );
        },
      ),
    );
  }
}
