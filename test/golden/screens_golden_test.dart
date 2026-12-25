// لقطات الشاشات (golden tests): بترسم الشاشات كصور PNG من غير جهاز،
// عشان نراجع التباين والقص والتداخل بالعين.
//
// التشغيل: flutter test test/golden/screens_golden_test.dart --update-goldens
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/update_service.dart';
import 'package:pharmacy_native/features/accounting/accounting_screen.dart';
import 'package:pharmacy_native/data/opening_repository.dart';
import 'package:pharmacy_native/features/accounting/opening_balances_screen.dart';
import 'package:pharmacy_native/widgets/update_bar.dart';
import 'package:pharmacy_native/features/settings/audit_log_screen.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/features/settings/general_settings_screen.dart';
import 'package:pharmacy_native/features/settings/telegram_link_screen.dart';
import 'package:pharmacy_native/widgets/telegram_link_prompt.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/widgets/app_sidebar.dart';
import 'package:pharmacy_native/features/platform/platform_owner_home_screen.dart';


Future<void> _loadFonts() async {
  // HOME على لينكس/ماك، USERPROFILE على ويندوز.
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  final icons = '$home/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  for (final entry in {
    'Tajawal': ['assets/fonts/Tajawal-Regular.ttf', 'assets/fonts/Tajawal-Bold.ttf'],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }
}

Widget _wrap(Widget child, {required bool dark, required PharmPalette palette}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildPharmacyTheme(palette: palette, brightness: dark ? Brightness.dark : Brightness.light),
    builder: (context, widget) => Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(412, 915)),
        child: widget ?? const SizedBox.shrink(),
      ),
    ),
    home: child,
  );
}

void main() {
  _ownerGoldenTests();
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'pharmacy_native',
      packageName: 'pharmacy_native',
      version: '1.18.3',
      buildNumber: '1051',
      buildSignature: '',
    );
  });

  setUpAll(() async {
    await _loadFonts();
    I18n.setFromCode('ar');
  });

  // الثيمات الأربعة × الفاتح والغامق — سجل التدقيق (شاشة فيها نصوص وفلاتر كتير).
  for (final palette in PharmPalette.all) {
    for (final dark in [false, true]) {
      testWidgets('سجل التدقيق — ${palette.nameEn} ${dark ? 'غامق' : 'فاتح'}', (tester) async {
        tester.view.physicalSize = const Size(412, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_wrap(
          AuditLogScreen(api: _client(_mock(_auditPayload)), role: 'owner'),
          dark: dark,
          palette: palette,
        ));
        // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
        // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/audit_${palette.id}_${dark ? 'dark' : 'light'}.png'),
        );
      });
    }
  }

  // الحسابات × الثيمات الأربعة (فاتح/غامق)
  for (final palette in PharmPalette.all) {
    for (final dark in [false, true]) {
      testWidgets('الحسابات — ${palette.nameEn} ${dark ? 'غامق' : 'فاتح'}', (tester) async {
        tester.view.physicalSize = const Size(412, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(_wrap(
          AccountingScreen(api: _client(_mock(_accountingPayload)), role: 'owner'),
          dark: dark,
          palette: palette,
        ));
        // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
        // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/accounting_${palette.id}_${dark ? 'dark' : 'light'}.png'),
        );
      });
    }
  }

  testWidgets('شريط التحديث — فاتح وغامق', (tester) async {
    tester.view.physicalSize = const Size(412, 220);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget page(bool dark) => _wrap(
          Scaffold(
            backgroundColor: dark ? const Color(0xFF0F1614) : PharmColors.bg,
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: UpdateBar(service: _FakeUpdate(const UpdateInfo(version: '1.9.0', build: 14, url: 'https://example.com/app.zip'))),
            ),
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    await tester.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/update_light.png'));

    await tester.pumpWidget(page(true));
    await tester.pump();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/update_dark.png'));
  });

  testWidgets('شريط المزامنة والتحديث — فاتح/غامق', (tester) async {
    tester.view.physicalSize = const Size(412, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget page(bool dark) => _wrap(
          Scaffold(
            backgroundColor: dark ? const Color(0xFF0F1614) : PharmColors.bg,
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: const [
                  SyncBarPreview(),
                ],
              ),
            ),
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/bars_light.png'));

    await tester.pumpWidget(page(true));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/bars_dark.png'));
  });

  testWidgets('ربط تليجرام — فاتح/غامق', (tester) async {
    tester.view.physicalSize = const Size(412, 880);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget page(bool dark) => _wrap(
          TelegramLinkScreen(
            role: 'owner',
            repository: _GoldenSettingsRepo(),
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/telegram_light.png'));

    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/telegram_dark.png'));
  });

  testWidgets('تنبيه ربط تليجرام في اللوحة — فاتح/غامق', (tester) async {
    tester.view.physicalSize = const Size(412, 260);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget page(bool dark) => _wrap(
          Scaffold(
            backgroundColor: dark ? const Color(0xFF0F1614) : PharmColors.bg,
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: 380,
                child: TelegramLinkPrompt(
                role: 'owner',
                settings: AppSettings(
                  installId: 'golden-device',
                  serverUrl: 'https://example.test',
                  tenantSlug: 'test-pharmacy',
                  deviceName: 'test-desk',
                ),
                repository: _GoldenSettingsRepo(),
                ),
              ),
            ),
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/telegram_prompt_light.png'));

    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/telegram_prompt_dark.png'));
  });

  testWidgets('شاشة التفعيل — فاتح/غامق', (tester) async {
    tester.view.physicalSize = const Size(412, 1180);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Widget page(bool dark) => _wrap(
          ActivationScreen(
            settings: AppSettings(
              installId: 'golden-device',
              serverUrl: 'https://example.test',
              tenantSlug: '',
              deviceName: 'كاشير الفرع الرئيسي',
            ),
            reason: null,
            onActivate: ({
              required String licenseKey,
              required String deviceName,
              required String serverUrl,
              required String tenantSlug,
              required bool ownerLicense,
            }) async =>
                throw UnimplementedError(),
            onOwnerContinue: ({required String serverUrl, required String deviceName}) async {},
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/activation_light.png'));

    await tester.pumpWidget(page(true));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/activation_dark.png'));
  });

  testWidgets('الواجهة بالإنجليزي — مفيش أي نص عربي ظاهر', (tester) async {
    tester.view.physicalSize = const Size(412, 1180);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    I18n.setFromCode('en');

    final arabic = RegExp(r'[\u0600-\u06FF]');
    void assertNoArabic(String screen) {
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((t) => t.isNotEmpty && arabic.hasMatch(t))
          .toList();
      expect(texts, isEmpty, reason: '$screen فيها نص عربي في الوضع الإنجليزي: $texts');
    }

    await tester.pumpWidget(_wrap(
      ActivationScreen(
        settings: AppSettings(
          installId: 'golden-device',
          serverUrl: 'https://example.test',
          tenantSlug: '',
          deviceName: 'Main counter',
        ),
        reason: null,
        onActivate: ({
          required String licenseKey,
          required String deviceName,
          required String serverUrl,
          required String tenantSlug,
          required bool ownerLicense,
        }) async =>
            throw UnimplementedError(),
        onOwnerContinue: ({required String serverUrl, required String deviceName}) async {},
      ),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    assertNoArabic('شاشة التفعيل');

    await tester.pumpWidget(_wrap(
      TelegramLinkScreen(
        role: 'owner',
        repository: _GoldenSettingsRepo(),
      ),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    await tester.pumpAndSettle();
    assertNoArabic('شاشة ربط تليجرام');

    I18n.setFromCode('ar');
  });

  testWidgets('سجل التدقيق — فاتح', (tester) async {
    tester.view.physicalSize = const Size(412, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(
      AuditLogScreen(api: _client(_mock(_auditPayload)), role: 'owner'),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/audit_light.png'));
  });

  testWidgets('سجل التدقيق — غامق', (tester) async {
    tester.view.physicalSize = const Size(412, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(
      AuditLogScreen(api: _client(_mock(_auditPayload)), role: 'owner'),
      dark: true,
      palette: PharmPalette.all.first,
    ));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/audit_dark.png'));
  });

  testWidgets('الحسابات العامة — فاتح', (tester) async {
    tester.view.physicalSize = const Size(412, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(
      AccountingScreen(api: _client(_mock(_accountingPayload)), role: 'owner'),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    // الثيم بيتغيّر بأنيميشن (200ms) والنص الموروث بيتحرك بعده؛ لازم نستقر
    // قبل التقاط الصورة عشان ماتتسجلش ألوان الثيم القديم.
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/accounting_light.png'));
  });

  testWidgets('شاشة الأرصدة الافتتاحية — فاتح/غامق', (tester) async {
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const openingPayload = {
      'ok': true,
      'as_of': '2026-12-23',
      'posted': {'id': 7, 'code': 'JE-TEST-0900', 'entry_date': '2026-12-23'},
      'proposed': [
        {'account_code': '1010', 'name': 'النقدية والخزنة', 'debit': 1060, 'credit': 0},
        {'account_code': '1020', 'name': 'البنك والمحافظ', 'debit': 500, 'credit': 0},
        {'account_code': '3010', 'name': 'أرصدة افتتاحية / رأس المال', 'debit': 0, 'credit': 1560},
      ],
      'no_cost_items': [
        {'id': 2079, 'name': 'صنف بلا تكلفة', 'qty': 30, 'value': 0},
      ],
      'detail': {
        'inventory': {'stock_cost': 385, 'ledger': 385, 'opening': 0},
        'cash': {'counted': 1000, 'ledger': -60, 'opening': 1060},
        'bank': {'counted': 500, 'ledger': 0, 'opening': 500},
      },
      'equity': 1560,
      'totals': {'debit': 1560, 'credit': 1560},
    };

    Widget page(bool dark) => _wrap(
          OpeningBalancesScreen(
            // تاريخ ثابت: اللقطة كانت بتتغير لما التاريخ يتغيّر (منتصف الليل).
            initialDate: DateTime(2026, 12, 23),
            repository: OpeningRepository(api: _client(_mock((path) => openingPayload))),
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/opening_light.png'));

    await tester.pumpWidget(page(true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpAndSettle();
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/opening_dark.png'));
  });

}

/// معاينة شريط المزامنة بحالة «فيه عمليات مستنية» بدون أي شبكة.
class SyncBarPreview extends StatelessWidget {
  const SyncBarPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: PharmColors.warn.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PharmColors.warn.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          const Icon(Icons.cloud_upload_outlined, size: 18, color: PharmColors.warn),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('3 عملية مستنية المزامنة',
                    style: TextStyle(fontSize: 12, color: PharmColors.warn, fontWeight: FontWeight.w600)),
                Text('آخر مزامنة 4:48 م', style: TextStyle(fontSize: 12, color: PharmColors.warn)),
              ],
            ),
          ),
          TextButton(onPressed: () {}, child: const Text('زامن دلوقتي', style: TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}

// ===== شاشات بتقرا من السيرفر — بنعملها mock عشان تثبت وناخد لقطة =====

MockClient _mock(Map<String, dynamic> Function(String path) handler) {
  return MockClient((request) async {
    final body = handler(request.url.path);
    return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  });
}

ApiClient _client(MockClient client) =>
    ApiClient(baseUrl: 'https://example.test', deviceId: 'golden-device', httpClient: client);

Map<String, dynamic> _auditPayload(String path) => {
      'ok': true,
      'total': 3,
      'limit': 50,
      'offset': 0,
      'users': [
        {'id': 1007, 'name': 'مستخدم تطوير'},
        {'id': 1008, 'name': 'أحمد كاشير'},
      ],
      'branches': [
        {'id': 1003, 'name': 'الفرع الرئيسي'},
        {'id': 1004, 'name': 'فرع اختبار التطبيق'},
      ],
      'actions': ['login', 'sale', 'transfer_reject'],
      'rows': [
        {
          'id': 1,
          'created_at': '2026-12-22 15:18:37',
          'user_name': 'أحمد كاشير',
          'role': 'cashier',
          'branch_name': 'فرع اختبار التطبيق',
          'branch_id': 1004,
          'action': 'transfer_reject',
          'entity': 'transfers',
          'details': 'الكمية مش متاحة',
        },
        {
          'id': 2,
          'created_at': '2026-12-22 15:10:02',
          'user_name': 'مستخدم تطوير',
          'role': 'manager',
          'branch_name': 'الفرع الرئيسي',
          'branch_id': 1003,
          'action': 'sale',
          'entity': 'sales',
          'details': 'TESTPHARMA-000070 · 84.00',
        },
        {
          'id': 3,
          'created_at': '2026-12-22 15:07:58',
          'user_name': 'مستخدم تطوير',
          'role': 'manager',
          'branch_name': 'الفرع الرئيسي',
          'branch_id': 1003,
          'action': 'login',
          'entity': 'users',
          'details': 'manager',
        },
      ],
    };

/// مستودع إعدادات مزيّف للقطات — من غير شبكة ولا قاعدة بيانات (عشان الشاشة تستقر).
class _GoldenSettingsRepo extends SettingsRepository {
  _GoldenSettingsRepo({Map<String, dynamic> settings = const {}})
      : _settings = Map<String, dynamic>.from(settings);

  final Map<String, dynamic> _settings;

  @override
  Future<SettingsBundle> fetch() async => SettingsBundle(
        settings: Map<String, dynamic>.from(_settings),
        users: const [],
        branches: const [],
        warehouses: const [],
      );

  @override
  Future<TelegramLinkStatus> telegramLinkStatus() async => TelegramLinkStatus(
        linked: _settings['linked'] == true,
        botUsername: 'pharmacy_test_bot',
        botConfigured: true,
      );

  @override
  Future<TelegramLinkCode> createTelegramLinkCode() async => const TelegramLinkCode(
        code: 'LOCALGOLDEN1234567890',
        botUsername: 'pharmacy_test_bot',
        startUrl: 'https://t.me/pharmacy_test_bot?start=LOCALGOLDEN1234567890',
      );

  @override
  Future<void> unlinkTelegramAccount() async {}
}

Map<String, dynamic> _accountingPayload(String path) => {
      'ok': true,
      'accounts': [
        {'code': '1000', 'name': 'الأصول', 'type': 'asset'},
        {'code': '2000', 'name': 'الخصوم', 'type': 'liability'},
        {'code': '4000', 'name': 'الإيرادات', 'type': 'revenue'},
      ],
      'trial': [
        {'code': '1000', 'name': 'الأصول', 'type': 'asset', 'debit': 2538.70, 'credit': 0, 'balance': 2538.70},
        {'code': '4000', 'name': 'الإيرادات', 'type': 'revenue', 'debit': 0, 'credit': 2538.70, 'balance': 2538.70},
      ],
      'entries': [
        {
          'id': 1,
          'code': 'JE-6-MXYTVPP9-709',
          'entry_date': '2026-12-22',
          'description': 'فاتورة بيع TESTPHARMA-000070',
          'ref': 'TESTPHARMA-000070',
        },
      ],
    
};


class _FakeUpdate extends UpdateService {
  _FakeUpdate(this.info);
  final UpdateInfo info;

  @override
  Future<UpdateInfo?> check({bool respectDismissed = true}) async => info;

}

// ===== واجهة المالك + السايدبار على عرض 360 =====
void _ownerGoldenTests() {
  Map<String, dynamic> summary() => {
        'ok': true,
        'stats': {
          'total': 9,
          'active': 5,
          'expired': 2,
          'expiring_soon': 1,
          'pending_activation': 1,
          'disabled': 1,
        },
        'rows': [
          {'id': 1, 'name': 'صيدلية أ', 'slug': 'a', 'plan': 'pro', 'users_n': 3, 'devices_n': 2},
        ],
      };

  testWidgets('واجهة المالك — 360 فاتح/غامق', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final prefs = await AppPrefs.load();
    Widget page(bool dark) => _wrap(
          PlatformOwnerHomeScreen(
            user: const SessionUser(
                id: 1, name: 'حسن', email: 'owner@example.com', role: 'owner', isSuper: true),
            settings: AppSettings(
                installId: 'golden',
                serverUrl: 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev',
                tenantSlug: '',
                deviceName: 'جهاز المالك'),
            api: ApiClient(
              baseUrl: 'https://example.test',
              deviceId: 'dev',
              tenantSlug: '',
              httpClient: MockClient((r) async => http.Response(jsonEncode(summary()), 200,
                  headers: {'content-type': 'application/json; charset=utf-8'})),
            ),
            prefs: prefs,
            onLogout: () async {},
          ),
          dark: dark,
          palette: PharmPalette.all.first,
        );

    await tester.pumpWidget(page(false));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/owner_home_360_light.png'));

    await tester.pumpWidget(page(true));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/owner_home_360_dark.png'));
  });

  testWidgets('سايدبار حساب صيدلية — 360 فاتح', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(
      Scaffold(
        appBar: AppBar(title: const Text('نظام إدارة الصيدلية')),
        drawer: AppSidebar(
          user: const SessionUser(id: 2, name: 'هدى', email: 'huda@example.com', role: 'cashier'),
          settings: AppSettings(
              installId: 'golden',
              serverUrl: 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev',
              tenantSlug: 'tt03',
              deviceName: 'كاشير'),
          isSuper: false,
          onLogout: () async {},
          shortcuts: [
            SidebarShortcut(label: 'الكاشير (POS)', icon: Icons.point_of_sale_outlined, onTap: (_) {}),
            SidebarShortcut(label: 'الفواتير والمرتجعات', icon: Icons.receipt_long_outlined, onTap: (_) {}),
            SidebarShortcut(label: 'المخزون والتحويلات', icon: Icons.inventory_2_outlined, onTap: (_) {}),
            SidebarShortcut(label: 'التقارير والجرد', icon: Icons.insights_outlined, onTap: (_) {}),
          ],
        ),
        body: const SizedBox.shrink(),
      ),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    await tester.pumpAndSettle();
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/sidebar_pharmacy_360.png'));
  });

  testWidgets('السايدبار — زرار «الإعدادات العامة» ظاهر — 360 فاتح', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_wrap(
      Scaffold(
        appBar: AppBar(title: const Text('نظام إدارة الصيدلية')),
        drawer: AppSidebar(
          user: const SessionUser(id: 2, name: 'هدى', email: 'huda@example.com', role: 'cashier'),
          settings: AppSettings(
              installId: 'golden',
              serverUrl: 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev',
              tenantSlug: 'tt03',
              deviceName: 'كاشير'),
          isSuper: false,
          onLogout: () async {},
          shortcuts: [
            SidebarShortcut(label: 'الكاشير (POS)', icon: Icons.point_of_sale_outlined, onTap: (_) {}),
            SidebarShortcut(label: 'الفواتير والمرتجعات', icon: Icons.receipt_long_outlined, onTap: (_) {}),
            SidebarShortcut(label: 'المخزون والتحويلات', icon: Icons.inventory_2_outlined, onTap: (_) {}),
            SidebarShortcut(label: 'التقارير والجرد', icon: Icons.insights_outlined, onTap: (_) {}),
          ],
        ),
        body: const SizedBox.shrink(),
      ),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    await tester.pumpAndSettle();
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('الإعدادات العامة'), 120,
        scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/sidebar_settings_tile_360.png'));
  });

  testWidgets('الإعدادات العامة — 360 فاتح', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final prefs = await AppPrefs.load();
    await tester.pumpWidget(_wrap(
      GeneralSettingsScreen(
        prefs: prefs,
        settings: AppSettings(
            installId: 'golden',
            serverUrl: 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev',
            tenantSlug: 'tt03',
            deviceName: 'كاشير'),
      ),
      dark: false,
      palette: PharmPalette.all.first,
    ));
    await tester.pumpAndSettle();
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/general_settings_360.png'));
  });
}
