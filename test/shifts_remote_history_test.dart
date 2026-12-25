import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/shift_repository.dart';

ApiClient _api(Object body, {int status = 200}) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async => http.Response(jsonEncode(body), status,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );

void main() {
  test('بيقرأ GET /api/shifts بنفس مفاتيح الموقع', () async {
    final repo = ShiftRepository(
      api: _api({
        'ok': true,
        'rows': [
          {
            'user_name': 'هدى',
            'opened_at': '2026-12-25 09:00',
            'closed_at': '2026-12-25 17:00',
            'opening_cash': 200,
            'expected_cash': 1500.5,
            'counted_cash': 1490,
            'difference': -10.5,
          },
          {
            'user_name': 'كريم',
            'opened_at': '2026-12-25 17:00',
            'closed_at': '',
            'opening_cash': 300,
          },
        ],
      }),
    );
    final rows = await repo.remoteHistory();
    expect(rows.length, 2);
    expect(rows.first.userName, 'هدى');
    expect(rows.first.expectedCash, 1500.5);
    expect(rows.first.countedCash, 1490);
    expect(rows.first.difference, -10.5);
    expect(rows.first.isOpen, isFalse);
    expect(rows.last.isOpen, isTrue);
    expect(rows.last.closedAt, isEmpty);
  });

  test('رد فيه rows فاضية = قايمة فاضية مش استثناء', () async {
    final repo = ShiftRepository(api: _api({'ok': true, 'rows': []}));
    expect(await repo.remoteHistory(), isEmpty);
  });

  test('فشل الشبكة بيطلع استثناء (الشاشة بتعرضه) مش قايمة فاضية صامتة', () async {
    final repo = ShiftRepository(api: _api({'ok': false, 'error': 'server down'}, status: 500));
    expect(() => repo.remoteHistory(), throwsA(anything));
  });
}
