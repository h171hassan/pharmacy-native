import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';
import 'package:pharmacy_native/screens/login_screen.dart';

/// بنود v1.21.42: دخول المالك بـPIN، رسالة PIN مش كلمة مرور، العنوان الفرعي
/// و«آخر محاولة» بعد إعادة التشغيل، عنوان سيرفر واحد، وتذييل النسخة RTL.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    I18n.setFromCode('ar');
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'pharmacy',
      packageName: 'com.example.pharmacy',
      version: '1.21.42',
      buildNumber: '4101',
      buildSignature: '',
    );
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(520, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(theme: buildPharmacyTheme(), home: child));
    await tester.pump();
  }

  Finder fieldWithHint(String hint) => find.byWidgetPredicate(
      (w) => w is TextField && (w.decoration?.hintText ?? '') == hint);

  group('دخول المالك بـPIN', () {
    testWidgets('الـPIN بيروح للـPIN مش لكلمة مرور فاضية', (tester) async {
      String? gotPin;
      String? gotPassword;
      String? gotEmail;
      String? gotServer;
      await pump(
          tester,
          LoginScreen(
            license: null,
            initialOwnerMode: true,
            initialServerUrl: 'https://saved.example',
            offlineNote: null,
            initialEmail: '',
            onLogin: ({required email, required password, required pin}) async {},
            onOwnerLogin: ({required serverUrl, required email, required password, required pin}) async {
              gotServer = serverUrl;
              gotEmail = email;
              gotPassword = password;
              gotPin = pin;
            },
          ));

      // خانة السيرفر بتفتح على المحفوظ، مش على الافتراضي.
      final serverField = tester.widget<TextField>(fieldWithHint('https://…'));
      expect(serverField.controller?.text, 'https://saved.example');

      await tester.tap(find.text('الدخول بـPIN سريع'));
      await tester.pump();
      await tester.enterText(fieldWithHint('name@pharmacy.com'), 'owner@pharmacy.test');
      await tester.enterText(fieldWithHint('••••'), '1234');
      await tester.pump();
      await tester.tap(find.text('دخول المالك').last);
      await tester.pump();

      expect(gotPin, '1234', reason: 'الـPIN لازم يتبعت');
      expect(gotPassword, isEmpty, reason: 'مفيش كلمة مرور في وضع PIN');
      expect(gotEmail, 'owner@pharmacy.test');
      expect(gotServer, 'https://saved.example');
    });

    testWidgets('خطأ PIN قصير بيقول PIN وبيختفي مع أول تصحيح', (tester) async {
      var calls = 0;
      await pump(
          tester,
          LoginScreen(
            license: null,
            initialOwnerMode: true,
            offlineNote: null,
            initialEmail: '',
            onLogin: ({required email, required password, required pin}) async {},
            onOwnerLogin: ({required serverUrl, required email, required password, required pin}) async {
              calls++;
            },
          ));

      await tester.tap(find.text('الدخول بـPIN سريع'));
      await tester.pump();
      await tester.enterText(fieldWithHint('name@pharmacy.com'), 'owner@pharmacy.test');
      await tester.enterText(fieldWithHint('••••'), '12');
      await tester.pump();
      await tester.tap(find.text('دخول المالك').last);
      await tester.pump();

      expect(find.text('الـPIN من ٤ لـ٨ أرقام'), findsOneWidget);
      expect(calls, 0, reason: 'التحقق المحلي بيمنع الطلب');

      // التصحيح بيشيل الشريط فورًا — من غير ما يحتاج ضغطة تانية.
      await tester.enterText(fieldWithHint('••••'), '123');
      await tester.pump();
      expect(find.text('الـPIN من ٤ لـ٨ أرقام'), findsNothing);
    });
  });

  group('تذييل النسخة', () {
    testWidgets('جملة النسخة مش بتتفرض عليها LTR', (tester) async {
      await pump(
          tester,
          LoginScreen(
            license: null,
            offlineNote: null,
            initialEmail: '',
            onLogin: ({required email, required password, required pin}) async {},
          ));

      final versionTexts = tester
          .widgetList<Text>(find.byType(Text))
          .where((t) => (t.data ?? '').startsWith('نسخة التطبيق'))
          .toList();
      expect(versionTexts, isNotEmpty);
      expect(versionTexts.first.textDirection, isNull,
          reason: 'فرض LTR على جملة عربية بيعكس ترتيب الكلمات');
      expect(versionTexts.first.data, contains('\u20661.21.42+4101\u2069'),
          reason: 'الرقم معزول LTR جوه جملة RTL');
    });
  });

  group('شاشة التفعيل بعد إعادة التشغيل', () {
    Future<void> pumpActivation(WidgetTester tester, {String? reason, String savedAttempt = ''}) async {
      SharedPreferences.setMockInitialValues({
        if (savedAttempt.isNotEmpty) 'pharm_last_activation_attempt': savedAttempt,
      });
      final settings = await AppSettings.load();
      await pump(
          tester,
          ActivationScreen(
            settings: settings,
            reason: reason,
            onActivate: ({required licenseKey, required deviceName, required serverUrl, required tenantSlug, required ownerLicense}) async =>
                throw UnimplementedError(),
            onOwnerContinue: ({required serverUrl, required deviceName}) async {},
          ));
    }

    testWidgets('سبب جاي مع التشغيل ما يبقاش العنوان الفرعي', (tester) async {
      await pumpActivation(tester, reason: 'الترخيص المحفوظ مش سليم');
      expect(find.text('الترخيص المحفوظ مش سليم'), findsNothing);
      expect(find.text('اختار الصيدلية، وأدخل مفتاح الترخيص واسم الجهاز عشان تفعّل السيستم.'),
          findsOneWidget);
    });

    testWidgets('«آخر محاولة» المحفوظة ما تتعرضش قبل محاولة جديدة', (tester) async {
      await pumpActivation(tester, savedAttempt: 'محاولة من جلسة فاتت');
      expect(find.textContaining('آخر محاولة:'), findsNothing);
    });
  });

  group('حزمة v1.21.42', () {
    test('رقم واحد للنسخة: pubspec هو المصدر', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final line = pubspec.split('\n').firstWhere((l) => l.startsWith('version:'));
      final value = line.split(':')[1].trim();
      // NAME+CODE — والاتنين بيتستخدموا زي ما هما على أندرويد وويندوز.
      expect(RegExp(r'^\d+\.\d+\.\d+\+\d+$').hasMatch(value), isTrue, reason: value);
      final code = int.parse(value.split('+')[1]);
      expect(code, greaterThan(4101), reason: 'رقم البناء لازم يزيد عن v1.21.42');
    });

    test('أندرويد مبيحسبش رقم تاني (4000 + run_number اتشال)', () {
      final wf = File('.github/workflows/build-android.yml').readAsStringSync();
      expect(wf.contains('4000 +'), isFalse);
      expect(wf.contains('github.run_number'), isFalse);
      expect(wf.contains(r'CODE="${VERSION#*+}"'), isTrue);
    });

    test('أسماء الملفات بفاصل واحد في الاتنين', () {
      final apk = File('.github/workflows/build-android.yml').readAsStringSync();
      final zip = File('.github/workflows/build-windows.yml').readAsStringSync();
      expect(apk.contains('pharmacy-native-\$NAME-\$CODE.apk'), isTrue);
      expect(zip.contains(r'"pharmacy-native-windows-$namePart-$codePart.zip"'), isTrue);
    });

    test('الـReadme عربي بس وبيذكر مكتبات VC++ الستة', () {
      final readme = File('.github/windows/اقرا-قبل-التشغيل.txt').readAsStringSync();
      expect(readme.contains('English summary'), isFalse);
      for (final dll in const [
        'MSVCP140.dll',
        'MSVCP140_1.dll',
        'MSVCP140_2.dll',
        'VCRUNTIME140.dll',
        'VCRUNTIME140_1.dll',
        'CONCRT140.dll',
      ]) {
        expect(readme.contains(dll), isTrue, reason: 'الـReadme لازم يذكر $dll');
      }
      final wf = File('.github/workflows/build-windows.yml').readAsStringSync();
      expect(wf.contains('foreach (\$must in \$needed)'), isTrue,
          reason: 'البناء بيتحقق من الستة مش تلاتة');
    });
  });
}
