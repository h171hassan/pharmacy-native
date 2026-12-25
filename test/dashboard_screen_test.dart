import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/dashboard_repository.dart';
import 'package:pharmacy_native/features/dashboard/dashboard_screen.dart';

/// نفس شكل الرد اللي الموقع بيقراه من `/api/dashboard` (app.js سطر 310).
Map<String, dynamic> _payload() => {
      'ok': true,
      'dashboard': {
        'today': {'total': 1234.5, 'n': 7, 'cash': 900.0, 'card': 300.0, 'wallet': 34.5},
        'profit': 210.25,
        'stock': {'value': 55555.0, 'batches': 42},
        'alerts': {'expiry': 3, 'low': 5, 'chronic': 2, 'claims': 1},
        'week': [
          {'d': '2026-12-24', 'n': 4, 'total': 700.0},
          {'d': '2026-12-25', 'n': 7, 'total': 1234.5},
        ],
      },
    };

ApiClient _api(Map<String, dynamic> body) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async => http.Response(jsonEncode(body), 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );

void main() {
  test('بيربط مفاتيح /api/dashboard زي الموقع بالظبط', () {
    final d = DashboardData.fromMap((_payload()['dashboard'] as Map).cast<String, dynamic>());
    expect(d.today.total, 1234.5);
    expect(d.today.invoices, 7);
    expect(d.today.wallet, 34.5);
    expect(d.profit, 210.25);
    expect(d.stockValue, 55555.0);
    expect(d.stockBatches, 42);
    expect(d.expiryAlerts, 3);
    expect(d.lowStockAlerts, 5);
    expect(d.chronicAlerts, 2);
    expect(d.pendingClaims, 1);
    expect(d.week.length, 2);
    expect(d.week.last.total, 1234.5);
  });

  test('profit غايب = null مش صفر', () {
    final body = _payload();
    (body['dashboard'] as Map).remove('profit');
    final d = DashboardData.fromMap((body['dashboard'] as Map).cast<String, dynamic>());
    expect(d.profit, isNull);
  });

  testWidgets('الشاشة بتعرض الأرقام اللي جاية من السيرفر', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: DashboardScreen(repository: DashboardRepository(api: _api(_payload()))),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    });
    expect(find.textContaining('1234.50'), findsWidgets);
    expect(find.textContaining('55555.00'), findsWidgets);
    expect(find.textContaining('2026-12-25'), findsWidgets);
  });

  testWidgets('رد ناقص = رسالة خطأ وزر إعادة محاولة، مش شاشة فاضية', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: DashboardScreen(repository: DashboardRepository(api: _api({'ok': true}))),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    });
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });
}
