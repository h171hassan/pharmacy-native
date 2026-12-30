import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/input_rules.dart';

/// قواعد التحقق المحلية: الحقل يرفض الغلط قبل أي طلب للسيرفر.
void main() {
  test('عنوان الخادم: بس http/https وبمضيف صالح', () {
    expect(InputRules.serverUrlError('https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev'), isNull);
    expect(InputRules.serverUrlError('http://localhost:8080'), isNull);
    expect(InputRules.serverUrlError('not a url'), isNotNull);
    expect(InputRules.serverUrlError('ftp://example.com'), isNotNull);
    expect(InputRules.serverUrlError(''), isNotNull);
    expect(InputRules.serverUrlError('https://'), isNotNull);
    expect(InputRules.serverUrlError('https://nodot'), isNotNull);
    expect(InputRules.serverUrlError('https://exa mple.com'), isNotNull);
  });

  test('البريد: تحقق محلي قبل السيرفر', () {
    expect(InputRules.emailError('name@pharmacy.com'), isNull);
    expect(InputRules.emailError('notanemail'), isNotNull);
    expect(InputRules.emailError('a@b'), isNotNull);
    expect(InputRules.emailError('a@@b.com'), isNotNull);
    expect(InputRules.emailError('a b@c.com'), isNotNull);
    expect(InputRules.emailError('a@b..com'), isNotNull);
    expect(InputRules.emailError(''), isNotNull);
  });

  test('الـPIN: أرقام بس من ٤ لـ٨', () {
    expect(InputRules.pinError('1234'), isNull);
    expect(InputRules.pinError('12345678'), isNull);
    expect(InputRules.pinError('123'), isNotNull);
    expect(InputRules.pinError('123456789'), isNotNull);
    expect(InputRules.pinError('12ab'), isNotNull);
    expect(InputRules.pinError(''), isNotNull);
  });

  test('تنضيف الـPIN أثناء الكتابة: أرقام وبحد ٨', () {
    expect(InputRules.sanitizePin('12ab34'), '1234');
    expect(InputRules.sanitizePin('1234567890'), '12345678');
    expect(InputRules.sanitizePin('١٢٣٤'), '');
  });

  test('اسم الجهاز: مطلوب وبحد ٦٠ حرف', () {
    expect(InputRules.deviceNameError('كاشير الفرع الرئيسي'), isNull);
    expect(InputRules.deviceNameError(''), contains('أدخل اسم الجهاز'));
    expect(InputRules.deviceNameError('x' * 61), isNotNull);
    expect(InputRules.deviceNameError('x' * 60), isNull);
  });
}
