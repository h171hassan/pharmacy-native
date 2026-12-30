import 'dart:io';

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

    test('أي عنوان مش هو الرسمي بيتبدّل بالرسمي (عنوان واحد بس)', () {
      expect(AppConfig.migrate('https://pharmacy.acme.example'), AppConfig.baseUrl);
      expect(AppConfig.migrate('http://localhost:8787'), AppConfig.baseUrl);
    });

    test('العنوان الرسمي بشرطة في الآخر بيفضل هو هو من غير شرطة', () {
      expect(AppConfig.migrate('${AppConfig.baseUrl}/'), AppConfig.baseUrl);
    });

    test('isLegacy: الرسمي بس هو اللي مش قديم', () {
      expect(AppConfig.isLegacy(''), isTrue);
      expect(AppConfig.isLegacy('https://pharmacy-system.medicalstore-pharmacy.workers.dev'), isTrue);
      expect(AppConfig.isLegacy('https://my-own.example'), isTrue);
      expect(AppConfig.isLegacy(AppConfig.baseUrl), isFalse);
      expect(AppConfig.isLegacy('${AppConfig.baseUrl}/'), isFalse);
    });
  });

  group('عنوان واحد بس مكتوب في كود التطبيق', () {
    test('كود lib مافيهوش غير عنوان workers.dev واحد', () {
      final hits = <String>[];
      final root = Directory('lib');
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        // مسار بنفس الشكل على كل الأنظمة: ويندوز بيرجّع \\ في المسار.
        if (text.contains('.workers.dev')) hits.add(f.path.replaceAll('\\', '/'));
      }
      // مكان واحد بس: app_config.dart. مفيش قايمة عناوين قديمة ولا عنوان
      // مكتوب تاني في أي شاشة.
      expect(hits, ['lib/app/app_config.dart']);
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
      expect(prefs.getBool('pharm_server_host_migrated'), isTrue);
    });

    test('عنوان غريب محفوظ على جهاز لسه ما اترحّلش بيتبدّل بالرسمي مرة واحدة', () async {
      SharedPreferences.setMockInitialValues({
        'pharm_server_url': 'https://pharmacy.acme.example',
        'pharm_install_id': 'install-2',
      });
      final settings = await AppSettings.load();
      expect(settings.serverUrl, AppConfig.baseUrl);
    });

    test('عنوان المالك اللي اتكتب بعد الترحيل بيفضل زي ما هو بعد إعادة التشغيل', () async {
      SharedPreferences.setMockInitialValues({
        'pharm_server_url': 'https://pharmacy.acme.example',
        'pharm_install_id': 'install-3',
        'pharm_server_host_migrated': true,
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
