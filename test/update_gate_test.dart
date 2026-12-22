import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/update_service.dart';

/// شريط التحديث بيظهر بأرقام versionCode بس: نسختنا مساوية أو أحدث → مفيش شريط.
void main() {
  test('current=1051 وlatest=1051 → مفيش شريط', () {
    expect(UpdateService.shouldAnnounce(1051, 1051), isFalse);
  });

  test('current=1049 وlatest=1051 → شريط', () {
    expect(UpdateService.shouldAnnounce(1051, 1049), isTrue);
  });

  test('current=1052 وlatest=1051 → مفيش شريط (نسختنا أحدث)', () {
    expect(UpdateService.shouldAnnounce(1051, 1052), isFalse);
  });

  test('نسخة السيرفر ناقصة أو صفر → مفيش شريط (fail silent)', () {
    expect(UpdateService.shouldAnnounce(null, 1051), isFalse);
    expect(UpdateService.shouldAnnounce(0, 1051), isFalse);
    expect(UpdateService.shouldAnnounce(-5, 1051), isFalse);
  });

  test('نسختنا مش معروفة (0) والسيرفر معلن → شريط', () {
    expect(UpdateService.shouldAnnounce(1051, 0), isTrue);
  });

  test('رد السيرفر من غير رقم نسخة → مفيش تحديث', () {
    expect(UpdateService.parsePayload({'ok': true, 'android': {'version': '1.18.2'}}, 'android'),
        isNull);
    expect(UpdateService.parsePayload({'ok': true, 'android': {'version': '1.18.3', 'version_code': 1051}}, 'android')
        ?.build, 1051);
    expect(UpdateService.parsePayload({'ok': true}, 'android'), isNull);
  });

  test('اسم النسخة «1.18.2+1051» مع current=1051 → مخفي', () {
    // المقارنة بالرقم مش بالنص: الاسم ممكن ييجي «1.18.2+1051» أو «1.18.2» أو فيه مسافات.
    expect(UpdateService.shouldAnnounce(UpdateService.parseCode('1.18.2+1051'), 1051), isFalse);
    expect(UpdateService.shouldAnnounce(UpdateService.parseCode('1.18.2'), 1051), isFalse);
    expect(UpdateService.shouldAnnounce(UpdateService.parseCode(' 1051 '), 1051), isFalse);
    expect(UpdateService.shouldAnnounce(UpdateService.parseCode('v1052'), 1051), isTrue);
  });

  test('current=1051 وlatest=1049 → مخفي', () {
    expect(UpdateService.shouldAnnounce(1049, 1051), isFalse);
  });

  test('رقم البناء بيتقرا من نص فيه علامات', () {
    expect(UpdateService.parseCode('1051'), 1051);
    expect(UpdateService.parseCode('+1051'), 1051);
    expect(UpdateService.parseCode('1.18.2+1051'), 1051);
    expect(UpdateService.parseCode('v1051'), 1051);
    expect(UpdateService.parseCode(''), 0);
    expect(UpdateService.parseCode(null), 0);
  });

  test('الهيدرز بتعلن بس لو الرقم أكبر من نسختنا', () {
    UpdateService.currentCode = 1051;
    UpdateService.latest.value = null;
    UpdateService.captureHeaders({'x-app-latest-code': '1051', 'x-app-latest-name': '1.18.2'});
    expect(UpdateService.latest.value, isNull, reason: 'نفس النسخة → مفيش إعلان');

    UpdateService.captureHeaders({'x-app-latest-code': '1052', 'x-app-latest-name': '1.18.3'});
    expect(UpdateService.latest.value?.build, 1052);
  });
}
