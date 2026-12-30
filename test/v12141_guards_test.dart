import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:pharmacy_native/screens/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// بنود v1.21.41: شريط الخطأ بيختفي مع التصحيح، معرّف التثبيت في سطر LTR،
/// ورقم النسخة في شاشة الدخول.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'pharmacy',
      packageName: 'com.example.pharmacy',
      version: '1.21.41',
      buildNumber: '89',
      buildSignature: '',
    );
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(480, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: buildPharmacyTheme(), home: child));
    await tester.pump();
  }

  testWidgets('شريط الخطأ بيختفي أول ما المفتاح يتعدّل', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await pump(
        tester,
        ActivationScreen(
          settings: settings,
          reason: null,
          onActivate: ({required licenseKey, required deviceName, required serverUrl, required tenantSlug, required ownerLicense}) async =>
              throw UnimplementedError(),
          onOwnerContinue: ({required serverUrl, required deviceName}) async {},
        ));

    await tester.tap(find.text('تفعيل السيستم').last);
    await tester.pump();
    expect(find.text('أدخل اسم الجهاز/المكان'), findsWidgets, reason: 'خطأ محلي ظاهر');

    final keyField = find.byWidgetPredicate(
        (w) => w is TextField && (w.decoration?.hintText ?? '').startsWith('PHARM2'));
    await tester.enterText(keyField, 'PHARM2.test');
    await tester.pump();
    expect(find.text('أدخل اسم الجهاز/المكان'), findsNothing,
        reason: 'الشريط بيختفي مع تصحيح الحقل');
  });

  testWidgets('معرّف التثبيت في سطر LTR لوحده', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await pump(
        tester,
        ActivationScreen(
          settings: settings,
          reason: null,
          onActivate: ({required licenseKey, required deviceName, required serverUrl, required tenantSlug, required ownerLicense}) async =>
              throw UnimplementedError(),
          onOwnerContinue: ({required serverUrl, required deviceName}) async {},
        ));
    expect(find.text('معرّف التثبيت'), findsOneWidget);
    expect(find.text(settings.installId), findsOneWidget);
    final dir = tester.widget<Directionality>(find.ancestor(
      of: find.text(settings.installId),
      matching: find.byType(Directionality),
    ).first);
    expect(dir.textDirection, TextDirection.ltr);
  });

  testWidgets('زر «تغيير الصيدلية» موجود في وضع المالك كمان', (tester) async {
    var changed = 0;
    await pump(
        tester,
        LoginScreen(
          license: null,
          offlineNote: null,
          initialEmail: '',
          initialOwnerMode: true,
          ownerPending: true,
          onLogin: ({required email, required password, required pin}) async {},
          onChangePharmacy: () => changed++,
        ));
    expect(find.text('تغيير الصيدلية'), findsOneWidget);
    await tester.tap(find.text('تغيير الصيدلية'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'تغيير الصيدلية'));
    await tester.pumpAndSettle();
    expect(changed, 1);
  });

  testWidgets('رقم النسخة باين في شاشة الدخول', (tester) async {
    await pump(
        tester,
        LoginScreen(
          license: null,
          offlineNote: null,
          initialEmail: '',
          onLogin: ({required email, required password, required pin}) async {},
        ));
    expect(find.textContaining('1.21.41+89'), findsOneWidget);
  });
}
