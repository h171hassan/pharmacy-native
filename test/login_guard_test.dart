import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/login_guard.dart';

void main() {
  test('حساب من نفس الصيدلية بيدخل', () {
    expect(LoginGuard.matchesTenant('test-pharmacy', 'test-pharmacy'), isTrue);
  });

  test('حساب من صيدلية تانية بيترفض', () {
    expect(LoginGuard.matchesTenant('dr-eman', 'test-pharmacy'), isFalse);
  });

  test('ترخيص مالك عام مش بيربط صيدلية', () {
    expect(LoginGuard.matchesTenant('anything', ''), isTrue);
  });

  test('رسالة 401 بتوضح إن الحساب مش تابع للصيدلية', () {
    final msg = LoginGuard.unauthorizedMessage('test-pharmacy');
    expect(msg, contains('مش تابع للصيدلية'));
    expect(msg, contains('test-pharmacy'));
  });

  test('رسالة 401 من غير صيدلية مفعّلة بتبقى الرسالة العادية', () {
    expect(LoginGuard.unauthorizedMessage(''), 'البريد أو كلمة المرور غير صحيحة');
  });

  test('استخراج slug من رد bootstrap', () {
    final slug = LoginGuard.tenantSlugFromBootstrap({
      'ok': true,
      'tenant': {'id': 6, 'slug': 'test-pharmacy', 'name': 'Test'}
    });
    expect(slug, 'test-pharmacy');
    expect(LoginGuard.tenantSlugFromBootstrap({'ok': true}), '');
  });
}
