import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:pharmacy_native/screens/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// حواجز شاشات الدخول والتفعيل: مفتاح مقنّع افتراضيًا، PIN أرقام بس،
/// تحقق محلي للبريد، ومخرج من شاشة الدخول لتغيير الصيدلية.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: buildPharmacyTheme(), home: child));
    await tester.pump();
  }

  testWidgets('مفتاح الترخيص مقنّع من الأول — والعين هي اللي بتكشفه', (tester) async {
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

    final keyField = tester.widgetList<TextField>(find.byType(TextField)).firstWhere(
          (f) => (f.decoration?.hintText ?? '').startsWith('PHARM2'),
        );
    expect(keyField.obscureText, isTrue, reason: 'المفتاح يبدأ مقنّعًا');
    expect(find.byTooltip('إظهار'), findsOneWidget);
  });

  testWidgets('الـPIN بيرفض الحروف ويقف عند ٨ أرقام', (tester) async {
    await pump(
        tester,
        LoginScreen(
          license: null,
          offlineNote: null,
          initialEmail: '',
          onLogin: ({required email, required password, required pin}) async {},
        ));

    await tester.tap(find.text('الدخول بـPIN سريع'));
    await tester.pumpAndSettle();
    final pinField = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.number && w.obscureText);
    await tester.enterText(pinField, '12ab3456789');
    await tester.pump();
    final controller = tester.widget<TextField>(pinField).controller!;
    expect(controller.text, '12345678', reason: 'أرقام بس وبحد ٨');
  });

  testWidgets('بريد مش صالح بيترفض محليًا من غير أي طلب', (tester) async {
    var called = false;
    await pump(
        tester,
        LoginScreen(
          license: null,
          offlineNote: null,
          initialEmail: '',
          onLogin: ({required email, required password, required pin}) async {
            called = true;
          },
        ));
    await tester.enterText(find.byType(TextField).first, 'notanemail');
    await tester.enterText(find.byType(TextField).at(1), 'secret');
    await tester.tap(find.text('تسجيل الدخول'));
    await tester.pump();
    expect(called, isFalse);
    expect(find.text('البريد مش صالح'), findsOneWidget);
  });

  testWidgets('زر «تغيير الصيدلية» موجود في شاشة الدخول وبينادي الرجوع', (tester) async {
    var changed = 0;
    await pump(
        tester,
        LoginScreen(
          license: const LicenseStatus(raw: {}, clientName: 'صيدلية', valid: true, deviceActivated: true),
          offlineNote: null,
          initialEmail: '',
          onLogin: ({required email, required password, required pin}) async {},
          onChangePharmacy: () => changed++,
        ));
    expect(find.text('تغيير الصيدلية'), findsOneWidget);
    await tester.tap(find.text('تغيير الصيدلية'));
    await tester.pumpAndSettle();
    // بقى فيه تأكيد قبل التنفيذ (v1.21.40).
    expect(find.text('تغيير الصيدلية؟'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'تغيير الصيدلية'));
    await tester.pumpAndSettle();
    expect(changed, 1);
  });
}
