import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/features/accounting/accounting_reports_view.dart';
import 'package:pharmacy_native/features/settings/audit_log_screen.dart';

/// كل شاشة قراءة لازم تعرض حاجة دايمًا: بيانات أو أصفار أو empty state —
/// مش شاشة بيضاء ولا رسالة عامة.
ApiClient _client(MockClient mock) =>
    ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', httpClient: mock);

void main() {
  testWidgets('تقارير الحسابات: رد من غير بيانات → أصفار معروضة مش شاشة بيضاء', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    final mock = MockClient((req) async => http.Response(jsonEncode({'ok': true}), 200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AccountingReportsView(api: _client(mock)))));
    await tester.pumpAndSettle();
    expect(find.text('صافي الربح'), findsOneWidget);
    expect(find.text('0.00'), findsWidgets);
  });

  testWidgets('تقارير الحسابات: رد فاضي تمامًا → empty state وزرار تحديث', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    final mock = MockClient((req) async => http.Response('', 200));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AccountingReportsView(api: _client(mock)))));
    await tester.pumpAndSettle();
    expect(find.text('مفيش حركات في الفترة دي'), findsOneWidget);
    expect(find.text('تحديث'), findsWidgets);
  });

  testWidgets('تقارير الحسابات: شكل رد غلط (map بدل list) مايكسرش الشاشة', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'ok': true,
          'revenue': {'name': 'مبيعات', 'amount': 500},
          'expenses': {'name': 'إيجار', 'amount': 100},
          'total_revenue': 500,
          'total_expense': 100,
          'net_profit': 400,
        }),
        200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AccountingReportsView(api: _client(mock)))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('صافي الربح'), findsOneWidget);
    expect(find.text('400.00'), findsOneWidget);
  });

  testWidgets('سجل التدقيق: مفيش حركات → empty state', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    final mock = MockClient((req) async => http.Response(
        jsonEncode({'ok': true, 'rows': [], 'total': 0}), 200,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(home: AuditLogScreen(role: 'owner', api: _client(mock))));
    await tester.pumpAndSettle();
    expect(find.text('مفيش حركات في الفترة دي'), findsOneWidget);
  });

  testWidgets('سجل التدقيق: فشل النداء → نص السبب وزرار «حاول تاني»', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1400));
    final mock = MockClient((req) async => http.Response(
        jsonEncode({'ok': false, 'error': 'جدول السجل مش موجود'}), 500,
        headers: {'content-type': 'application/json'}));
    await tester.pumpWidget(MaterialApp(home: AuditLogScreen(role: 'owner', api: _client(mock))));
    await tester.pumpAndSettle();
    expect(find.textContaining('جدول السجل مش موجود'), findsOneWidget);
    expect(find.text('حاول تاني'), findsOneWidget);
  });
}
