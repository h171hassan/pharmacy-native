import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/license_key.dart';

const _sampleKey =
    'PHARM2.eyJ2IjoyLCJ0eXAiOiJjbG91ZCIsInVpZCI6IkxJQy1FOEJGRjRFRiIsImNsaWVudCI6IkRSOiBFbWFuIiwicGxhY2UiOiIiLCJwbGFuIjoibGlmZXRpbWUiLCJleHAiOiIiLCJtYXhfYnJhbmNoZXMiOjIsIm1heF91c2VycyI6NSwibWF4X2RldmljZXMiOjUsImZlYXR1cmVzIjpbXSwiaWF0IjoiMjAyNi0xMi0yMSJ9.RDwG2fWTJI8pgqSAfHMHH4ayeu_BSirdhTZxuXh3Ytb5Hw9UErQ6d-2w3OLwYSbyizPL6gUmf9Wz3nEkvRcH5Q';

void main() {
  group('LicenseKeyParser', () {
    test('accepts a full PHARM2 key and reads the payload', () {
      expect(LicenseKeyParser.validate(_sampleKey), isNull);
      final info = LicenseKeyParser.parse(_sampleKey);
      expect(info.isOfficial, isTrue);
      expect(info.uid, 'LIC-E8BFF4EF');
      expect(info.clientName, 'DR: Eman');
      expect(info.plan, 'lifetime');
    });

    test('accepts a key copied with line breaks and spaces', () {
      final messy = '  ${_sampleKey.substring(0, 40)}\n${_sampleKey.substring(40)}\n';
      expect(LicenseKeyParser.validate(messy), isNull);
      expect(LicenseKeyParser.parse(messy).normalized, _sampleKey);
    });

    test('rejects empty input', () {
      expect(LicenseKeyParser.validate(''), 'أدخل مفتاح الترخيص');
      expect(LicenseKeyParser.validate(null), 'أدخل مفتاح الترخيص');
    });

    test('rejects a truncated PHARM2 key', () {
      expect(LicenseKeyParser.validate('PHARM2.abc'), contains('ناقص'));
      expect(LicenseKeyParser.validate('PHARM2'), contains('ناقص'));
    });

    test('rejects a license uid sent as the key', () {
      final info = LicenseKeyParser.parse('LIC-E8BFF4EF');
      expect(info.isLegacyUid, isTrue);
      expect(info.isOfficial, isFalse);
    });

    test('rejects keys with illegal characters', () {
      expect(LicenseKeyParser.validate('PHARM2.abc.def!'), contains('رموز'));
    });
  });
}
