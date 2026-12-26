import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/platform_owner_repository.dart';

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'platform-desk',
      tenantSlug: '',
      httpClient: mock,
    )..sessionCookie = 'owner-session';

void main() {
  group('الحذف النهائي بيتأكد بباسورد المالك', () {
    test('بيتبعت owner_password ومفيش confirm_name', () async {
      late Map<String, dynamic> body;
      late String path;
      final repo = PlatformOwnerRepository(_client(MockClient((req) async {
        path = req.url.path;
        body = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true}), 200,
            headers: {'content-type': 'application/json'});
      })));
      await repo.purgeTenant(7, 'Str0ngPass!');
      expect(path, '/api/tenants/7/purge');
      expect(body['owner_password'], 'Str0ngPass!');
      expect(body.containsKey('confirm_name'), isFalse,
          reason: 'اسم الصيدلية مابقاش وسيلة تأكيد');
    });

    test('باسورد غلط: السيرفر بيرفض ورسالته بتوصل زي ما هي', () async {
      final repo = PlatformOwnerRepository(_client(MockClient((req) async {
        return http.Response(
            jsonEncode({'ok': false, 'error': 'باسورد المالك غير صحيح'}), 403,
            headers: {'content-type': 'application/json'});
      })));
      await expectLater(
        repo.purgeTenant(7, 'wrong'),
        throwsA(predicate((e) =>
            e is ApiException && e.status == 403 && e.message.contains('باسورد المالك غير صحيح'))),
      );
    });

    test('باسورد صح: الحذف بيتم', () async {
      var deleted = false;
      final repo = PlatformOwnerRepository(_client(MockClient((req) async {
        deleted = true;
        return http.Response(jsonEncode({'ok': true, 'purged': true}), 200,
            headers: {'content-type': 'application/json'});
      })));
      final res = await repo.purgeTenant(7, 'Str0ngPass!');
      expect(res['ok'], true);
      expect(deleted, isTrue);
    });

  });
}
