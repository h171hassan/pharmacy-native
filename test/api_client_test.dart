import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';

void main() {
  test('license status parses the server payload', () async {
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev-1',
      tenantSlug: 'demo',
      httpClient: MockClient((req) async {
        expect(req.url.toString(), 'https://example.test/api/license/status?t=demo');
        expect(req.headers['x-device-id'], 'dev-1');
        return http.Response(
          jsonEncode({
            'ok': true,
            'license': {
              'valid': true,
              'activated': true,
              'device_activated': true,
              'client_name': 'صيدلية تجريبية',
              'plan': 'lifetime',
              'expires_at': '',
              'effective_status': 'active',
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final lic = await api.licenseStatus();
    expect(lic.valid, isTrue);
    expect(lic.clientName, 'صيدلية تجريبية');
    expect(lic.planLabel, 'مدى الحياة');
    expect(lic.expiryLabel, 'دائم');
  });

  test('device_activation_required surfaces the license payload', () async {
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev-1',
      tenantSlug: 'demo',
      httpClient: MockClient((req) async => http.Response(
            jsonEncode({
              'ok': false,
              'error': 'لازم تفعّل السيستم على الجهاز ده أولًا',
              'code': 'device_activation_required',
              'license': {'valid': false, 'device_activation_required': true, 'client_name': 'صيدلية تجريبية'}
            }),
            403,
            headers: {'content-type': 'application/json; charset=utf-8'},
          )),
    );
    try {
      await api.bootstrap();
      fail('expected ApiException');
    } on ApiException catch (e) {
      expect(e.needsDeviceActivation, isTrue);
      expect(e.license?.clientName, 'صيدلية تجريبية');
    }
  });

  test('activate sends license_key, install_id, device_name and tenant', () async {
    late Map<String, dynamic> sent;
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev-9',
      tenantSlug: 'demo',
      httpClient: MockClient((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'ok': true,
            'device_activated': true,
            'license': {'valid': true, 'device_activated': true, 'client_name': 'صيدلية تجريبية', 'plan': 'lifetime'}
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final lic = await api.activate(licenseKey: 'PHARM2.a.b', deviceName: 'كاشير');
    expect(sent['license_key'], 'PHARM2.a.b');
    expect(sent['install_id'], 'dev-9');
    expect(sent['device_name'], 'كاشير');
    expect(sent['tenant_slug'], 'demo');
    expect(lic.valid, isTrue);
  });

  test('login stores the pharm_session cookie and bootstrap uses it', () async {
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev-1',
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/login') {
          return http.Response(jsonEncode({'ok': true, 'user': {'name': 'مستخدم'}}), 200, headers: {
            'content-type': 'application/json; charset=utf-8',
            'set-cookie': 'pharm_session=abc123; Path=/; HttpOnly; Secure; Max-Age=2592000',
          });
        }
        expect(req.headers['cookie'], 'pharm_session=abc123');
        return http.Response(
          jsonEncode({'ok': true, 'user': {'name': 'مستخدم اختبار'}, 'settings': {'pharmacy_name': 'صيدلية تجريبية'}}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    await api.loginPassword(email: 'a@b.c', password: 'x');
    expect(api.sessionCookie, 'abc123');
    final boot = await api.bootstrap();
    expect(boot['ok'], isTrue);
  });

  test('wrong password surfaces the server message', () async {
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev-1',
      httpClient: MockClient((req) async => http.Response(
            jsonEncode({'ok': false, 'error': 'البريد أو كلمة المرور غير صحيحة'}),
            401,
            headers: {'content-type': 'application/json; charset=utf-8'},
          )),
    );
    try {
      await api.loginPassword(email: 'a@b.c', password: 'wrong');
      fail('expected ApiException');
    } on ApiException catch (e) {
      expect(e.message, 'البريد أو كلمة المرور غير صحيحة');
      expect(e.status, 401);
    }
  });
}
