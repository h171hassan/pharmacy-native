import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/shortages_repository.dart';
import 'package:pharmacy_native/features/inventory/shortages_screen.dart';

ApiClient _api(Object body) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async => http.Response(jsonEncode(body), 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
    );

void main() {
  test('مفاتيح /api/shortages + معادلة الاقتراح زي الموقع', () {
    final row = ShortageRow.fromMap({
      'name': 'أوجمنتين ١جم',
      'stock': 4,
      'min_stock': 10,
      'sold30': 25,
      'strips_per_box': 2,
    });
    expect(row.name, 'أوجمنتين ١جم');
    expect(row.stock, 4);
    expect(row.minStock, 10);
    expect(row.sold30, 25);
    // ceil((10*2 - 4) / 2) = ceil(8) = 8
    expect(row.suggestedBoxes, 8);
  });

  test('لو الشرائط صفر ميقسمش على صفر', () {
    final row = ShortageRow.fromMap({'name': 'x', 'stock': 0, 'min_stock': 5, 'strips_per_box': 0});
    expect(row.suggestedBoxes, 1);
  });

  testWidgets('الشاشة بتعرض النواقص من السيرفر', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ShortagesScreen(
        repository: ShortagesRepository(
          api: _api({
            'ok': true,
            'rows': [
              {'name': 'أوجمنتين', 'stock': 4, 'min_stock': 10, 'sold30': 25, 'strips_per_box': 2},
            ],
          }),
        ),
      ),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await tester.pump();
    });
    expect(find.text('أوجمنتين'), findsOneWidget);
    expect(find.textContaining('8'), findsWidgets);
  });

  testWidgets('قايمة فاضية = رسالة «مفيش نواقص دلوقتي»', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ShortagesScreen(repository: ShortagesRepository(api: _api({'ok': true, 'rows': []}))),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await tester.pump();
    });
    expect(find.text('مفيش نواقص دلوقتي'), findsOneWidget);
  });
}
