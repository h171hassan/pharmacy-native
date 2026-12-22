import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/pharmacy_directory.dart';

void main() {
  test('البحث بيتبعت من أول حرف (طلب واحد)', () async {
    var calls = 0;
    final dir = PharmacyDirectory(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async {
        calls++;
        return http.Response.bytes(
          utf8.encode(jsonEncode({'ok': true, 'results': [], 'count': 0})),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final r = await dir.search('ص');
    expect(calls, 1, reason: 'الطلب بيتبعت من أول حرف');
    expect(r.items, isEmpty);
    expect(r.error, isNull);
  });

  test('نص فاضي مبيتبعتش للسيرفر', () async {
    var calls = 0;
    final dir = PharmacyDirectory(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    await dir.search('   ');
    expect(calls, 0);
  });

  test('searches the public directory and normalizes the query', () async {
    late Uri seen;
    final dir = PharmacyDirectory(
      baseUrl: 'https://example.test/',
      httpClient: MockClient((req) async {
        seen = req.url;
        return http.Response(
          jsonEncode({
            'ok': true,
            'pharmacies': [
              {'slug': 'test-pharmacy', 'name': 'صيدلية تجريبية'},
              {'slug': 'nour', 'name': 'صيدلية النور'},
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final r = await dir.search('  صيدلية   تجريبية ');
    expect(seen.path, '/api/public/pharmacies');
    expect(seen.queryParameters['q'], 'صيدلية تجريبية');
    expect(r.items.length, 2);
    expect(r.items.first.slug, 'test-pharmacy');
  });

  test('maps 429 to an Arabic rate-limit message', () async {
    final dir = PharmacyDirectory(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => http.Response('{}', 429)),
    );
    final r = await dir.search('صيدلية');
    expect(r.rateLimited, isTrue);
    expect(r.error, contains('استنى'));
  });

  test('maps a network failure to a readable error', () async {
    final dir = PharmacyDirectory(
      baseUrl: 'https://example.test',
      httpClient: MockClient((req) async => throw Exception('boom')),
    );
    final r = await dir.search('صيدلية');
    expect(r.error, isNotNull);
    expect(r.items, isEmpty);
  });
}
