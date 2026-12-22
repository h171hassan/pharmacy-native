import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pharmacy_native/app/app_config.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/storage.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('عنوان السيرفر في مكان واحد', () {
    test('ApiClient بياخد العنوان من AppConfig', () {
      expect(ApiClient.defaultBaseUrl, AppConfig.baseUrl);
    });

    test('العنوان مش فاضي وبيبدأ بـhttps', () {
      expect(AppConfig.baseUrl, isNotEmpty);
      expect(AppConfig.baseUrl.startsWith('https://'), isTrue);
    });

    test('العنوان الافتراضي هو عنوان كلاودفلير الجديد', () {
      expect(AppConfig.baseUrl, 'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev');
    });

    test('العنوان القديم بيتحدّث للعنوان الحالي', () {
      expect(AppConfig.migrate('https://pharmacy-system.medicalstore-pharmacy.workers.dev'),
          AppConfig.baseUrl);
    });

    test('العنوان القديم بشرطة في الآخر برضه بيتحدّث', () {
      expect(AppConfig.migrate('https://pharmacy-system.medicalstore-pharmacy.workers.dev/'),
          AppConfig.baseUrl);
    });

    test('فاضي = العنوان الحالي', () {
      expect(AppConfig.migrate(''), AppConfig.baseUrl);
      expect(AppConfig.migrate('   '), AppConfig.baseUrl);
    });

    test('سيرفر خاص بالعميل بيتسيب زي ما هو', () {
      expect(AppConfig.migrate('https://pharmacy.acme.example'), 'https://pharmacy.acme.example');
    });

    test('isLegacy بيفرّق بين القديم والخاص', () {
      expect(AppConfig.isLegacy(''), isTrue);
      expect(AppConfig.isLegacy('https://pharmacy-system.medicalstore-pharmacy.workers.dev'), isTrue);
      expect(AppConfig.isLegacy('https://my-own.example'), isFalse);
    });
  });

  group('ترحيل العنوان المحفوظ على الجهاز', () {
    test('جهاز محفوظ عليه العنوان القديم بياخد العنوان الحالي ويتحفظ', () async {
      SharedPreferences.setMockInitialValues({
        'pharm_server_url': 'https://pharmacy-system.medicalstore-pharmacy.workers.dev',
        'pharm_install_id': 'install-1',
      });
      final settings = await AppSettings.load();
      expect(settings.serverUrl, AppConfig.baseUrl);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('pharm_server_url'), AppConfig.baseUrl);
    });

    test('سيرفر العميل الخاص مبيتغيرش', () async {
      SharedPreferences.setMockInitialValues({
        'pharm_server_url': 'https://pharmacy.acme.example',
        'pharm_install_id': 'install-2',
      });
      final settings = await AppSettings.load();
      expect(settings.serverUrl, 'https://pharmacy.acme.example');
    });

    test('جهاز جديد بياخد العنوان الحالي', () async {
      final settings = await AppSettings.load();
      expect(settings.serverUrl, AppConfig.baseUrl);
    });
  });
}
