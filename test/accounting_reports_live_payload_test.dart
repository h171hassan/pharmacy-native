import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/features/accounting/accounting_reports_view.dart';
import 'package:pharmacy_native/features/accounting/accounting_screen.dart';

/// مطابقة تقارير الحسابات مع ردود السيرفر الحقيقية.
///
/// الـfixture ده نسخة شكلية من ردود السيرفر اللايف (نفس المفاتيح والأنواع
/// والعلاقات، وكل القيم صناعية)، فالتست بيثبت إن كل شاشة بتقرا المفاتيح الصح:
/// مفيش «0.00» مكان رقم حقيقي، ومفيش بانر «حقول ناقصة» على تقرير شغال.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixture = jsonDecode(
          File('test/fixtures/accounting_live_payloads.json').readAsStringSync())
      as Map<String, dynamic>;

  Map<String, dynamic> payload(String path) {
    for (final entry in fixture.entries) {
      if (!entry.key.startsWith('GET ')) continue;
      final full = entry.key.substring(4);
      if (full.split('?').first == path) {
        return Map<String, dynamic>.from(entry.value as Map);
      }
    }
    return {'ok': true};
  }

  Future<void> pump(WidgetTester tester) async {
    final client = MockClient((request) async => http.Response(
        jsonEncode(payload(request.url.path)), 200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    final api = ApiClient(
        baseUrl: 'https://example.test', deviceId: 'dev', tenantSlug: 'test-pharmacy', httpClient: client);
    await tester.binding.setSurfaceSize(const Size(700, 1600));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: Scaffold(body: AccountingReportsView(api: api)),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
  }

  Future<void> open(WidgetTester tester, String report) async {
    await tester.tap(find.text(report));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  void noMissingBanner() {
    expect(find.textContaining('حقول ناقصة'), findsNothing,
        reason: 'بانر «حقول ناقصة» ظهر على تقرير السيرفر بيرجّع مفاتيحه');
  }

  testWidgets('الأرباح والخسائر: 100 إيرادات / -100 مصروفات / 200 صافي', (tester) async {
    await pump(tester);
    noMissingBanner();
    expect(find.text('100.00'), findsWidgets);
    expect(find.text('-100.00'), findsWidgets);
    expect(find.text('200.00'), findsWidgets);
    expect(find.textContaining('إيرادات أخرى'), findsWidgets);
    expect(find.textContaining('تكلفة البضاعة المباعة'), findsWidgets);
  });

  testWidgets('الميزانية العمومية: الإجماليات أرقام والتفصيل في accounts[]', (tester) async {
    await pump(tester);
    await open(tester, 'الميزانية العمومية');
    noMissingBanner();
    // أرقام السيرفر: أصول 4000، خصوم 400، حقوق ملكية 3600.
    expect(find.text('4000.00'), findsWidgets);
    expect(find.text('400.00'), findsWidgets);
    expect(find.text('3600.00'), findsWidgets);
    // سطور التفصيل من accounts[].
    expect(find.textContaining('النقدية والخزنة'), findsWidgets);
    expect(find.textContaining('ذمم الموردين'), findsWidgets);
    expect(find.text('الميزانية متوازنة: الأصول = الخصوم + حقوق الملكية'), findsOneWidget);
  });

  testWidgets('حركة الخزينة: السطور والرصيد من الرد الحقيقي', (tester) async {
    await pump(tester);
    await open(tester, 'حركة الخزينة');
    noMissingBanner();
    expect(find.textContaining('حركة تجريبية'), findsWidgets);
    expect(find.text('900.00'), findsWidgets);
    expect(find.text('صرف'), findsWidgets);
  });

  testWidgets('أعمار الذمم: مفيش total في الرد → الإجمالي مجموع السطور، ومفيش بانر', (tester) async {
    await pump(tester);
    await open(tester, 'أعمار الذمم');
    noMissingBanner();
    expect(find.textContaining('عميل تجريبي'), findsWidgets);
    // 300.00 مرة للسطر ومرة للإجمالي (مفيش total في الـfixture).
    expect(find.text('300.00'), findsNWidgets(2));
    expect(find.textContaining('90+'), findsWidgets);
    expect(find.textContaining('120'), findsWidgets);
  });

  testWidgets('فحص سلامة الدفاتر: بيقرا reconcile وgaps — مش «الدفاتر سليمة»', (tester) async {
    await pump(tester);
    await open(tester, 'فحص سلامة الدفاتر');
    noMissingBanner();
    expect(find.text('الدفاتر سليمة — مفيش فروقات'), findsNothing,
        reason: 'الرد فيه فروق (عملاء 300، موردين 150)');
    expect(find.textContaining('فرق العملاء'), findsWidgets);
    expect(find.textContaining('فرق الموردون'), findsWidgets);
    expect(find.textContaining('4000.00'), findsWidgets);
  });

  testWidgets('دفتر أستاذ: اسم الحساب ورصيد أول المدة والرصيد من الرد', (tester) async {
    await pump(tester);
    await open(tester, 'دفتر أستاذ حساب');
    // اختيار الحساب من القايمة (الرد فيه accounts).
    await tester.tap(find.textContaining('اختار الحساب').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.textContaining('1010').last);
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    noMissingBanner();
    expect(find.text('رصيد أول المدة'), findsOneWidget);
    expect(find.text('3000.00'), findsWidgets);
  });

  testWidgets('دليل الحسابات وميزان المراجعة ودفتر اليومية من نفس الرد', (tester) async {
    final client = MockClient((request) async => http.Response(
        jsonEncode(payload(request.url.path)), 200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    final api = ApiClient(
        baseUrl: 'https://example.test', deviceId: 'dev', tenantSlug: 'test-pharmacy', httpClient: client);
    await tester.binding.setSurfaceSize(const Size(700, 1600));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: AccountingScreen(api: api, role: 'owner'),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();

    // دليل الحسابات.
    expect(find.textContaining('1010 · النقدية والخزنة'), findsWidgets);

    // ميزان المراجعة: مدين/دائن/رصيد.
    await tester.tap(find.text('ميزان المراجعة').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('1000.00'), findsWidgets);
    expect(find.textContaining('0.00'), findsWidgets);

    // دفتر اليومية: القيد وسطوره.
    await tester.tap(find.text('دفتر اليومية').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('JE-TEST-0001'), findsWidgets);
    expect(find.textContaining('حركة تجريبية 1'), findsWidgets);
    expect(find.textContaining('1010'), findsWidgets);
  });

  testWidgets('أعمار الذمم: لو السيرفر رجّع total بنستخدمه هو (مش مجموع السطور)', (tester) async {
    final client = MockClient((request) async {
      final body = request.url.path == '/api/accounting/aging'
          ? {
              'ok': true,
              'rows': [
                {'id': 1, 'name': 'عميل تجريبي 1', 'phone': '01000000000', 'balance': 300, 'days': 120, 'bucket': '90+'}
              ],
              'total': 999,
              'count': 1,
              'buckets': {'90+': 999},
            }
          : payload(request.url.path);
      return http.Response(jsonEncode(body), 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final api = ApiClient(
        baseUrl: 'https://example.test', deviceId: 'dev', tenantSlug: 'test-pharmacy', httpClient: client);
    await tester.binding.setSurfaceSize(const Size(700, 1600));
    await tester.pumpWidget(MaterialApp(
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: Scaffold(body: AccountingReportsView(api: api)),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump();
    await open(tester, 'أعمار الذمم');
    noMissingBanner();
    expect(find.text('999.00'), findsOneWidget);
    expect(find.text('300.00'), findsOneWidget);
  });
}
