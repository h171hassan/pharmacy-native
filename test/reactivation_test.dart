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

  test('إعادة تفعيل نفس الجهاز: رد 200 كامل → نجاح، وبيظهر عدد الأجهزة', () async {
    final api = client({
      'ok': true,
      'reactivated': true,
      'device_activated': true,
      'activations': 5,
      'max_devices': 5,
      'license': {
        'activated': true,
        'valid': true,
        'expired': false,
        'device_activated': true,
        'device_activation_required': false,
        'effective_status': 'active',
        'client_name': 'صيدلية الاختبار',
        'slug': 'test-pharmacy',
      },
    });
    final lic = await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'test-desk-1');
    expect(lic.deviceReady, isTrue);
    expect(lic.activations, 5);
    expect(lic.maxDevices, 5);
    expect(lic.clientName, 'صيدلية الاختبار');
  });

  test('حد الأجهزة (403 من غير code): سبب السيرفر بيظهر، ومش بيتحول لنجاح حتى لو صيدلية تانية مفعّلة',
      () async {
    // /api/license/status بيرجّع ترخيص سليم لجهاز تاني مفعّل — ومع كده الرفض
    // لازم يفضل رفض، لأن الجهاز ده مش المفروض يتفعّل.
    final api = client(
      {'ok': false, 'error': 'وصلت لحد أجهزة التفعيل المسموح (5 أجهزة) — شيل جهاز الأول'},
      postStatus: 403,
      status: {
        'activated': true,
        'valid': true,
        'expired': false,
        'device_activated': true,
        'device_activation_required': false,
      },
    );
    try {
      await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'test-desk-2');
      fail('المفروض يرفض بحد الأجهزة');
    } on ApiException catch (e) {
      expect(e.message, contains('حد أجهزة التفعيل'));
      expect(e.status, 403);
    }
  });

  test('اشتراك منتهي (402 من غير code): نص السيرفر بالحرف', () async {
    final api = client(
      {'ok': false, 'error': 'انتهت صلاحية هذا الترخيص — اطلب مفتاح تجديد جديد من المالك'},
      postStatus: 402,
      status: {'activated': true, 'valid': false, 'expired': true, 'device_activated': false},
    );
    try {
      await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'desk');
      fail('المفروض يرفض');
    } on ApiException catch (e) {
      expect(e.message, contains('انتهت صلاحية هذا الترخيص'));
      expect(e.status, 402);
    }
  });

  test('401 محتاج رابط الصيدلية (login_required): بيظهر نصه', () async {
    final api = client(
      {'ok': false, 'error': 'افتح رابط صيدليتك الأول', 'code': 'login_required'},
      postStatus: 401,
    );
    try {
      await api.activate(licenseKey: 'PHARM2-TEST', deviceName: 'desk');
      fail('المفروض يرفض');
    } on ApiException catch (e) {
      expect(e.message, contains('رابط صيدليتك'));
      expect(e.code, 'login_required');
    }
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
