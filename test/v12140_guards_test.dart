import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:pharmacy_native/screens/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// بنود v1.21.40 اللي بتتأكد من غير جهاز: المفتاح على ويندوز، تأكيد تغيير
/// الصيدلية، حالة وضع المالك، ورسالة PIN.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: buildPharmacyTheme(), home: child));
    await tester.pump();
  }

  testWidgets('حقل المفتاح: مقنّع بخط افتراضي (مش مونوسبيس) — ده اللي كان بيخليه فاضي على ويندوز', (tester) async {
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

    TextField keyField() => tester.widgetList<TextField>(find.byType(TextField)).firstWhere(
          (f) => (f.decoration?.hintText ?? '').startsWith('PHARM2'));

    expect(keyField().obscureText, isTrue);
    // v1.21.41: مفيش fontFamily خالص في الحالتين — خط «monospace» مش موجود
    // على ويندوز والبديل كان بيرسم فراغ فيبان الحقل فاضي.
    expect(keyField().style?.fontFamily, isNull, reason: 'مفيش خط مخصص وهو مقنّع');

    await tester.tap(find.byTooltip('إظهار'));
    await tester.pump();
    expect(keyField().obscureText, isFalse);
    expect(keyField().style?.fontFamily, isNull, reason: 'ولا لما يظهر كمان');
  });

  testWidgets('تغيير الصيدلية بيطلب تأكيد قبل ما ينفّذ', (tester) async {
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
    await tester.tap(find.text('تغيير الصيدلية'));
    await tester.pumpAndSettle();
    expect(find.text('تغيير الصيدلية؟'), findsOneWidget);
    expect(changed, 0, reason: 'مفيش تنفيذ قبل التأكيد');
    await tester.tap(find.text('رجوع'));
    await tester.pumpAndSettle();
    expect(changed, 0);
    await tester.tap(find.text('تغيير الصيدلية'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'تغيير الصيدلية'));
    await tester.pumpAndSettle();
    expect(changed, 1);
  });

  testWidgets('وضع المالك قبل الدخول: مفيش شارة «مفعّل»', (tester) async {
    await pump(
        tester,
        LoginScreen(
          license: const LicenseStatus(raw: {}, clientName: 'صيدلية', valid: true, deviceActivated: true),
          offlineNote: null,
          initialEmail: '',
          initialOwnerMode: true,
          ownerPending: true,
          onLogin: ({required email, required password, required pin}) async {},
        ));
    expect(find.text('وضع مالك — لسه ما سجلتش دخول'), findsOneWidget);
  });

  testWidgets('خطأ الدخول بيتشال أول ما البريد يتعدّل', (tester) async {
    await pump(
        tester,
        LoginScreen(
          license: null,
          offlineNote: null,
          initialEmail: '',
          onLogin: ({required email, required password, required pin}) async {},
        ));
    await tester.enterText(find.byType(TextField).first, 'notanemail');
    await tester.enterText(find.byType(TextField).at(1), 'x');
    await tester.tap(find.text('تسجيل الدخول'));
    await tester.pump();
    expect(find.text('البريد مش صالح'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'name@pharmacy.com');
    await tester.pump();
    expect(find.text('البريد مش صالح'), findsNothing);
  });
}
