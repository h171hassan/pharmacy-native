import 'package:flutter/material.dart';

import '../app/i18n.dart';

import 'package:flutter/services.dart';

import '../app/app_prefs.dart';
import '../app/theme.dart';
import '../data/models.dart';
import '../data/product_repository.dart';
import '../data/storage.dart';
import '../data/print_service.dart';
import '../data/sale_repository.dart';
import '../data/return_repository.dart';
import '../data/api_client.dart';
import '../data/account_repository.dart';
import '../data/branch_admin_repository.dart';
import '../data/catalog_sync.dart';
import '../data/insurance_repository.dart';
import '../data/shift_repository.dart';
import '../data/settings_repository.dart';
import '../features/shifts/shift_line.dart';
import '../features/shifts/shifts_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/branches/branches_screen.dart';
import '../features/hr/attendance_card.dart';
import '../features/accounting/accounting_screen.dart';
import '../features/settings/audit_log_screen.dart';
import '../features/hr/payroll_screen.dart';
import '../features/settings/settings_screen.dart';
import '../data/inventory_repository.dart';
import '../features/insurance/insurance_screen.dart';
import '../data/party_repository.dart';
import '../data/delivery_repository.dart';
import '../features/delivery/online_orders_screen.dart';
import '../features/delivery/rx_requests_screen.dart';
import '../features/marketing/offers_screen.dart';
import '../features/complaints/complaints_screen.dart';
import '../features/central/central_branches_screen.dart';
import '../features/tools/tools_screen.dart';
import '../features/parties/parties_screen.dart';
import '../features/inventory/inventory_screen.dart';
import '../features/invoices/invoices_screen.dart';
import '../features/settings/barcode_settings_screen.dart';
import '../features/settings/printer_settings_screen.dart';
import '../features/settings/app_settings_screen.dart';
import '../features/settings/license_status_screen.dart';
import '../features/pos/pos_screen.dart';
import '../features/products/products_screen.dart';
import '../widgets/common.dart';
import '../widgets/sync_bar.dart';
import '../widgets/telegram_link_prompt.dart';
import '../widgets/update_bar.dart';
import '../widgets/app_sidebar.dart';
import '../widgets/user_avatar.dart';
import '../data/platform_owner_repository.dart';

/// الشاشة اللي بعد الدخول — أساس التطبيق، وكل مرحلة جاية بتضيف تبويبها هنا.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.user,
    required this.license,
    required this.settings,
    required this.onLogout,
    required this.bootstrapKeys,
    this.versionLabel = '—',
    this.onSync,
    this.api,
    this.pullNote,
    this.onProfileUpdated,
    required this.prefs,
    this.ownerRepository,
    this.accountRepository,
  });

  final SessionUser user;
  final LicenseStatus? license;
  final AppSettings settings;
  final Future<void> Function() onLogout;

  /// أقسام البيانات اللي رجعت من /api/bootstrap — بتأكد إن الجلسة محمّلة بالكامل.
  final List<String> bootstrapKeys;

  /// إصدار التطبيق (بيتقري من package_info مش مكتوب باليد).
  final String versionLabel;

  /// مزامنة طابور العمليات مع السيرفر (بترجع ملخص للعرض).
  final Future<String> Function()? onSync;

  /// رسالة آخر سحب بيانات (نجاح أو فشل) — بتظهر فوق لو فيها مشكلة.
  final String? pullNote;
  final ValueChanged<AccountProfile>? onProfileUpdated;

  /// إعدادات التطبيق (وضع/لغة/ثيم/إشعارات).
  final AppPrefs prefs;

  /// عميل الـAPI — بتستخدمه الشاشات اللي بتسحب من السيرفر مباشرة.
  final ApiClient? api;

  /// أدوات المالك العام (بس لما `user.isSuper`).
  final PlatformOwnerRepository? ownerRepository;
  final AccountRepository? accountRepository;

  static final List<_Module> _modules = [
    _Module(tr('التفعيل والدخول'), Icons.verified_user_outlined, 1, done: true),
    _Module(
      tr('الأصناف والتشغيلات والبدائل'),
      Icons.medication_outlined,
      2,
      done: true,
    ),
    _Module(tr('الكاشير (POS)'), Icons.point_of_sale_outlined, 3, done: true),
    _Module(
      tr('الفواتير والمرتجعات'),
      Icons.receipt_long_outlined,
      4,
      done: true,
    ),
    _Module(
      tr('المخزون والتحويلات والنواقص'),
      Icons.inventory_2_outlined,
      5,
      done: true,
    ),
    _Module(
      tr('الموردون والعملاء والآجل'),
      Icons.local_shipping_outlined,
      6,
      done: true,
    ),
    _Module(
      tr('التأمين والمطالبات والمزمنة'),
      Icons.health_and_safety_outlined,
      7,
      done: true,
    ),
    _Module(
      tr('الورديات والخزنة والمصروفات'),
      Icons.account_balance_wallet_outlined,
      8,
      done: true,
    ),
    _Module(tr('التقارير والجرد'), Icons.insights_outlined, 9, done: true),
    _Module(
      tr('الإعدادات والفريق والصلاحيات'),
      Icons.settings_outlined,
      10,
      done: true,
    ),
    _Module(
      tr('طلبات أونلاين والتوصيل'),
      Icons.delivery_dining_outlined,
      11,
      done: true,
    ),
    _Module(tr('العروض والولاء'), Icons.local_offer_outlined, 13, done: true),
    _Module(tr('الشكاوى والتواصل'), Icons.campaign_outlined, 14, done: true),
    // الفروع المركزية: مدير ومالك بس — نفس `TABMIN.central = 3` في الموقع.
    _Module(tr('الفروع المركزية'), Icons.apartment_outlined, 15, done: true, minRank: 3),
    _Module(tr('الأدوات والمساعدة'), Icons.build_outlined, 16, done: true),
    // الروشتات: صيدلي ومدير ومالك بس — نفس شرط الموقع (`TABMIN.rx = 2`).
    _Module(
      tr('الروشتات'),
      Icons.description_outlined,
      12,
      done: true,
      minRank: 2,
    ),
  ];

  /// رتب الأدوار زي الموقع: كاشير ١، صيدلي ٢، مدير ٣، مالك ٤.
  static int _rankOf(String role) => const {'cashier': 1, 'pharmacist': 2, 'manager': 3, 'owner': 4}[role] ?? 1;

  /// الأقسام اللي الدور الحالي مسموح له يشوفها.
  List<_Module> get _visibleModules =>
      [for (final m in _modules) if (_rankOf(user.role) >= m.minRank) m];

  /// عناوين الأقسام الظاهرة لدور معيّن — نفس اللي الشاشة والسايدبار بيعرضوه.
  static List<String> moduleTitlesFor(String role) =>
      [for (final m in _modules) if (_rankOf(role) >= m.minRank) m.title];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // السايدبار إضافة فوق الشاشات — مش بديل عنها.
      drawer: AppSidebar(
        user: user,
        settings: settings,
        isSuper: user.isSuper,
        onLogout: onLogout,
        ownerRepository: ownerRepository,
        accountRepository: accountRepository,
        prefs: prefs,
        onProfileUpdated: onProfileUpdated,
        api: api,
        shortcuts: [
          for (final m in _visibleModules)
            SidebarShortcut(
              label: m.title,
              icon: m.icon,
              onTap: (ctx) => _openModule(ctx, m),
            ),
        ],
      ),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              user.pharmacyName.isNotEmpty
                  ? user.pharmacyName
                  : (license?.clientName ?? tr('نظام الصيدلية')),
            ),
            Text(
              tr('نظام إدارة الصيدلية'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: Colors.white70,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr('ضبط قارئ الباركود'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => BarcodeSettingsScreen(settings: settings),
              ),
            ),
            icon: const Icon(Icons.qr_code_scanner_rounded),
          ),
          IconButton(
            tooltip: tr('إعدادات الطباعة'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => PrinterSettingsScreen(
                  settings: settings,
                  onSystemText: (text) async {
                    await Clipboard.setData(ClipboardData(text: text));
                  },
                ),
              ),
            ),
            icon: const Icon(Icons.print_outlined),
          ),
          if (onSync != null)
            IconButton(
              tooltip: tr('مزامنة مع السيرفر'),
              onPressed: () async {
                final message = await onSync!();
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(message)));
                }
              },
              icon: const Icon(Icons.sync_rounded),
            ),
          IconButton(
            tooltip: tr('إعدادات التطبيق'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => AppSettingsScreen(
                  prefs: prefs,
                  role: user.role,
                  repository: api == null ? null : SettingsRepository(api: api),
                  accountRepository: api == null
                      ? null
                      : AccountRepository(api!),
                  user: user,
                  onProfileUpdated: onProfileUpdated,
                ),
              ),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            tooltip: tr('تسجيل الخروج'),
            onPressed: () => _confirmLogout(context),
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {},
        color: PharmColors.primaryOf(context),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            _headerCard(context),
            const SizedBox(height: 14),
            _licenseCard(context),
            const SizedBox(height: 14),
            TelegramLinkPrompt(
              role: user.role,
              settings: settings,
              repository: api == null ? null : SettingsRepository(api: api),
            ),
            const UpdateBar(),
            const SyncBar(),
            if (pullNote != null && pullNote!.isNotEmpty) ...[
              ErrorBanner(pullNote!),
              const SizedBox(height: 12),
            ],
            // كارت الحضور أول حاجة فوق زي ما حسن طلب.
            AttendanceCard(
              role: user.role,
              userId: user.id,
              userName: user.name,
              branchId: user.branchId,
            ),
            const SizedBox(height: 8),
            ShiftLine(userName: user.name, branchId: user.branchId),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  tr('أقسام النظام'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                Spacer(),
                Text(
                  '${_visibleModules.length} ${tr('أقسام')}',
                  style: TextStyle(
                    color: PharmColors.mutedOf(context),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _visibleModules.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.45,
              ),
              itemBuilder: (context, i) => _moduleTile(context, _visibleModules[i]),
            ),
            if (canManageBranches(user.role)) ...[
              const SizedBox(height: 12),
              _branchesTile(context),
            ],
            if (const {'owner', 'manager'}.contains(user.role)) ...[
              const SizedBox(height: 10),
              _ownerTile(
                context,
                title: tr('سجل التدقيق'),
                subtitle: tr('مين عمل إيه وامتى — بحث وفلترة'),
                icon: Icons.history_rounded,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AuditLogScreen(role: user.role, api: api),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _ownerTile(
                context,
                title: tr('الحسابات العامة'),
                subtitle: tr('دليل الحسابات، ميزان المراجعة، دفتر اليومية'),
                icon: Icons.account_balance_outlined,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => AccountingScreen(role: user.role, api: api),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _ownerTile(
                context,
                title: tr('الموظفون والرواتب'),
                subtitle: tr(
                  'توليد رواتب الشهر، مكافأة/خصم، وصرف — للمالك والمدير',
                ),
                icon: Icons.badge_outlined,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PayrollScreen(role: user.role),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),

            SizedBox(height: 14),
            Center(
              child: Text(
                trf('إصدار {version}', {'version': versionLabel}),
                style: TextStyle(
                  color: PharmColors.mutedOf(context),
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// كارت الفروع — للمالك بس (الكاشير والصيدلي مايشوفوهوش).
  Widget _branchesTile(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => BranchesScreen(role: user.role)),
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: PharmColors.mintSoftOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: PharmColors.primaryOf(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.storefront_outlined,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('الفروع'),
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  SizedBox(height: 2),
                  Text(
                    tr(
                      'إضافة وتعديل فروع، مخزون كل فرع، وربط المستخدمين — للمالك',
                    ),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: PharmColors.mutedOf(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_left, color: PharmColors.mutedOf(context)),
          ],
        ),
      ),
    );
  }

  /// كارت إداري (المالك/المدير).
  Widget _ownerTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: PharmColors.mintSoftOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: PharmColors.primaryOf(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: PharmColors.mutedOf(context),
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_left, color: PharmColors.mutedOf(context)),
          ],
        ),
      ),
    );
  }

  Widget _headerCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [PharmColors.accentOf(context), PharmColors.primaryOf(context)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: PharmColors.primaryOf(context).withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserAvatar(user: user, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.name.isEmpty ? tr('مستخدم') : user.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.email,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  user.roleLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(
                Icons.storefront_outlined,
                color: Colors.white70,
                size: 16,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  user.branches.isEmpty
                      ? tr('الفرع الرئيسي')
                      : trf('الفروع: {list}', {
                          'list': user.branches.take(3).join(' · '),
                        }),
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _licenseCard(BuildContext context) {
    final lic = license;
    return PharmCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                color: PharmColors.primaryOf(context),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                tr('الترخيص والجهاز'),
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5),
              ),
              const Spacer(),
              InfoPill(
                text: lic?.statusLabel ?? tr('مفعّل'),
                icon: Icons.check_circle,
                filled: true,
              ),
            ],
          ),
          const Divider(),
          _row(
            tr('الصيدلية'),
            lic?.clientName.isNotEmpty == true ? lic!.clientName : '—',
          ),
          _row(tr('الخطة'), lic?.planLabel ?? '—'),
          _row(tr('الانتهاء'), lic?.expiryLabel ?? '—'),
          _row(
            tr('اسم الجهاز'),
            settings.deviceName.isEmpty ? tr('غير محدد') : settings.deviceName,
          ),
          _row(tr('معرّف التثبيت'), settings.installId, mono: true),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool mono = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(color: PharmColors.muted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textDirection: mono ? TextDirection.ltr : null,
              textAlign: mono ? TextAlign.right : TextAlign.start,
              style: TextStyle(
                fontSize: mono ? 11.5 : 13.5,
                fontWeight: FontWeight.w600,
                fontFamily: mono ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openModule(BuildContext context, _Module m) {
        if (m.phase == 2) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ProductsScreen(
                repository: ProductRepository(),
                role: user.role,
                onPull: api == null
                    ? null
                    : () async {
                        final report = await CatalogSync(api: api!).pullAll();
                        return report.summary;
                      },
              ),
            ),
          );
          return;
        }
        if (m.phase == 1) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => LicenseStatusScreen(
                user: user,
                license: license,
                version: versionLabel,
              ),
            ),
          );
          return;
        }
        if (m.phase == 10) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  SettingsScreen(role: user.role, userName: user.name),
            ),
          );
          return;
        }
        if (m.phase == 11) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => OnlineOrdersScreen(
                repository: DeliveryRepository(api: api),
                branches: user.branchList,
                branchId: user.branchId,
                role: user.role,
              ),
            ),
          );
          return;
        }
        if (m.phase == 12) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => RxRequestsScreen(
                repository: DeliveryRepository(api: api),
                branches: user.branchList,
                branchId: user.branchId,
                role: user.role,
              ),
            ),
          );
          return;
        }
        if (m.phase == 13) {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => OffersScreen()));
          return;
        }
        if (m.phase == 14) {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => ComplaintsScreen()));
          return;
        }
        if (m.phase == 15) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => CentralBranchesScreen(role: user.role)));
          return;
        }
        if (m.phase == 16) {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ToolsScreen(
                    api: api,
                    role: user.role,
                    branches: user.branchList,
                    branchId: user.branchId,
                  )));
          return;
        }
        if (m.phase == 9) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ReportsScreen(
                role: user.role,
                branchId: user.branchId,
                branchName: user.branchList
                    .where((b) => b.id == user.branchId)
                    .map((b) => b.name)
                    .join(),
              ),
            ),
          );
          return;
        }
        if (m.phase == 8) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ShiftsScreen(
                repository: ShiftRepository(api: api),
                userName: user.name,
                branchId: user.branchId,
              ),
            ),
          );
          return;
        }
        if (m.phase == 7) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => InsuranceScreen(
                repository: InsuranceRepository(api: api),
                role: user.role,
              ),
            ),
          );
          return;
        }
        if (m.phase == 6) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PartiesScreen(repository: PartyRepository()),
            ),
          );
          return;
        }
        if (m.phase == 5) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => InventoryScreen(
                inventory: InventoryRepository(),
                products: ProductRepository(),
                branches: user.branchList,
                currentBranchId: user.branchId,
                userName: user.name,
                userRole: user.role,
              ),
            ),
          );
          return;
        }
        if (m.phase == 4) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => InvoicesScreen(
                returns: ReturnRepository(),
                sales: SaleRepository(),
                printService: PrintService(
                  settings,
                  onSystemText: (text) async {
                    await Clipboard.setData(ClipboardData(text: text));
                  },
                ),
                userName: user.name,
                role: user.role,
              ),
            ),
          );
          return;
        }
        if (m.phase == 3) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PosScreen(
                products: ProductRepository(),
                sales: SaleRepository(),
                api: api,
                branchId: user.branchId,
                userName: user.name,
                pharmacyName: user.pharmacyName.isEmpty
                    ? tr('نظام الصيدلية')
                    : user.pharmacyName,
                printService: PrintService(
                  settings,
                  onSystemText: (text) async {
                    await Clipboard.setData(ClipboardData(text: text));
                  },
                ),
              ),
            ),
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trf('{module} — الشاشة دي مش متاحة على الجهاز ده', {
                'module': m.title,
              }),
            ),
          ),
        );
  }

  Widget _moduleTile(BuildContext context, _Module m) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openModule(context, m),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: PharmColors.mintSoftOf(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(m.icon, color: PharmColors.primaryOf(context), size: 20),
                ),
              ],
            ),
            const Spacer(),
            Text(
              m.title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('تسجيل الخروج')),
        content: Text(
          tr('الموظف اللي بعده هيدخل ببياناته. الجهاز هيفضل مفعّل.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('خروج')),
          ),
        ],
      ),
    );
    if (ok == true) await onLogout();
  }
}

class _Module {
  const _Module(this.title, this.icon, this.phase, {this.done = false, this.minRank = 1});

  final String title;
  final IconData icon;
  final int phase;
  final bool done;

  /// أقل رتبة دور مسموح لها تشوف القسم (زي `TABMIN` في الموقع).
  final int minRank;
}
