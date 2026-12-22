import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:pharmacy_native/app/push_router.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:pharmacy_native/data/push_service.dart';

void main() {
  group('قراءة هدف الإشعار', () {
    test('نص بسيط = نوع بس', () {
      final t = PushTarget.parse('shortage');
      expect(t, isNotNull);
      expect(t!.type, 'shortage');
      expect(t.id, isEmpty);
    });

    test('نوع:معرّف', () {
      final t = PushTarget.parse('transfer:42');
      expect(t!.type, 'transfer');
      expect(t.id, '42');
    });

    test('JSON كامل بالعنوان والنص', () {
      final t = PushTarget.parse(jsonEncode({
        'type': 'low-stock',
        'id': 58,
        'title': 'نواقص',
        'body': 'فيتامين د 50000',
      }));
      expect(t!.type, 'low_stock');
      expect(t.id, '58');
      expect(t.title, 'نواقص');
      expect(t.body, 'فيتامين د 50000');
    });

    test('JSON بايظ بيرجع للقراءة كنص', () {
      final t = PushTarget.parse('{مش JSON: 12');
      expect(t, isNotNull);
    });

    test('فاضي أو null = مفيش هدف', () {
      expect(PushTarget.parse(null), isNull);
      expect(PushTarget.parse('   '), isNull);
      expect(PushTarget.fromData(const {}), isNull);
    });

    test('بيانات FCM بمفاتيح بديلة (kind / entity_id)', () {
      final t = PushTarget.fromData({'kind': 'Shift Variance', 'entity_id': '9'});
      expect(t!.type, 'shift_variance');
      expect(t.id, '9');
    });

    test('توحيد النوع', () {
      expect(PushTarget.normalizeType('Low-Stock'), 'low_stock');
      expect(PushTarget.normalizeType(' shift variance '), 'shift_variance');
    });
  });

  group('تحويل نوع التنبيه لشاشة', () {
    test('الأنواع المعروفة', () {
      expect(PushRouter.screenFor('shortage'), 'inventory');
      expect(PushRouter.screenFor('transfers'), 'inventory');
      expect(PushRouter.screenFor('shift-variance'), 'shifts');
      expect(PushRouter.screenFor('expiry'), 'inventory');
      expect(PushRouter.screenFor('claim'), 'insurance');
      expect(PushRouter.screenFor('payroll'), 'payroll');
      expect(PushRouter.screenFor('audit'), 'audit');
      expect(PushRouter.screenFor('telegram'), 'settings');
    });

    test('نوع مش معروف = مفيش شاشة', () {
      expect(PushRouter.screenFor('whatever'), isNull);
      expect(PushRouter.screenFor(''), isNull);
    });
  });

  _pendingTests();

  group('تسجيل توكن الجهاز على السيرفر', () {
    test('بيبعت التوكن والمنصة ومعرّف الجهاز على /api/device-token', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(jsonEncode({'ok': true}), 200,
            headers: {'content-type': 'application/json'});
      });
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'device-123', httpClient: client);

      final ok = await PushService.instance.uploadToken(api, 'fcm-token-abc');

      expect(ok, isTrue);
      expect(captured.url.path, PushService.tokenPath);
      expect(captured.method, 'POST');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['token'], 'fcm-token-abc');
      expect(body['device_id'], 'device-123');
      expect(body['platform'], isIn(['android', 'windows', 'other']));
    });

    test('توكن فاضي = مش بنبعت حاجة', () async {
      var called = false;
      final client = MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      });
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'd', httpClient: client);
      expect(await PushService.instance.uploadToken(api, '  '), isFalse);
      expect(called, isFalse);
    });

    test('فشل السيرفر مش بيرمي استثناء', () async {
      final client = MockClient((request) async => http.Response('boom', 500));
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'd', httpClient: client);
      expect(await PushService.instance.uploadToken(api, 'tok'), isFalse);
    });
  });
}

void _pendingTests() {
  group('تنبيهات ويندوز المعلّقة (polling)', () {
    test('قراءة القائمة من أشكال مختلفة', () {
      expect(
        PushService.parsePending({
          'items': [
            {'type': 'shortage', 'id': 58, 'title': 'نواقص', 'body': 'فيتامين د'},
            'transfer:42',
            {'kind': 'unknown_thing'},
            'bad::payload',
          ],
        }).map((t) => t.toString()).toList(),
        ['shortage:58', 'transfer:42', 'unknown_thing', 'bad::payload'],
      );
      expect(PushService.parsePending(const {}), isEmpty);
      expect(PushService.parsePending({'items': 'مش ليستة'}), isEmpty);
      expect(PushService.parsePending({'rows': [{'type': 'payroll'}]}).single.type, 'payroll');
    });

    test('بيسأل المسار الصح وبياخد التوكن من الجهاز', () async {
      late Uri url;
      final client = MockClient((request) async {
        url = request.url;
        return http.Response(jsonEncode({'ok': true, 'items': const []}), 200,
            headers: {'content-type': 'application/json'});
      });
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'dev-9', httpClient: client);
      final service = PushService.instance;
      service.debugMarkStarted(true);
      await service.pollPending(api);
      service.debugMarkStarted(false);

      expect(url.path, PushService.pendingPath);
      expect(url.queryParameters['device_id'], 'dev-9');
    });

    test('نفس التنبيه مبيتكررش', () async {
      var call = 0;
      final client = MockClient((request) async {
        call++;
        return http.Response(
            jsonEncode({
              'ok': true,
              'items': [
                {'type': 'shortage', 'id': 'repeat-1', 'title': 'نواقص', 'body': 'x'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'});
      });
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'd', httpClient: client);
      final service = PushService.instance;
      service.debugMarkStarted(true);
      final first = await service.pollPending(api);
      final second = await service.pollPending(api);
      service.debugMarkStarted(false);

      expect(call, 2);
      expect(first.length, 1);
      expect(second, isEmpty);
    });

    test('فشل الشبكة بيتجاهل بهدوء', () async {
      final client = MockClient((request) async => http.Response('boom', 500));
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'd', httpClient: client);
      final service = PushService.instance;
      service.debugMarkStarted(true);
      expect(await service.pollPending(api), isEmpty);
      service.debugMarkStarted(false);
    });

    test('لو الخدمة مش شغالة مفيش أي طلب', () async {
      var called = false;
      final client = MockClient((request) async {
        called = true;
        return http.Response('{}', 200);
      });
      final api = ApiClient(baseUrl: 'https://example.test', deviceId: 'd', httpClient: client);
      expect(await PushService.instance.pollPending(api), isEmpty);
      expect(called, isFalse);
    });
  });

  group('عنوان ونص الرسالة (data-only)', () {
    test('بياخد من data الأول', () {
      final message = RemoteMessage(data: const {
        'title': 'نواقص',
        'body': 'فيتامين د 50000',
        'type': 'shortage',
      });
      expect(PushService.titleOf(message), 'نواقص');
      expect(PushService.bodyOf(message), 'فيتامين د 50000');
      expect(PushTarget.fromData(message.data)!.type, 'shortage');
    });

    test('لو data فاضية بيرجع للـnotification وبعدها لعنوان افتراضي', () {
      final message = RemoteMessage(
        data: const {},
        notification: const RemoteNotification(title: 'تنبيه', body: 'نص'),
      );
      expect(PushService.titleOf(message), 'تنبيه');
      expect(PushService.bodyOf(message), 'نص');

      final empty = RemoteMessage(data: const {});
      expect(PushService.titleOf(empty), 'نظام الصيدلية');
      expect(PushService.bodyOf(empty), isEmpty);
    });

    test('مفتاح message بديل للنص', () {
      final message = RemoteMessage(data: const {'message': 'رسالة'});
      expect(PushService.bodyOf(message), 'رسالة');
    });
  });
}
