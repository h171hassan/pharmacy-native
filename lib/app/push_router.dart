import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/insurance_repository.dart';
import '../data/inventory_repository.dart';
import '../data/models.dart';
import '../data/party_repository.dart';
import '../data/product_repository.dart';
import '../data/return_repository.dart';
import '../data/push_service.dart';
import '../data/shift_repository.dart';
import '../features/accounting/accounting_screen.dart';
import '../features/branches/branches_screen.dart';
import '../features/hr/payroll_screen.dart';
import '../features/insurance/insurance_screen.dart';
import '../features/inventory/inventory_screen.dart';
import '../features/invoices/invoices_screen.dart';
import '../features/parties/parties_screen.dart';
import '../features/products/products_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/settings/audit_log_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shifts/shifts_screen.dart';

/// مفتاح الملاحة العام — الضغط على إشعار بيوصل منه لأي شاشة.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// تحويل نوع التنبيه لشاشة التطبيق المناسبة.
///
/// الأنواع اللي مش معروفة بتفتح الرئيسية (من غير أي رسالة خطأ).
class PushRouter {
  const PushRouter._();

  /// الأنواع المدعومة → مفتاح الشاشة.
  static const Map<String, String> screens = {
    'shortage': 'inventory',
    'shortages': 'inventory',
    'low_stock': 'inventory',
    'stock': 'inventory',
    'transfer': 'inventory',
    'transfers': 'inventory',
    'expiry': 'inventory',
    'expiring': 'inventory',
    'stocktake': 'inventory',
    'product': 'products',
    'products': 'products',
    'shift': 'shifts',
    'shifts': 'shifts',
    'shift_variance': 'shifts',
    'cash': 'shifts',
    'invoice': 'invoices',
    'invoices': 'invoices',
    'sale': 'invoices',
    'return': 'invoices',
    'returns': 'invoices',
    'payroll': 'payroll',
    'salary': 'payroll',
    'claim': 'insurance',
    'claims': 'insurance',
    'insurance': 'insurance',
    'chronic': 'insurance',
    'audit': 'audit',
    'settings': 'settings',
    'telegram': 'settings',
  };

  /// مفتاح الشاشة لنوع التنبيه (أو null لو مش معروف).
  static String? screenFor(String type) => screens[PushTarget.normalizeType(type)];

  /// فتح الشاشة اللي التنبيه بيتكلم عنها. بيرجع false لو مفيش شاشة مناسبة.
  static bool open(
    BuildContext context,
    PushTarget target, {
    required SessionUser user,
    ApiClient? api,
  }) {
    final key = screenFor(target.type);
    if (key == null) return false;
    final Widget? screen = switch (key) {
      'inventory' => InventoryScreen(
          inventory: InventoryRepository(),
          products: ProductRepository(),
          branches: user.branchList,
          currentBranchId: user.branchId,
          userName: user.name,
          userRole: user.role,
        ),
      'products' => ProductsScreen(repository: ProductRepository()),
      'shifts' => ShiftsScreen(
          repository: ShiftRepository(),
          userName: user.name,
          branchId: user.branchId,
        ),
      'invoices' => InvoicesScreen(returns: ReturnRepository(), userName: user.name),
      'payroll' => PayrollScreen(role: user.role),
      'insurance' => InsuranceScreen(repository: InsuranceRepository(api: api)),
      'parties' => PartiesScreen(repository: PartyRepository()),
      'branches' => BranchesScreen(role: user.role),
      'reports' => ReportsScreen(branchId: user.branchId),
      'accounting' => AccountingScreen(role: user.role, api: api),
      'audit' => AuditLogScreen(role: user.role, api: api),
      'settings' => SettingsScreen(role: user.role, userName: user.name),
      _ => null,
    };
    if (screen == null) return false;
    final navigator = appNavigatorKey.currentState;
    if (navigator == null) return false;
    navigator.push(MaterialPageRoute(builder: (_) => screen));
    return true;
  }
}
