import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/startup_router.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إعادة التفعيل: كل فشل لازم يبان سببه (محلي ولا رد سيرفر)، والجهاز اللي
/// مش مفعّل مالهوش شاشة غير التفعيل حتى لو السيرفر رفض الطلب.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'pharm_install_id': 'install-abc-123',
      'pharm_tenant_slug': 'test-pharmacy',
      'pharm_device_name': 'كاشير 1',
    });
  });

  Future<AppSettings> settings() => AppSettings.load();

  Future<void> pumpScreen(
    WidgetTester tester, {
    required AppSettings s,
    Future<LicenseStatus> Function({
      required String licenseKey,
      required String deviceName,
      required String serverUrl,
      required String tenantSlug,
      required bool ownerLicense,
    })? onActivate,
  }) async {
    await tester.binding.setSurfaceSize(const Size(900, 1900));
    await tester.pumpWidget(MaterialApp(
      home: ActivationScreen(
        settings: s,
        reason: null,
        onActivate: onActivate ??
            ({
              required String licenseKey,
              required String deviceName,
              required String serverUrl,
              required String tenantSlug,
              required bool ownerLicense,
            }) async =>
                throw StateError('ماكانش المفروض يتبعت طلب'),
        onOwnerContinue: ({required String serverUrl, required String deviceName}) async {},
      ),
    ));
    await tester.pumpAndSettle();
  }

  Finder keyField() => find.byType(TextField).at(0);
  Finder deviceField() => find.byType(TextField).at(1);

  testWidgets('مفتاح فاضي: رسالة في الشاشة + سنيك بار، ومفيش أي طلب للسيرفر', (tester) async {
    final s = await settings();
    await pumpScreen(tester, s: s);

    await tester.tap(find.text('تفعيل السيستم').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // الرسالة ظاهرة مرتين: بانر جوه الشاشة وسنيك بار فوق الكيبورد.
    expect(find.textContaining('أدخل مفتاح الترخيص'), findsWidgets);
    expect(find.textContaining('مفيش طلب اتبعت للسيرفر'), findsWidgets);

    final prefs = await SharedPreferences.getInstance();
    final attempt = prefs.getString('pharm_last_activation_attempt') ?? '';
    expect(attempt.contains('محلي'), isTrue, reason: 'لازم تتسجل إن المحاولة كانت محلية');
    expect(attempt.contains('/api/license/activate'), isFalse,
        reason: 'مفيش طلب اتبعت، فالمحاولة ماتسجلش رد سيرفر');
  });

  testWidgets('اسم جهاز فاضي: بيتوقف محليًا برسالة واضحة', (tester) async {
    final s = await settings();
    await pumpScreen(tester, s: s);
    await tester.enterText(keyField(), 'PHARM2.aaaa.bbbb');
    await tester.enterText(deviceField(), '');
    await tester.pump();

    await tester.tap(find.text('تفعيل السيستم').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('أدخل اسم الجهاز'), findsWidgets);
  });

  testWidgets('رفض السيرفر 403: الحالة والرسالة زي ما هما، ومفيش تحويل لنجاح', (tester) async {
    final s = await settings();
    await pumpScreen(tester, s: s, onActivate: ({
      required String licenseKey,
      required String deviceName,
      required String serverUrl,
      required String tenantSlug,
      required bool ownerLicense,
    }) async {
      throw ApiException('وصلت لحد أجهزة التفعيل المسموح (5 أجهزة)', status: 403);
    });
    await tester.enterText(keyField(), 'PHARM2.aaaa.bbbb');
    await tester.enterText(deviceField(), 'كاشير 1');
    await tester.pump();

    await tester.tap(find.text('تفعيل السيستم').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('السيرفر رفض التفعيل'), findsWidgets);
    expect(find.textContaining('403'), findsWidgets);
    expect(find.textContaining('وصلت لحد أجهزة التفعيل'), findsWidgets);
    // المحاولة اتحفظت بتفاصيلها عشان تفضل موجودة بعد إعادة التشغيل.
    final prefs = await SharedPreferences.getInstance();
    final attempt = prefs.getString('pharm_last_activation_attempt') ?? '';
    expect(attempt.contains('POST /api/license/activate'), isTrue);
    expect(attempt.contains('403'), isTrue);
  });

  testWidgets('«تفاصيل التشخيص»: بتورّي المخزّن على الجهاز وآخر محاولة', (tester) async {
    final s = await settings();
    await pumpScreen(tester, s: s);

    await tester.tap(find.text('تفاصيل التشخيص'));
    await tester.pumpAndSettle();

    // v1.21.41: المعرّف بقى ظاهر كمان في سطر مستقل على شاشة التفعيل (LTR)،
    // فممكن يظهر أكتر من مرة — المهم إنه ظاهر ومقروء.
    expect(find.text('install-abc-123'), findsWidgets);
    expect(find.text('test-pharmacy'), findsWidgets);
    expect(find.text('كاشير 1'), findsWidgets);
    expect(find.text('مفيش محاولة لسه'), findsOneWidget);
    expect(find.text('افحص الاتصال بالسيرفر'), findsOneWidget);
  });

  group('قرار الشاشة لما السيرفر يفشل', () {
    test('جهاز مش مفعّل: التفعيل، مش شاشة خطأ', () {
      expect(StartupRouter.decideOnError(hasLocalActivation: false), StartupScreen.activation);
    });

    test('جهاز مفعّل: شاشة الخطأ زي ما هي', () {
      expect(StartupRouter.decideOnError(hasLocalActivation: true), StartupScreen.bootError);
    });
  });
}
