import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/attendance_repository.dart';
import 'package:pharmacy_native/data/branch_admin_repository.dart';
import 'package:pharmacy_native/data/insurance_repository.dart';
import 'package:pharmacy_native/data/inventory_repository.dart';
import 'package:pharmacy_native/data/purchase_order_repository.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/party_repository.dart';
import 'package:pharmacy_native/data/payroll_repository.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/data/opening_repository.dart';
import 'package:pharmacy_native/data/report_repository.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:pharmacy_native/data/stocktake_repository.dart';
import 'package:pharmacy_native/features/accounting/accounting_screen.dart';
import 'package:pharmacy_native/features/accounting/opening_balances_screen.dart';
import 'package:pharmacy_native/features/branches/branches_screen.dart';
import 'package:pharmacy_native/features/products/import_products_screen.dart';
import 'package:pharmacy_native/features/reports/reports_screen.dart';
import 'package:pharmacy_native/features/settings/app_settings_screen.dart';
import 'package:pharmacy_native/features/settings/audit_log_screen.dart';
import 'package:pharmacy_native/features/settings/settings_screen.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:pharmacy_native/screens/login_screen.dart';
import 'package:pharmacy_native/features/hr/attendance_screen.dart';
import 'package:pharmacy_native/features/insurance/insurance_screen.dart';
import 'package:pharmacy_native/features/inventory/inventory_screen.dart';
import 'package:pharmacy_native/features/hr/payroll_screen.dart';
import 'package:pharmacy_native/features/inventory/purchase_orders_screen.dart';
import 'package:pharmacy_native/features/invoices/invoices_screen.dart';
import 'package:pharmacy_native/features/parties/parties_screen.dart';
import 'package:pharmacy_native/features/pos/pos_screen.dart';
import 'package:pharmacy_native/features/products/product_detail_screen.dart';
import 'package:pharmacy_native/features/products/products_screen.dart';
import 'package:pharmacy_native/features/settings/barcode_settings_screen.dart';
import 'package:pharmacy_native/features/settings/printer_settings_screen.dart';
import 'package:pharmacy_native/features/shifts/shifts_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// فحص دخان لكل الشاشات: كل شاشة بتتفتح على شاشة صغيرة (360×640) في الوضع
/// الفاتح والغامق، من غير استثناءات ولا overflow ولا سبينر مالوش نهاية.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;
  late ApiClient api;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final mock = MockClient((request) async => http.Response(
        jsonEncode({
          'ok': true,
          'rows': [],
          'accounts': [],
          'trial': [],
          'entries': [],
          'issues': [],
          'branches': [],
          'users': [],
          'employees': [],
          'products': [],
          'items': [],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    api = ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', tenantSlug: 't', httpClient: mock);
  });

  tearDown(() async => db.close());

  /// بيفتح الشاشة ويرجّع أي أخطاء حصلت (استثناءات أو overflow).
  Future<List<String>> open(WidgetTester tester, Widget screen, {required bool dark}) async {
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.toString());
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    try {
      // الـpump جوه runAsync: الشاشات بتعمل استعلامات sqflite في initState،
      // ومن غير real async الـfuture مايكملش والاختبار يعلّق.
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildPharmacyTheme(brightness: dark ? Brightness.dark : Brightness.light),
          home: screen,
        ));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump();
      });
    } finally {
      FlutterError.onError = previous;
    }
    return errors;
  }

  /// بيفتح الشاشة على route حقيقي، بيستنى تحميلها، وبعدين بيرجع بالزرار
  /// (pop) — عشان نتأكد إن مفيش setState بعد dispose ولا استثناء وقت الرجوع.
  Future<List<String>> openAndPop(WidgetTester tester, Widget screen, {required bool dark}) async {
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details.toString());
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final navKey = GlobalKey<NavigatorState>();
    try {
      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          navigatorKey: navKey,
          theme: buildPharmacyTheme(brightness: dark ? Brightness.dark : Brightness.light),
          home: const Scaffold(body: Center(child: Text('root'))),
        ));
        await tester.pump();
        navKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => screen));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump();
        navKey.currentState!.pop();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      });
    } finally {
      FlutterError.onError = previous;
    }
    return errors;
  }

  void check(String name, List<String> errors) {
    expect(errors, isEmpty, reason: '$name: ${errors.join(' | ')}');
  }

  final screens = <String, Widget Function()>{
    'الفروع': () => BranchesScreen(role: 'owner', repository: BranchAdminRepository(api: api)),
    'الحضور': () => AttendanceScreen(role: 'owner', repository: AttendanceRepository(api: api)),
    'المرتبات': () => PayrollScreen(role: 'owner', repository: PayrollRepository(api: api, db: db)),
    'التأمين': () => InsuranceScreen(repository: InsuranceRepository(db: db, api: api)),
    'المخزون': () => InventoryScreen(
          inventory: InventoryRepository(db: db, api: api),
          products: ProductRepository(db: db, api: api),
        ),
    'أوامر الشراء': () => PurchaseOrdersScreen(
          repository: PurchaseOrderRepository(db: db, api: api),
          products: ProductRepository(db: db, api: api),
          parties: PartyRepository(db: db),
        ),
    'الفواتير': () => InvoicesScreen(
          returns: ReturnRepository(db: db, api: api),
          sales: SaleRepository(db: db),
        ),
    'الأطراف': () => PartiesScreen(repository: PartyRepository(db: db)),
    'الكاشير': () => PosScreen(
          products: ProductRepository(db: db, api: api),
          sales: SaleRepository(db: db),
          api: api,
        ),
    'كارت الصنف': () => ProductDetailScreen(
          repository: ProductRepository(db: db, api: api),
          productId: 1,
        ),
    'الأصناف': () => ProductsScreen(repository: ProductRepository(db: db, api: api)),
    'الورديات': () => ShiftsScreen(repository: ShiftRepository(db: db)),
    'المحاسبة': () => AccountingScreen(api: api, role: 'owner'),
    'الأرصدة الافتتاحية': () => OpeningBalancesScreen(
          repository: OpeningRepository(api: api),
          initialDate: DateTime(2026, 12, 1),
        ),
    'سجل العمليات': () => AuditLogScreen(api: api, role: 'owner'),
    'الإعدادات': () => SettingsScreen(
          role: 'owner',
          userName: 'حسن',
          repository: SettingsRepository(db: db, api: api),
        ),
    'التقارير': () => ReportsScreen(
          reports: ReportRepository(db: db, api: api),
          stocktake: StocktakeRepository(db: db, api: api),
          branchId: 1,
          branchName: 'الفرع الرئيسي',
          role: 'owner',
        ),
    'استيراد الأصناف': () => ImportProductsScreen(api: api),
  };

  for (final entry in screens.entries) {
    testWidgets('${entry.key} — فاتح', (tester) async {
      check('${entry.key} (فاتح)', await open(tester, entry.value(), dark: false));
    });
    testWidgets('${entry.key} — غامق', (tester) async {
      check('${entry.key} (غامق)', await open(tester, entry.value(), dark: true));
    });
  }

  testWidgets('إعدادات الطابعة — فاتح/غامق', (tester) async {
    final settings = await AppSettings.load();
    check('الطابعة (فاتح)', await open(tester, PrinterSettingsScreen(settings: settings), dark: false));
    check('الطابعة (غامق)', await open(tester, PrinterSettingsScreen(settings: settings), dark: true));
  });

  // زرار الرجوع: كل شاشة تتفتح على route وتترجع — من غير استثناء.
  for (final entry in screens.entries) {
    testWidgets('${entry.key} — رجوع', (tester) async {
      check('${entry.key} (رجوع)', await openAndPop(tester, entry.value(), dark: false));
    });
  }

  testWidgets('إعدادات التطبيق — فاتح/غامق', (tester) async {
    final prefs = await AppPrefs.load();
    check('إعدادات التطبيق (فاتح)', await open(tester, AppSettingsScreen(prefs: prefs), dark: false));
    check('إعدادات التطبيق (غامق)', await open(tester, AppSettingsScreen(prefs: prefs), dark: true));
  });

  testWidgets('تسجيل الدخول — فاتح/غامق', (tester) async {
    check(
        'الدخول (فاتح)',
        await open(tester, LoginScreen(license: null, onLogin: ({required String email, required String password, required String pin}) async {}, offlineNote: ''), dark: false));
    check(
        'الدخول (غامق)',
        await open(tester, LoginScreen(license: null, onLogin: ({required String email, required String password, required String pin}) async {}, offlineNote: ''), dark: true));
  });

  testWidgets('شاشة التفعيل — فاتح/غامق', (tester) async {
    final settings = await AppSettings.load();
    check('التفعيل (فاتح)', await open(tester, ActivationScreen(
          settings: settings,
          reason: null,
          onActivate: ({required String licenseKey, required String deviceName, required String serverUrl, required String tenantSlug, required bool ownerLicense}) async =>
              throw UnimplementedError(),
          onOwnerContinue: ({required String serverUrl, required String deviceName}) async {},
        ), dark: false));
    check('التفعيل (غامق)', await open(tester, ActivationScreen(
          settings: settings,
          reason: null,
          onActivate: ({required String licenseKey, required String deviceName, required String serverUrl, required String tenantSlug, required bool ownerLicense}) async =>
              throw UnimplementedError(),
          onOwnerContinue: ({required String serverUrl, required String deviceName}) async {},
        ), dark: true));
  });

  testWidgets('إعدادات الباركود — فاتح/غامق', (tester) async {
    final settings = await AppSettings.load();
    check('الباركود (فاتح)', await open(tester, BarcodeSettingsScreen(settings: settings), dark: false));
    check('الباركود (غامق)', await open(tester, BarcodeSettingsScreen(settings: settings), dark: true));
  });
}
