import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/features/settings/telegram_link_screen.dart';
import 'package:pharmacy_native/widgets/telegram_link_prompt.dart';

class _FakeRepo extends SettingsRepository {
  _FakeRepo({
    TelegramLinkStatus status = const TelegramLinkStatus(linked: false, botUsername: 'pharmacy_test_bot', botConfigured: true),
    this.code = const TelegramLinkCode(
      code: 'ABC123XYZ987ABC123XY',
      botUsername: 'pharmacy_test_bot',
      startUrl: 'https://t.me/pharmacy_test_bot?start=ABC123XYZ987ABC123XY',
      expiresAt: '2030-01-01 00:10:00',
    ),
    this.fail = false,
  }) : status = status;

  TelegramLinkStatus status;
  final TelegramLinkCode code;
  final bool fail;
  int statusCalls = 0;
  int createCalls = 0;
  int unlinkCalls = 0;

  @override
  Future<TelegramLinkStatus> telegramLinkStatus() async {
    statusCalls++;
    if (fail) throw Exception('network');
    return status;
  }

  @override
  Future<TelegramLinkCode> createTelegramLinkCode() async {
    createCalls++;
    if (fail) throw Exception('network');
    return code;
  }

  @override
  Future<void> unlinkTelegramAccount() async {
    unlinkCalls++;
    status = const TelegramLinkStatus(linked: false, botUsername: 'pharmacy_test_bot', botConfigured: true);
  }
}

Future<void> _big(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1100, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

AppSettings _settings({bool pending = false, String dismissedOn = ''}) => AppSettings(
      installId: 'test-install',
      serverUrl: 'https://example.com',
      tenantSlug: 'test-pharmacy',
      deviceName: 'test-desk',
      telegramLinkPending: pending,
      telegramPromptDismissedOn: dismissedOn,
    );

Future<void> _pumpPrompt(WidgetTester tester, _FakeRepo repo, AppSettings settings, {String role = 'cashier'}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: TelegramLinkPrompt(role: role, settings: settings, repository: repo)),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pumpScreen(WidgetTester tester, _FakeRepo repo, {String role = 'cashier'}) async {
  await tester.pumpWidget(MaterialApp(
    home: TelegramLinkScreen(role: role, repository: repo, settings: _settings()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    I18n.setFromCode('ar');
    SharedPreferences.setMockInitialValues({});
  });

  group('ربط تليجرام لكل مستخدم', () {
    testWidgets('الكاشير يقدر يشوف صفحة الربط من غير صلاحية إعدادات المدير', (tester) async {
      await _big(tester);
      await _pumpScreen(tester, _FakeRepo(), role: 'cashier');
      expect(find.text('حسابك مش مربوط'), findsOneWidget);
      expect(find.text('أنشئ كود ربط مؤقت'), findsOneWidget);
      expect(find.textContaining('توكن بوت'), findsNothing);
      expect(find.textContaining('Chat ID'), findsNothing);
    });

    testWidgets('يظهر كود السيرفر المؤقت وزر البوت بعد طلبه', (tester) async {
      await _big(tester);
      final repo = _FakeRepo();
      await _pumpScreen(tester, repo);
      await tester.tap(find.text('أنشئ كود ربط مؤقت'));
      await tester.pumpAndSettle();
      expect(repo.createCalls, 1);
      expect(find.text('ABC123XYZ987ABC123XY'), findsOneWidget);
      expect(find.text('افتح البوت في تليجرام'), findsOneWidget);
      expect(find.textContaining('فحص الحالة يدوي فقط'), findsOneWidget);
    });

    testWidgets('إعادة التحقق تقرأ الحالة مرة واحدة فقط، من غير polling', (tester) async {
      await _big(tester);
      final repo = _FakeRepo();
      await _pumpScreen(tester, repo);
      expect(repo.statusCalls, 1);
      await tester.tap(find.text('أنشئ كود ربط مؤقت'));
      await tester.pumpAndSettle();
      expect(repo.createCalls, 1);
      repo.status = const TelegramLinkStatus(linked: true, botUsername: 'pharmacy_test_bot', botConfigured: true);
      await tester.tap(find.text('بدأت البوت؟ تحقق من الربط'));
      await tester.pumpAndSettle();
      expect(repo.statusCalls, 2);
      expect(find.text('حسابك مربوط'), findsOneWidget);
      expect(find.text('افصل حساب تليجرام'), findsOneWidget);
    });

    testWidgets('يمكن فصل الربط بتأكيد المستخدم', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(status: const TelegramLinkStatus(linked: true, botUsername: 'pharmacy_test_bot', botConfigured: true));
      await _pumpScreen(tester, repo);
      await tester.tap(find.text('افصل حساب تليجرام'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('افصل الربط'));
      await tester.pumpAndSettle();
      expect(repo.unlinkCalls, 1);
      expect(find.text('حسابك مش مربوط'), findsOneWidget);
    });

    testWidgets('ما يظهرش زر الكود لو البوت مش مضبوط على السيرفر', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(status: const TelegramLinkStatus(linked: false, botConfigured: false));
      await _pumpScreen(tester, repo);
      final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'أنشئ كود ربط مؤقت'));
      expect(button.onPressed, isNull);
      expect(find.textContaining('مش مفعّل على السيرفر'), findsOneWidget);
    });

    testWidgets('التنبيه يظهر لكل دور لما مفيش ربط', (tester) async {
      await _big(tester);
      final repo = _FakeRepo();
      await _pumpPrompt(tester, repo, _settings(), role: 'cashier');
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsOneWidget);
      expect(find.text('اربط تليجرام'), findsOneWidget);
    });

    testWidgets('التنبيه يختفي عند الربط ويتقفل لبقية اليوم عند التأجيل', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(status: const TelegramLinkStatus(linked: true, botConfigured: true));
      await _pumpPrompt(tester, repo, _settings());
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      repo.status = const TelegramLinkStatus(linked: false, botConfigured: true);
      final settings = _settings();
      await _pumpPrompt(tester, repo, settings);
      await tester.tap(find.text('لاحقًا'));
      await tester.pumpAndSettle();
      expect(settings.telegramPromptDismissedToday, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pharm_tg_prompt_dismissed'), AppSettings.dayKey());
    });

    testWidgets('لو الحالة محفوظة كتأجيل لليوم ما يظهرش التنبيه تاني', (tester) async {
      await _big(tester);
      final repo = _FakeRepo();
      await _pumpPrompt(tester, repo, _settings(dismissedOn: AppSettings.dayKey()));
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsNothing);
      expect(repo.statusCalls, 0);
    });
  });
}
