import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/app_prefs.dart';
import 'package:pharmacy_native/app/site_link.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/widgets/app_sidebar.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppSettings _settings({String server = 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev', String slug = ''}) =>
    AppSettings(installId: 'x', serverUrl: server, tenantSlug: slug, deviceName: 'جهاز');

void main() {
  group('لينك الصيدلية (?t=slug)', () {
    test('بيضيف t بالـslug اللي جاي من السيرفر', () {
      final url = pharmacySiteUrl(_settings(slug: 'tt03'));
      expect(url, 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev/?t=tt03');
      expect(Uri.parse(url).queryParameters['t'], 'tt03');
    });

    test('مفيش slug (حساب منصة/مالك عام) → نفس السلوك القديم من غير t', () {
      final url = pharmacySiteUrl(_settings());
      expect(url, 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev/');
      expect(Uri.parse(url).queryParameters.containsKey('t'), isFalse);
    });

    test('serverUrl من غير بروتوكول بيتظبط لـhttps', () {
      final url = pharmacySiteUrl(_settings(server: 'pharmacy.example.com', slug: 'tt03'));
      expect(url, startsWith('https://pharmacy.example.com'));
      expect(Uri.parse(url).queryParameters['t'], 'tt03');
    });

    test('سلاش زيادة في الآخر مابيتكررش', () {
      final url = pharmacySiteUrl(_settings(server: 'https://example.com///', slug: 'tt03'));
      expect(url, 'https://example.com/?t=tt03');
    });

    test('باراميترات موجودة في العنوان بتفضل موجودة', () {
      final url = pharmacySiteUrl(_settings(server: 'https://example.com/?lang=ar', slug: 'tt03'));
      final q = Uri.parse(url).queryParameters;
      expect(q['lang'], 'ar');
      expect(q['t'], 'tt03');
    });

    test('مسافات في الـslug بتتشال', () {
      final url = pharmacySiteUrl(_settings(slug: '  tt03  '));
      expect(Uri.parse(url).queryParameters['t'], 'tt03');
    });

    test('مفيش عنوان سيرفر → سلسلة فاضية (الشاشة بتقول الرسالة)', () {
      expect(pharmacySiteUrl(_settings(server: '   ')), '');
    });
  });

  testWidgets('زرار «الانتقال للموقع» بيفتح لينك الصيدلية مش السيرفر العام', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPrefs.load();
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        drawer: AppSidebar(
          user: const SessionUser(id: 2, name: 'هدى', email: 'h@example.com', role: 'cashier'),
          settings: _settings(slug: 'tt03'),
          isSuper: false,
          onLogout: () async {},
          prefs: prefs,
          openUrl: (url, {LaunchMode mode = LaunchMode.platformDefault}) async {
            opened = url;
            return true;
          },
        ),
        body: const SizedBox.shrink(),
      ),
    ));
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('الانتقال للموقع'), 200,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('الانتقال للموقع'));
    await tester.pumpAndSettle();

    expect(opened, isNotNull);
    expect(opened!.queryParameters['t'], 'tt03', reason: 'لينك الصيدلية نفسها');
    expect(opened!.host, 'pharmacy-system.medicalstore-pharmacy-eg.workers.dev');
  });

  testWidgets('حساب منصة (مفيش slug) بيفتح العنوان زي ما هو', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await AppPrefs.load();
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        drawer: AppSidebar(
          user: const SessionUser(
              id: 1, name: 'حسن', email: 'owner@example.com', role: 'owner', isSuper: true),
          settings: _settings(),
          isSuper: true,
          onLogout: () async {},
          prefs: prefs,
          openUrl: (url, {LaunchMode mode = LaunchMode.platformDefault}) async {
            opened = url;
            return true;
          },
        ),
        body: const SizedBox.shrink(),
      ),
    ));
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('الانتقال للموقع'), 200,
        scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('الانتقال للموقع'));
    await tester.pumpAndSettle();

    expect(opened, isNotNull);
    expect(opened!.queryParameters.containsKey('t'), isFalse);
  });
}
