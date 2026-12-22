import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/features/settings/telegram_link_screen.dart';
import 'package:pharmacy_native/widgets/telegram_link_prompt.dart';

/// مستودع إعدادات مزيّف — من غير شبكة ولا قاعدة بيانات.
class _FakeRepo extends SettingsRepository {
  _FakeRepo({
    Map<String, dynamic> settings = const {},
    this.result,
    this.failFetch = false,
  }) : _settings = Map<String, dynamic>.from(settings);

  final Map<String, dynamic> _settings;
  final TelegramTestResult? result;
  final bool failFetch;

  final List<Map<String, dynamic>> saved = [];
  int testCalls = 0;
  String? lastAction;

  @override
  Future<SettingsBundle> fetch() async {
    if (failFetch) throw Exception('network');
    return SettingsBundle(
      settings: Map<String, dynamic>.from(_settings),
      users: const [],
      branches: const [],
      warehouses: const [],
    );
  }

  @override
  Future<int> save(Map<String, dynamic> changes) async {
    saved.add(Map<String, dynamic>.from(changes));
    _settings.addAll(changes);
    return changes.length;
  }

  @override
  Future<TelegramTestResult> telegramTest({
    required String action,
    String token = '',
    String phone = '',
    String chatId = '',
  }) async {
    testCalls++;
    lastAction = action;
    final r = result;
    if (r == null) throw Exception('no fake result');
    if (r.chatId.isNotEmpty) _settings['notify_telegram_chat_id'] = r.chatId;
    return r;
  }
}

/// شاشة اختبار كبيرة عشان الصفحة كلها تترسم من غير scroll.
Future<void> _big(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1400, 2800);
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

Future<void> _pumpPrompt(WidgetTester tester, _FakeRepo repo, AppSettings settings) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: TelegramLinkPrompt(role: 'owner', settings: settings, repository: repo),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    I18n.setFromCode('ar');
    SharedPreferences.setMockInitialValues({});
  });

  group('تنبيه ربط تليجرام في اللوحة', () {
    testWidgets('بيظهر لو الحساب مش مربوط', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': ''});
      await _pumpPrompt(tester, repo, _settings());
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsOneWidget);
      expect(find.text('اربط تليجرام'), findsOneWidget);
      expect(find.text('لاحقًا'), findsOneWidget);
    });

    testWidgets('بيختفي أول ما يتربط الحساب', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': '123456'});
      await _pumpPrompt(tester, repo, _settings());
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsNothing);
    });

    testWidgets('«لاحقًا» بيخفي التنبيه وبيقفله لبقية اليوم', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': ''});
      final settings = _settings();
      await _pumpPrompt(tester, repo, settings);
      await tester.tap(find.text('لاحقًا'));
      await tester.pumpAndSettle();
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsNothing);
      expect(settings.telegramPromptDismissedToday, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pharm_tg_prompt_dismissed'), AppSettings.dayKey());
    });

    testWidgets('مقفول النهارده → مش بيظهر تاني', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': ''});
      await _pumpPrompt(tester, repo, _settings(dismissedOn: AppSettings.dayKey()));
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsNothing);
    });

    testWidgets('الوظائف اللي مش مدير مش بتشوف التنبيه', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': ''});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: TelegramLinkPrompt(role: 'cashier', settings: _settings(), repository: repo),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('اربط تليجرام'), findsNothing);
      expect(repo.testCalls, 0);
    });

    testWidgets('لو مفيش شبكة بيسكت من غير ما يزعّج', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(failFetch: true);
      await _pumpPrompt(tester, repo, _settings());
      expect(find.textContaining('اربط تليجرام عشان توصلك التنبيهات'), findsNothing);
    });

    testWidgets('«اربط تليجرام» من شاشة التفعيل بيفتح شاشة الربط بعد الدخول', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': ''});
      final settings = _settings(pending: true);
      await _pumpPrompt(tester, repo, settings);
      expect(find.byType(TelegramLinkScreen), findsOneWidget);
      expect(settings.telegramLinkPending, isFalse);
    });
  });

  group('شاشة ربط تليجرام', () {
    testWidgets('بتقول «لسه مش مربوط» وتوري الخطوات', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {'notify_telegram_chat_id': ''});
      await tester.pumpWidget(MaterialApp(
        home: TelegramLinkScreen(role: 'owner', repository: repo, settings: _settings()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('لسه مش مربوط'), findsOneWidget);
      expect(find.textContaining('خطوات الربط'), findsOneWidget);
      expect(find.textContaining('@BotFather'), findsWidgets);
      expect(find.text('اربط دلوقتي'), findsOneWidget);
    });

    testWidgets('بتقول «مربوط» لو الحساب مربوط بالفعل', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(settings: {
        'notify_telegram_chat_id': '987654',
        'notify_telegram_bot_token': '123:ABC',
        'notify_telegram_phone': '201012345678',
      });
      await tester.pumpWidget(MaterialApp(
        home: TelegramLinkScreen(role: 'owner', repository: repo, settings: _settings()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('مربوط'), findsOneWidget);
      expect(find.textContaining('987654'), findsOneWidget);
    });

    testWidgets('الربط بيحفظ الرقم والتوكن ويحوّل القناة لتليجرام', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(
        settings: {'notify_telegram_chat_id': '', 'notify_channel': 'internal'},
        result: const TelegramTestResult(
          ok: true,
          botUsername: 'pharm_test_bot',
          chatId: '555111',
          sent: true,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        home: TelegramLinkScreen(role: 'owner', repository: repo, settings: _settings()),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '201012345678');
      await tester.enterText(find.byType(TextField).last, '123456:ABC-DEF');
      await tester.tap(find.text('اربط دلوقتي'));
      await tester.pumpAndSettle();

      expect(repo.lastAction, 'test');
      expect(find.textContaining('اتربط'), findsOneWidget);
      expect(find.text('مربوط'), findsOneWidget);
      expect(repo.saved.any((c) => c['notify_telegram_phone'] == '201012345678'), isTrue);
      expect(repo.saved.any((c) => c['notify_telegram_bot_token'] == '123456:ABC-DEF'), isTrue);
      expect(repo.saved.any((c) => c['notify_channel'] == 'telegram'), isTrue);
    });

    testWidgets('القناة واتساب ما تتغيّرش لتليجرام', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(
        settings: {'notify_telegram_chat_id': '', 'notify_channel': 'whatsapp'},
        result: const TelegramTestResult(ok: true, chatId: '777888', sent: true),
      );
      await tester.pumpWidget(MaterialApp(
        home: TelegramLinkScreen(role: 'owner', repository: repo, settings: _settings()),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '201012345678');
      await tester.tap(find.text('اربط دلوقتي'));
      await tester.pumpAndSettle();
      expect(repo.saved.any((c) => c['notify_channel'] == 'telegram'), isFalse);
    });

    testWidgets('رفض السيرفر بيظهر كخطأ من غير ما يدّعي النجاح', (tester) async {
      await _big(tester);
      final repo = _FakeRepo(
        settings: {'notify_telegram_chat_id': ''},
        result: const TelegramTestResult(ok: false, error: 'توكن غلط'),
      );
      await tester.pumpWidget(MaterialApp(
        home: TelegramLinkScreen(role: 'owner', repository: repo, settings: _settings()),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '201012345678');
      await tester.tap(find.text('اربط دلوقتي'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تعذر الربط'), findsOneWidget);
      expect(find.text('لسه مش مربوط'), findsOneWidget);
      expect(find.textContaining('اتربط'), findsNothing);
    });
  });

  group('مفتاح اليوم', () {
    test('dayKey بيطلع yyyy-mm-dd', () {
      expect(AppSettings.dayKey(DateTime(2026, 1, 5)), '2026-01-05');
      expect(AppSettings.dayKey(DateTime(2026, 12, 31)), '2026-12-31');
    });
  });
}
