import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/pharmacy_directory.dart';
import 'package:pharmacy_native/data/pharmacy_search_controller.dart';

PharmacyDirectory _dir({int status = 200, List<Map<String, String>>? items, void Function()? onCall}) {
  return PharmacyDirectory(
    baseUrl: 'https://example.test',
    httpClient: MockClient((req) async {
      onCall?.call();
      if (status == 429) return http.Response('{}', 429);
      final payload = items ?? [{"slug": "p1", "name": "صيدلية ١"}];
      // نفس شكل رد السيرفر الحقيقي: {"ok":true,"results":[...],"count":N}
      final body = jsonEncode({'ok': true, 'results': payload, 'count': payload.length});
      return http.Response.bytes(utf8.encode(body), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }),
  );
}

void main() {
  test('كتابة ١٠ حروف بسرعة = طلب واحد بس', () {
    fakeAsync((async) {
      var calls = 0;
      final controller = PharmacySearchController(
        directory: _dir(onCall: () => calls++),
      );
      PharmacySearchState? last;
      for (final q in ['ص', 'صي', 'صيد', 'صيدل', 'صيدلي', 'صيدلية', 'صيدلية ', 'صيدلية ت', 'صيدلية تج', 'صيدلية تجر']) {
        controller.onChanged(q, (s) => last = s);
        async.elapse(const Duration(milliseconds: 80)); // كتابة سريعة
      }
      async.elapse(const Duration(seconds: 1));
      expect(calls, 1, reason: 'لازم طلب واحد بعد ما الكتابة تقف');
      expect(controller.requestCount, 1);
      expect(last!.status, PharmacySearchStatus.results);
    });
  });

  test('البحث بيبدأ من أول حرف (طلب واحد)', () {
    fakeAsync((async) {
      var calls = 0;
      final controller = PharmacySearchController(directory: _dir(onCall: () => calls++));
      PharmacySearchState? last;
      controller.onChanged('ص', (s) => last = s);
      async.elapse(const Duration(seconds: 1));
      expect(calls, 1);
      expect(last!.status, PharmacySearchStatus.results);
    });
  });

  test('حرفين برضه بيبعتوا طلب', () {
    fakeAsync((async) {
      var calls = 0;
      final controller = PharmacySearchController(directory: _dir(onCall: () => calls++));
      controller.onChanged('صي', (_) {});
      async.elapse(const Duration(seconds: 1));
      expect(calls, 1);
    });
  });

  test('لو السيرفر رجّع need_more بنعرض رسالته', () {
    fakeAsync((async) {
      final dir = PharmacyDirectory(
        baseUrl: 'https://example.test',
        httpClient: MockClient((req) async => http.Response.bytes(
              utf8.encode(jsonEncode({'ok': false, 'need_more': true, 'message': 'اكتب ٣ حروف على الأقل'})),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      );
      PharmacySearchState? last;
      PharmacySearchController(directory: dir).onChanged('ص', (s) => last = s);
      async.elapse(const Duration(seconds: 1));
      expect(last!.status, PharmacySearchStatus.needMore);
      expect(last!.message, contains('٣'));
    });
  });

  test('قائمة فاضية = رسالة «مفيش صيدلية»', () {
    fakeAsync((async) {
      final controller = PharmacySearchController(directory: _dir(items: []));
      PharmacySearchState? last;
      controller.onChanged('اسم مش موجود', (s) => last = s);
      async.elapse(const Duration(seconds: 1));
      expect(last!.status, PharmacySearchStatus.empty);
      expect(last!.message, contains('مفيش صيدلية'));
    });
  });

  test('بيرد على الشكل الحقيقي للسيرفر (results) ويستخرج الاسم العربي', () {
    fakeAsync((async) {
      final dir = PharmacyDirectory(
        baseUrl: 'https://example.test',
        httpClient: MockClient((req) async => http.Response.bytes(
              utf8.encode(jsonEncode({
                'ok': true,
                'results': [
                  {'slug': 'test-pharmacy', 'name': 'Test: صيدلية اختبار'}
                ],
                'count': 1,
              })),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      );
      PharmacySearchState? last;
      final controller = PharmacySearchController(directory: dir);
      controller.onChanged('Test', (s) => last = s);
      async.elapse(const Duration(seconds: 1));
      expect(last!.status, PharmacySearchStatus.results);
      expect(last!.items.first.slug, 'test-pharmacy');
      expect(last!.items.first.name, 'Test: صيدلية اختبار');
    });
  });

  test('429 = رسالة استنى شوية', () {
    fakeAsync((async) {
      final controller = PharmacySearchController(directory: _dir(status: 429));
      PharmacySearchState? last;
      controller.onChanged('صيدلية', (s) => last = s);
      async.elapse(const Duration(seconds: 1));
      expect(last!.status, PharmacySearchStatus.rateLimited);
      expect(last!.message, contains('استنى'));
    });
  });

  test('الردود القديمة بتترمى', () {
    fakeAsync((async) {
      final controller = PharmacySearchController(directory: _dir());
      final states = <PharmacySearchState>[];
      controller.onChanged('صيدلية أولى', (s) => states.add(s));
      async.elapse(const Duration(milliseconds: 200));
      controller.onChanged('صيدلية تانية', (s) => states.add(s));
      async.elapse(const Duration(seconds: 1));
      final finalState = states.last;
      expect(finalState.status, PharmacySearchStatus.results);
      expect(finalState.query, 'صيدلية تانية');
    });
  });
}
