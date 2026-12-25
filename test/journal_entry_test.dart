import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/journal_repository.dart';
import 'package:pharmacy_native/features/accounting/journal_entry_screen.dart';

void main() {
  test('بيبعت نفس عقد الموقع: سطرين مدين/دائن متساويين', () async {
    Map<String, dynamic>? sent;
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async {
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true, 'code': 'JE-1'}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    await JournalRepository(api: api).createEntry(
      description: 'إيداع خزنة في البنك',
      debitAccount: '1020',
      creditAccount: '1010',
      amount: 250.5,
    );

    expect(sent!['description'], 'إيداع خزنة في البنك');
    final lines = sent!['lines'] as List;
    expect(lines.length, 2);
    expect(lines[0], {'account_code': '1020', 'debit': 250.5, 'credit': 0});
    expect(lines[1], {'account_code': '1010', 'debit': 0, 'credit': 250.5});
  });

  testWidgets('الشاشة بتبعت القيد وتقفل بعد النجاح', (tester) async {
    Map<String, dynamic>? sent;
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async {
        sent = jsonDecode(r.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(builder: (_) => JournalEntryScreen(repository: JournalRepository(api: api))),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'قيد تجريبي');
    await tester.enterText(find.byType(TextField).at(1), '1020');
    await tester.enterText(find.byType(TextField).at(2), '1010');
    await tester.enterText(find.byType(TextField).at(3), '100');
    await tester.runAsync(() async {
      await tester.tap(find.text('حفظ القيد'));
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await tester.pump();
    });
    await tester.pumpAndSettle();

    expect(sent, isNotNull);
    expect(find.text('حفظ القيد'), findsNothing); // الشاشة اتقفلت
  });

  testWidgets('مبلغ صفر = رسالة تحقق ومفيش إرسال', (tester) async {
    var called = false;
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      tenantSlug: 't',
      httpClient: MockClient((r) async {
        called = true;
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );
    await tester.pumpWidget(MaterialApp(
      home: JournalEntryScreen(repository: JournalRepository(api: api)),
    ));
    await tester.enterText(find.byType(TextField).at(0), 'قيد');
    await tester.enterText(find.byType(TextField).at(1), '1020');
    await tester.enterText(find.byType(TextField).at(2), '1010');
    await tester.enterText(find.byType(TextField).at(3), '0');
    await tester.tap(find.text('حفظ القيد'));
    await tester.pump();
    expect(find.text('المبلغ لازم يكون أكبر من صفر'), findsOneWidget);
    expect(called, isFalse);
  });
}
