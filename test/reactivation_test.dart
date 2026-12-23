import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إعادة التفعيل: نفس الجهاز أو جهاز جديد، مع حد الأجهزة في الخطة.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ApiClient client(Map<String, dynamic> post, {Map<String, dynamic>? status, int postStatus = 200}) {
    return ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'install-123',
      tenantSlug: 'test-pharmacy',
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/license/activate') {
          return http.Response(jsonEncode(post), postStatus,
              headers: {'content-type': 'application/json'});
        }
        if (request.url.path == '/api/license/status') {
          return http.Response(jsonEncode(status ?? const {'ok': true}), 200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
      }),
    );
  }

  test('إعادة تفعيل جهاز مسجل: رد مختصر من السيرفر مايبقاش فشل — بنقرا حالة الترخيص الرسمية',
      () async {
    // الرد بيرجع {ok:true} بس (مفيش كائن ترخيص) — ده اللي كان بيطلع «فشل التفعيل».
    final api = client(
      {'ok': true, 'already_activated': true},
      status: {
        'activated': true,
        'valid': true,
        'expired': false,
        'device_activated': true,
        'device_activation_required': false,
        'plan': 'pharmacy',
        'client_name': 'صيدلية الاختبار',
        'slug': 'test-pharmacy',
      },
    );
    final lic = await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'test-desk-1');
    expect(lic.deviceReady, isTrue);
    expect(lic.clientName, 'صيدلية الاختبار');
  });

  test('حد الأجهزة: سبب السيرفر بيظهر بالحرف بدل رسالة عامة', () async {
    final api = client(
      {
        'ok': false,
        'license': {
          'activated': true,
          'valid': true,
          'expired': false,
          'device_activated': false,
          'device_activation_required': true,
        }
      },
      status: {
        'activated': true,
        'valid': true,
        'expired': false,
        'device_activated': false,
        'device_activation_required': true,
        'message': 'وصلت للحد الأقصى للأجهزة (٣ أجهزة) — اشيل جهاز الأول.',
      },
    );
    try {
      final lic = await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'test-desk-2');
      fail('المفروض يرفض — رجع: ready=${lic.deviceReady} msg=${lic.message}');
    } on ApiException catch (e) {
      expect(e.message, contains('الأقصى للأجهزة'));
    }
  });

  test('تفعيل ناجح من أول مرة: الترخيص جاهز على طول', () async {
    final api = client({
      'ok': true,
      'license': {
        'activated': true,
        'valid': true,
        'expired': false,
        'device_activated': true,
        'device_activation_required': false,
        'client_name': 'صيدلية النور',
        'slug': 'nour',
      }
    });
    final lic = await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'desk-1');
    expect(lic.deviceReady, isTrue);
    expect(lic.slug, 'nour');
  });

  test('إعادة التفعيل بتسيب اسم الجهاز والصيدلية كقيمة مبدئية، وبتشيل الترخيص والجلسة',
      () async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await settings.saveServer(url: 'https://example.test', tenant: 'test-pharmacy', device: 'test-desk-1');
    await settings.saveLicense(LicenseStatus.fromJson(const {
      'activated': true,
      'valid': true,
      'device_activated': true,
      'device_activation_required': false,
    }));
    await settings.saveSession('cookie-x', null);
    await settings.saveLastEmail('dev@test-pharmacy.com');

    await settings.clearActivation();

    final after = await AppSettings.load();
    expect(after.licenseJson, isNull);
    expect(after.sessionCookie, isNull);
    expect(after.lastEmail, '');
    // القيم المبدئية بتفضل عشان نفس الجهاز ماياخدش مكان جديد على السيرفر.
    expect(after.deviceName, 'test-desk-1');
    expect(after.tenantSlug, 'test-pharmacy');
    expect(after.installId, settings.installId);
  });
}
