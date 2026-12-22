import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/startup_router.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// تسجيل الدخول بيفضل محفوظ: الجلسة واليوزر بيتخزنوا ويتقرأوا تاني،
/// وإعادة التهيئة المحلية ماتمسحهمش.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('الجلسة بتتحفظ وتترجع بعد إغلاق التطبيق', () async {
    final settings = await AppSettings.load();
    const user = SessionUser(
        id: 7,
        name: 'حسن',
        email: 'h@example.com',
        role: 'owner',
        raw: {'id': 7, 'name': 'حسن', 'email': 'h@example.com', 'role': 'owner'});
    await settings.saveLastEmail('h@example.com');
    await settings.saveSession('cookie-123', user);

    // «إعادة فتح التطبيق» = تحميل الإعدادات من جديد.
    final reopened = await AppSettings.load();
    expect(reopened.sessionCookie, 'cookie-123');
    expect(reopened.lastEmail, 'h@example.com');
    expect(reopened.userJson?['email'], 'h@example.com');
  });

  test('إعادة التهيئة المحلية ماتمسحش الجلسة', () async {
    final settings = await AppSettings.load();
    await settings.saveSession('cookie-xyz', const SessionUser(id: 1, name: 'أ', email: 'a@b.c', role: 'owner'));

    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    await db.close();

    final after = await AppSettings.load();
    expect(after.sessionCookie, 'cookie-xyz', reason: 'الجلسة في التخزين مش في قاعدة البيانات');
  });

  test('مسح الجلسة (خروج) بيمسح الكوكي ويسيب البريد', () async {
    final settings = await AppSettings.load();
    await settings.saveLastEmail('h@example.com');
    await settings.saveSession('cookie-123', const SessionUser(id: 7, name: 'حسن', email: 'h@example.com', role: 'owner'));
    await settings.clearSession();
    final after = await AppSettings.load();
    expect(after.sessionCookie, isNull);
    expect(after.lastEmail, 'h@example.com');
  });

  test('السيرفر بيجدّد الكوكي → النسخة الجديدة بتتخزن على الجهاز', () async {
    final settings = await AppSettings.load();
    await settings.saveSession(
        'old-cookie',
        const SessionUser(
            id: 1,
            name: 'أ',
            email: 'a@b.c',
            role: 'owner',
            raw: {'id': 1, 'name': 'أ', 'email': 'a@b.c', 'role': 'owner'}));
    await settings.saveCookie('renewed-cookie');
    final after = await AppSettings.load();
    expect(after.sessionCookie, 'renewed-cookie');
    expect(after.userJson?['email'], 'a@b.c', reason: 'تجديد الكوكي مالمسش بيانات المستخدم');
  });

  test('ApiClient بيبلّغ عن الكوكي المتجدد من Set-Cookie', () async {
    String? captured;
    final client = ApiClient(baseUrl: 'https://example.test', deviceId: 'dev')
      ..sessionCookie = 'old'
      ..onSessionCookie = (c) => captured = c;
    final mock = MockClient((req) async => http.Response(
        '{"ok":true}', 200,
        headers: {'content-type': 'application/json', 'set-cookie': 'pharm_session=fresh; Path=/; HttpOnly'}));
    final c2 = ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', httpClient: mock)
      ..sessionCookie = 'old'
      ..onSessionCookie = (v) => captured = v;
    await c2.raw('GET', '/api/context');
    expect(captured, 'fresh');
    expect(client.sessionCookie, 'old');
  });

  test('الدخول بيرجع session_token في الجسم → بيتحفظ ويتبعت ككوكي', () async {
    String? saved;
    final mock = MockClient((req) async => http.Response(
        '{"ok":true,"user":{"id":3,"email":"a@b.c"},"session_token":"tok-72","token_type":"cookie","cookie_name":"pharm_session","expires_in":2592000}',
        200,
        headers: {'content-type': 'application/json'}));
    final client = ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', httpClient: mock)
      ..onSessionCookie = (c) => saved = c;
    await client.loginPassword(email: 'a@b.c', password: 'x');
    expect(client.sessionCookie, 'tok-72');
    expect(saved, 'tok-72');
  });

  test('قرار البداية: جلسة محفوظة + ترخيص سليم → الرئيسية مباشرة', () {
    expect(
      StartupRouter.decide(
        hasLocalActivation: true,
        hasSession: true,
        license: null,
        serverReachable: false,
      ),
      StartupScreen.home,
    );
  });

  test('قرار البداية: مفيش جلسة → شاشة الدخول', () {
    expect(
      StartupRouter.decide(
        hasLocalActivation: true,
        hasSession: false,
        license: null,
        serverReachable: false,
      ),
      StartupScreen.login,
    );
  });
}
