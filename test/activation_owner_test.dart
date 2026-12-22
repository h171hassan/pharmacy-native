import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/screens/activation_screen.dart';

/// شاشة التفعيل: وضع «مالك عام» مفيهوش مفتاح ترخيص خالص.
void main() {
  setUp(() {
    I18n.setFromCode('ar');
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> pump(WidgetTester tester, {
    required Future<void> Function({required String serverUrl, required String deviceName}) onOwnerContinue,
    Future<LicenseStatus> Function({
      required String licenseKey,
      required String deviceName,
      required String serverUrl,
      required String tenantSlug,
      required bool ownerLicense,
    })? onActivate,
  }) async {
    tester.view.physicalSize = const Size(1400, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: ActivationScreen(
        settings: AppSettings(
          installId: 'test-install',
          serverUrl: 'https://example.test',
          tenantSlug: '',
          deviceName: 'كاشير الفرع',
        ),
        reason: null,
        onActivate: onActivate ??
            ({
              required String licenseKey,
              required String deviceName,
              required String serverUrl,
              required String tenantSlug,
              required bool ownerLicense,
            }) async =>
                throw UnimplementedError(),
        onOwnerContinue: onOwnerContinue,
      ),
    ));
    await tester.pump();
  }

  testWidgets('«مالك عام» من غير خانة مفتاح ومن غير تحقق PHARM2', (tester) async {
    var calls = 0;
    String? url;
    String? device;
    await pump(tester, onOwnerContinue: ({required serverUrl, required deviceName}) async {
      calls++;
      url = serverUrl;
      device = deviceName;
    });

    await tester.tap(find.text('مالك عام'));
    await tester.pump();

    // مفيش خانة مفتاح ولا تحذير صيغة، وفيه سطر توضيحي وزرار «متابعة للدخول».
    expect(find.text('مفتاح الترخيص'), findsNothing);
    expect(find.text('متابعة للدخول'), findsOneWidget);
    expect(find.textContaining('من غير مفتاح ترخيص'), findsOneWidget);

    await tester.tap(find.text('متابعة للدخول'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(url, 'https://example.test');
    expect(device, 'كاشير الفرع');
    expect(find.textContaining('مفتاح الترخيص غير'), findsNothing);
  });

  testWidgets('«صيدلية» لسه بيفرض المفتاح', (tester) async {
    var calls = 0;
    await pump(tester, onOwnerContinue: ({required serverUrl, required deviceName}) async {
      calls++;
    });

    expect(find.text('مفتاح الترخيص'), findsOneWidget);
    expect(find.text('تفعيل السيستم'), findsWidgets);

    // الضغط من غير مفتاح → رسالة خطأ ومفيش نداء.
    await tester.tap(find.text('تفعيل السيستم').last);
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.textContaining('مفتاح الترخيص'), findsWidgets);
  });
}
