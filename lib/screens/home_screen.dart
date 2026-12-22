import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../data/models.dart';
import '../data/product_repository.dart';
import '../data/storage.dart';
import '../data/print_service.dart';
import '../data/sale_repository.dart';
import '../data/return_repository.dart';
import '../data/api_client.dart';
import '../data/catalog_sync.dart';
import '../data/insurance_repository.dart';
import '../data/shift_repository.dart';
import '../features/shifts/shifts_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/settings/settings_screen.dart';
import '../data/inventory_repository.dart';
import '../features/insurance/insurance_screen.dart';
import '../data/party_repository.dart';
import '../features/parties/parties_screen.dart';
import '../features/inventory/inventory_screen.dart';
import '../features/invoices/invoices_screen.dart';
import '../features/settings/printer_settings_screen.dart';
import '../features/pos/pos_screen.dart';
import '../features/products/products_screen.dart';
import '../widgets/common.dart';

/// الشاشة اللي بعد الدخول — أساس التطبيق، وكل مرحلة جاية بتضيف تبويبها هنا.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.user,
    required this.license,
    required this.settings,
    required this.onLogout,
    required this.bootstrapKeys,
    this.onSync,
    this.api,
    this.pullNote,
  });

  final SessionUser user;
  final LicenseStatus? license;
  final AppSettings settings;
  final Future<void> Function() onLogout;

  /// أقسام البيانات اللي رجعت من /api/bootstrap — بتأكد إن الجلسة محمّلة بالكامل.
  final List<String> bootstrapKeys;

  /// مزامنة طابور العمليات مع السيرفر (بترجع ملخص للعرض).
  final Future<String> Function()? onSync;

  /// رسالة آخر سحب بيانات (نجاح أو فشل) — بتظهر فوق لو فيها مشكلة.
  final String? pullNote;

  /// عميل الـAPI — بتستخدمه الشاشات اللي بتسحب من السيرفر مباشرة.
  final ApiClient? api;

  static const List<_Module> _modules = [
    _Module('التفعيل والدخول', Icons.verified_user_outlined, 1, done: true),
    _Module('الأصناف والتشغيلات والبدائل', Icons.medication_outlined, 2 , done: true),
    _Module('الكاشير (POS)', Icons.point_of_sale_outlined, 3 , done: true),
    _Module('الفواتير والمرتجعات', Icons.receipt_long_outlined, 4 , done: true),
    _Module('المخزون والتحويلات والنواقص', Icons.inventory_2_outlined, 5 , done: true),
    _Module('الموردون والعملاء والآجل', Icons.local_shipping_outlined, 6 , done: true),
    _Module('التأمين والمطالبات والمزمنة', Icons.health_and_safety_outlined, 7 , done: true),
    _Module('الورديات والخزنة والمصروفات', Icons.account_balance_wallet_outlined, 8 , done: true),
    _Module('التقارير والجرد', Icons.insights_outlined, 9 , done: true),
    _Module('الإعدادات والفريق والصلاحيات', Icons.settings_outlined, 10 , done: true),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(user.pharmacyName.isNotEmpty ? user.pharmacyName : (license?.clientName ?? 'نظام الصيدلية')),
            const Text('نظام إدارة الصيدلية',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w400, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'إعدادات الطباعة',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => PrinterSettingsScreen(
                settings: settings,
                onSystemText: (text) async {
                  await Clipboard.setData(ClipboardData(text: text));
                },
              ),
            )),
            icon: const Icon(Icons.print_outlined),
          ),
          if (onSync != null)
            IconButton(
              tooltip: 'مزامنة مع السيرفر',
              onPressed: () async {
                final message = await onSync!();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                }
              },
              icon: const Icon(Icons.sync_rounded),
            ),
          IconButton(
            tooltip: 'تسجيل الخروج',
            onPressed: () => _confirmLogout(context),
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {},
        color: PharmColors.primary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            _headerCard(context),
            const SizedBox(height: 14),
            _licenseCard(),
            const SizedBox(height: 14),
            if (pullNote != null && pullNote!.isNotEmpty) ...[
              ErrorBanner(pullNote!),
              const SizedBox(height: 12),
            ],
            _phaseBanner(),
            const SizedBox(height: 18),
            Row(
              children: [
                const Text('أقسام النظام',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('${_modules.length} أقسام — المراحل الجاية',
                    style: const TextStyle(color: PharmColors.muted, fontSize: 12)),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _modules.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.45,
              ),
              itemBuilder: (context, i) => _moduleTile(context, _modules[i]),
            ),
            const SizedBox(height: 18),
            _sessionCard(),
            const SizedBox(height: 14),
            Center(
              child: Text('إصدار 1.0.0 — التطبيق الكامل',
                  style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [PharmColors.accent, PharmColors.primaryDark],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: PharmColors.primary.withValues(alpha: 0.25),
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
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white24,
                child: Text(user.initials,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name.isEmpty ? 'مستخدم' : user.name,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(user.email,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(user.roleLabel,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.storefront_outlined, color: Colors.white70, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  user.branches.isEmpty
                      ? 'الفرع الرئيسي'
                      : 'الفروع: ${user.branches.take(3).join(' · ')}',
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

  Widget _licenseCard() {
    final lic = license;
    return PharmCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_user_outlined, color: PharmColors.primary, size: 20),
              const SizedBox(width: 8),
              const Text('الترخيص والجهاز',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
              const Spacer(),
              InfoPill(text: lic?.statusLabel ?? 'مفعّل', icon: Icons.check_circle, filled: true),
            ],
          ),
          const Divider(),
          _row('الصيدلية', lic?.clientName.isNotEmpty == true ? lic!.clientName : '—'),
          _row('الخطة', lic?.planLabel ?? '—'),
          _row('الانتهاء', lic?.expiryLabel ?? '—'),
          _row('اسم الجهاز', settings.deviceName.isEmpty ? 'غير محدد' : settings.deviceName),
          _row('معرّف التثبيت', settings.installId, mono: true),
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
            child: Text(label, style: const TextStyle(color: PharmColors.muted, fontSize: 13)),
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

  Widget _phaseBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PharmColors.mint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: PharmColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.rocket_launch_outlined, color: PharmColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('التطبيق كامل: كل الأقسام شغالة',
                    style: TextStyle(fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
                const SizedBox(height: 4),
                Text(
                  'التفعيل والدخول، الأصناف، الكاشير، الفواتير والمرتجعات، المخزون والتحويلات، الموردون والعملاء، التأمين، الورديات والخزنة، التقارير والجرد، والإعدادات والفريق — كلها على نفس القاعدة المحلية.',
                  style: TextStyle(color: PharmColors.muted.withValues(alpha: 0.95), fontSize: 12.5, height: 1.6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _moduleTile(BuildContext context, _Module m) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () {
        if (m.phase == 2) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ProductsScreen(
              repository: ProductRepository(),
              onPull: api == null
                  ? null
                  : () async {
                      final report = await CatalogSync(api: api!).pullAll();
                      return report.summary;
                    },
            ),
          ));
          return;
        }
        if (m.phase == 10) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => SettingsScreen(role: user.role, userName: user.name),
          ));
          return;
        }
        if (m.phase == 9) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ReportsScreen(
              branchId: user.branchId,
              branchName: user.branchList
                  .where((b) => b.id == user.branchId)
                  .map((b) => b.name)
                  .join(),
            ),
          ));
          return;
        }
        if (m.phase == 8) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => ShiftsScreen(
              repository: ShiftRepository(),
              userName: user.name,
              branchId: user.branchId,
            ),
          ));
          return;
        }
        if (m.phase == 7) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => InsuranceScreen(repository: InsuranceRepository(api: api)),
          ));
          return;
        }
        if (m.phase == 6) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PartiesScreen(repository: PartyRepository()),
          ));
          return;
        }
        if (m.phase == 5) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => InventoryScreen(
              inventory: InventoryRepository(),
              products: ProductRepository(),
              branches: user.branchList,
              currentBranchId: user.branchId,
              userName: user.name,
            ),
          ));
          return;
        }
        if (m.phase == 4) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => InvoicesScreen(returns: ReturnRepository(), userName: user.name),
          ));
          return;
        }
        if (m.phase == 3) {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PosScreen(
              products: ProductRepository(),
              sales: SaleRepository(),
              branchId: user.branchId,
              userName: user.name,
              pharmacyName: user.pharmacyName.isEmpty ? 'نظام الصيدلية' : user.pharmacyName,
              printService: PrintService(
                settings,
                onSystemText: (text) async {
                  await Clipboard.setData(ClipboardData(text: text));
                },
              ),
            ),
          ));
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${m.title} — المرحلة ${m.phase}، قريبًا')),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PharmColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: PharmColors.mintSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(m.icon, color: PharmColors.primary, size: 20),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: m.done ? PharmColors.primary : PharmColors.mintSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(m.done ? 'مكتملة' : 'مرحلة ${m.phase}',
                      style: TextStyle(
                          color: m.done ? Colors.white : PharmColors.muted,
                          fontSize: 10.5,
                          fontWeight: m.done ? FontWeight.w700 : FontWeight.w400)),
                ),
              ],
            ),
            const Spacer(),
            Text(m.title,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                maxLines: 2,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _sessionCard() {
    return PharmCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_done_outlined, color: PharmColors.primary, size: 19),
              const SizedBox(width: 8),
              const Text('الجلسة محمّلة من النظام',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            bootstrapKeys.isEmpty
                ? 'مفيش بيانات جلسة.'
                : 'الأقسام اللي رجعت من الخادم: ${bootstrapKeys.take(8).join(' · ')}',
            style: const TextStyle(color: PharmColors.muted, fontSize: 12, height: 1.6),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('الموظف اللي بعده هيدخل ببياناته. الجهاز هيفضل مفعّل.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('خروج')),
        ],
      ),
    );
    if (ok == true) await onLogout();
  }
}

class _Module {
  const _Module(this.title, this.icon, this.phase, {this.done = false});

  final String title;
  final IconData icon;
  final int phase;
  final bool done;
}
