import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/update_service.dart';
import 'package:url_launcher/url_launcher.dart';

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://pharmacy.example.com',
      deviceId: 'test-desk-1',
      tenantSlug: 'tt03',
      httpClient: mock,
    )..sessionCookie = 'x';

void main() {
  group('التحديث بيفتح لينك التحميل في المتصفح', () {
    test('مفيش لينك من السيرفر → /download/android', () async {
      Uri? opened;
      final service = UpdateService(
        platform: 'android',
        api: _client(MockClient((req) async =>
            http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'}))),
        openUrl: (url, {LaunchMode mode = LaunchMode.platformDefault}) async {
          opened = url;
          return true;
        },
      );
      final message = await service.download(const UpdateInfo(version: '1.21.31', build: 79));
      expect(opened, isNotNull);
      expect(opened!.path, '/download/android');
      expect(opened!.host, 'pharmacy.example.com');
      expect(message, contains('المتصفح'));
    });

    test('لينك السيرفر لو موجود بيتفتح زي ما هو', () async {
      Uri? opened;
      final service = UpdateService(
        platform: 'android',
        api: _client(MockClient((req) async => http.Response('{}', 200))),
        openUrl: (url, {LaunchMode mode = LaunchMode.platformDefault}) async {
          opened = url;
          return true;
        },
      );
      await service.download(const UpdateInfo(
          version: '1.21.31', build: 79, url: 'https://cdn.example.com/app-release.apk'));
      expect(opened, Uri.parse('https://cdn.example.com/app-release.apk'));
    });

    test('ويندوز → /download/windows', () async {
      Uri? opened;
      final service = UpdateService(
        platform: 'windows',
        api: _client(MockClient((req) async => http.Response('{}', 200))),
        openUrl: (url, {LaunchMode mode = LaunchMode.platformDefault}) async {
          opened = url;
          return true;
        },
      );
      await service.download(const UpdateInfo(version: '1.21.31', build: 79));
      expect(opened!.path, '/download/windows');
    });

    test('لو المتصفح مفتحش → رسالة واضحة', () async {
      final service = UpdateService(
        platform: 'android',
        api: _client(MockClient((req) async => http.Response('{}', 200))),
        openUrl: (url, {LaunchMode mode = LaunchMode.platformDefault}) async => false,
      );
      final message = await service.download(const UpdateInfo(version: '1.21.31', build: 79));
      expect(message, contains('مش قادر أفتح لينك التنزيل'));
    });
  });

  group('صلاحيات الأندرويد', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    test('REQUEST_INSTALL_PACKAGES اتشالت من المانيفست', () {
      expect(manifest.contains('REQUEST_INSTALL_PACKAGES'), isFalse,
          reason: 'الصلاحية دي هي اللي بتخلي Play Protect يحظر التثبيت');
    });

    test('مفيش DUMP ولا أي صلاحية تثبيت/تطبيقات', () {
      expect(manifest.contains('android.permission.DUMP'), isFalse);
      expect(manifest.contains('INSTALL_PACKAGES'), isFalse);
      expect(manifest.contains('DELETE_PACKAGES'), isFalse);
    });

    test('الصلاحيات اللي لسه محتاجينها موجودة', () {
      expect(manifest.contains('android.permission.INTERNET'), isTrue);
      expect(manifest.contains('android.permission.POST_NOTIFICATIONS'), isTrue,
          reason: 'إشعارات النظام');
      expect(manifest.contains('BLUETOOTH_CONNECT'), isTrue, reason: 'طابعة بلوتوث');
    });

    test('مفيش مزوّد FileProvider متسايب من غير استخدام', () {
      expect(manifest.contains('FileProvider'), isFalse,
          reason: 'كان مستخدم لمشاركة ملف الـAPK مع المثبّت بس');
    });
  });
}
