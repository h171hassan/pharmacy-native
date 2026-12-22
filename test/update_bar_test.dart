import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/data/update_service.dart';
import 'package:pharmacy_native/widgets/update_bar.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// خدمة تحديث مزيّفة للاختبار.
class _FakeService extends UpdateService {
  _FakeService(this.info);

  final UpdateInfo? info;
  int dismissCount = 0;

  @override
  Future<UpdateInfo?> check({bool respectDismissed = true}) async => info;

  @override
  Future<void> dismiss(UpdateInfo info) async {
    dismissCount++;
  }

  @override
  Future<String> download(UpdateInfo info) async => 'اتفتح لينك التنزيل في المتصفح';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'pharmacy_native',
      packageName: 'pharmacy_native',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  setUp(() {
    I18n.setFromCode('ar');
    // نسخة التطبيق في الاختبار = 1، فإعلان 14 يبان.
    UpdateService.currentCode = 1;
    UpdateService.latest.value = null;
  });

  testWidgets('شريط التحديث بيظهر بالنسخة الجديدة وزرار تنزيل', (tester) async {
    final service = _FakeService(const UpdateInfo(version: '1.9.0', build: 14, url: 'https://example.com/app.zip'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: UpdateBar(service: service))));
    await tester.pumpAndSettle();

    expect(find.textContaining('1.9.0+14'), findsOneWidget);
    expect(find.textContaining('تحديث جديد متاح'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('«لاحقًا» بيخفي الشريط وبيعمل dismiss للنسخة', (tester) async {
    final service = _FakeService(const UpdateInfo(version: '1.9.0', build: 14, url: 'https://example.com/app.zip'));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: UpdateBar(service: service))));
    await tester.pumpAndSettle();

    await tester.tap(find.text('لاحقًا'));
    await tester.pump();

    expect(service.dismissCount, 1);
    expect(find.textContaining('تحديث جديد متاح'), findsNothing);
  });

  testWidgets('مفيش تحديث → مفيش شريط', (tester) async {
    final service = _FakeService(null);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: UpdateBar(service: service))));
    await tester.pumpAndSettle();

    expect(find.textContaining('تحديث جديد متاح'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  group('قراءة رد /api/app/version', () {
    test('ويندوز بياخد نسخة ولينك ويندوز', () {
      final info = UpdateService.parsePayload({
        'ok': true,
        'android': {'version': '1.9.0', 'version_code': 14, 'url': 'https://example.com/app.apk', 'configured': true},
        'windows': {'version': '1.9.0', 'version_code': 14, 'url': 'https://example.com/app.zip', 'configured': true},
      }, 'windows');
      expect(info, isNotNull);
      expect(info!.url, 'https://example.com/app.zip');
      expect(UpdateService.isNewer(info.label, '1.7.0+12'), isTrue);
    });

    test('لو windows = null → مفيش تحديث على ويندوز', () {
      final info = UpdateService.parsePayload({
        'ok': true,
        'android': {'version': '1.9.0', 'url': 'https://example.com/app.apk', 'configured': true},
        'windows': null,
      }, 'windows');
      expect(info, isNull);
    });

    test('أندرويد بياخد نسخة ولينك أندرويد', () {
      final info = UpdateService.parsePayload({
        'ok': true,
        'android': {'version': '1.9.0', 'version_code': 14, 'url': 'https://example.com/app.apk', 'configured': true},
        'windows': null,
      }, 'android');
      expect(info!.url, 'https://example.com/app.apk');
    });
  });
}
