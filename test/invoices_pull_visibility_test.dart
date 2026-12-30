import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/auto_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sales_sync.dart';
import 'package:pharmacy_native/data/sync_cursor.dart';
import 'package:pharmacy_native/features/invoices/invoices_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// فاتورة اتسحبت من السيرفر لازم تبان في شاشة «الفواتير والمرتجعات» —
/// دي الحالة اللي حسن شافها: فواتير الجهاز التاني مش ظاهرة.
ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'device-A',
      tenantSlug: 'tt03',
      httpClient: mock,
    )..sessionCookie = 'x';

/// تاريخ من النهارده نفسه (السيرفر بيبعت UTC) — الاختبار مايعتمدش على يوم ثابت.
/// وقت داخل «النهارده» المحلي **دايمًا**.
///
/// قبل كده كان «ساعتين قبل دلوقتي»، وبعد منتصف الليل كان بيروح للأمس فالفلتر
/// «النهارده» يبقى فاضي والاختبار يفشل — وده كان هيوقع أي بناء بيتعمل بين
/// ١٢ و٢ بالليل. لو الوقت الحالي قريب من منتصف الليل بناخد وقت بعد المنُتصف
/// بدقايق بدل ما نرجع ساعتين.
String _todayUtc({int hoursAgo = 2}) {
  final now = DateTime.now();
  final sinceMidnight = now.difference(DateTime(now.year, now.month, now.day));
  final back = sinceMidnight.inMinutes > hoursAgo * 60 + 10
      ? Duration(hours: hoursAgo)
      : Duration(minutes: (sinceMidnight.inMinutes - 5).clamp(0, 24 * 60));
  return now.toUtc().subtract(back).toIso8601String();
}

Map<String, dynamic> _serverSale({String? createdAt, int id = 601}) => {
      'created_at': createdAt ?? _todayUtc(),
      'id': id,
      'client_uuid': 'uuid-$id',
      'invoice_no': 'TT03-${id.toString().padLeft(6, '0')}',
      'status': 'completed',
      'payment_method': 'cash',
      'subtotal': 100.0,
      'total': 100.0,
      'paid': 100.0,
      'user_name': 'هدى',
      'items': [
        {'id': 1, 'product_id': 11, 'product_name': 'بانادول', 'qty_strips': 2, 'unit_price': 50.0, 'total': 100.0},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  test('تاريخ السيرفر بـUTC بيتحوّل محلي — الفاتورة تبان في فلتر «النهارده»', () async {
    final mock = MockClient((req) async => http.Response(
        jsonEncode({'ok': true, 'rows': [_serverSale()], 'server_time': '2026-12-26T13:00:00Z'}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    final report = await SalesSync(api: _client(mock), db: db).pull();
    expect(report.error, isNull);
    expect(report.sales, 1);

    final stored = (await db.query('sales')).single;
    final created = DateTime.parse(stored['created_at'] as String);
    expect(created.isUtc, isFalse, reason: 'التخزين بالتوقيت المحلي');
    expect(created.isUtc, isFalse);

    // الفلتر نصّي على منتصف ليل النهارده المحلي — لازم يلاقيها.
    final repo = ReturnRepository(db: db);
    final today = await repo.invoices(todayOnly: true);
    expect(today.where((r) => r.invoiceNo == 'TT03-000601'), isNotEmpty,
        reason: 'فاتورة جهاز تاني لازم تظهر في «النهارده»');
    expect(await repo.invoicesTotal(todayOnly: true), 100.0);
  });

  test('كيرسور قديم والمحلي فاضي → السحب بيتصحح نفسه ويطلب كامل', () async {
    // الحالة اللي بتخلي الشاشة فاضية للأبد: كيرسور متخزن من سحب فاضي.
    await SyncCursor.save(db, SalesSync.salesKind, '2026-12-26T13:00:00Z', tenant: 'tt03');
    final requested = <String>[];
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        requested.add(req.url.toString());
        return http.Response(
            jsonEncode({'ok': true, 'rows': [_serverSale()], 'server_time': '2026-12-26T14:00:00Z'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final report = await SalesSync(api: _client(mock), db: db).pull();
    expect(report.error, isNull);
    expect(Uri.parse(requested.first).queryParameters['since'], SalesSync.epochSince,
        reason: 'سحب كامل بيبعت بداية الزمن');
    expect(report.incremental, isFalse);
    expect(report.sales, 1);
  });

  test('بعد الترقية: سحب كامل إجباري مرة واحدة حتى لو المحلي فيه فواتير', () async {
    // الحالة الحقيقية: فواتير الجهاز نفسه موجودة، والكيرسور اتخزن من سحب فاضي
    // ففواتير الأجهزة التانية مش بتوصل.
    await db.insert('sales', {
      'invoice_no': 'TT03-000001',
      'status': 'completed',
      'total': 10.0,
      'created_at': DateTime.now().toIso8601String(),
    });
    await SyncCursor.save(db, SalesSync.salesKind, '2026-12-26T13:00:00Z', tenant: 'tt03');
    final urls = <String>[];
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        urls.add(req.url.toString());
        return http.Response(
            jsonEncode({'ok': true, 'rows': [_serverSale()], 'server_time': '2026-12-26T14:00:00Z'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final sync = SalesSync(api: _client(mock), db: db);
    final first = await sync.pull();
    expect(first.error, isNull);
    expect(Uri.parse(urls.first).queryParameters['since'], SalesSync.epochSince,
        reason: 'أول سحب بعد الترقية كامل (من بداية الزمن)');
    expect(await db.query('sales'), hasLength(2), reason: 'فاتورة الجهاز + فاتورة الجهاز التاني');

    // السحب اللي بعده تفاضلي عادي بالكيرسور الجديد.
    await sync.pull();
    expect(Uri.parse(urls[1]).queryParameters['since'], isNot(SalesSync.epochSince),
        reason: 'التاني تفاضلي بالكيرسور');
  });

  testWidgets('فلتر «النهارده» فاضي وفيه فواتير أقدم → رسالة وزر «عرض كل الفواتير»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final older = DateTime.now().subtract(const Duration(days: 2));
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // الـpump جوه runAsync: الشاشة بتستعلم sqflite في initState.
    await tester.runAsync(() async {
      // الإدخال والـpump جوه runAsync — sqflite بيحتاج async حقيقي.
      await db.insert('sales', {
        'invoice_no': 'TT03-000077',
        'status': 'completed',
        'total': 88.0,
        'created_at': older.toIso8601String(),
      });
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildPharmacyTheme(),
        home: InvoicesScreen(returns: ReturnRepository(db: db)),
      ));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
    });

    expect(find.text('مفيش فواتير'), findsOneWidget);
    expect(find.text('عرض كل الفواتير'), findsOneWidget,
        reason: 'الشاشة لازم تقول إن فيه فواتير أقدم بدل ما تبان فاضية');

    await tester.runAsync(() async {
      await tester.tap(find.text('عرض كل الفواتير'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
    });
    expect(find.textContaining('TT03-000077'), findsWidgets);
  });

  testWidgets('زر التحديث بيعمل سحب فعلي من السيرفر مش قراءة محلية', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final hits = <String>[];
    var salesCalls = 0;
    final mock = MockClient((req) async {
      hits.add(req.url.path);
      if (req.url.path == '/api/sales') {
        salesCalls++;
        // السحب الأول (فتح الشاشة) بيرجّع 601، والتحديث بيرجّع فاتورة جديدة 602.
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': [_serverSale(id: salesCalls == 1 ? 601 : 602)],
              'server_time': '2026-12-26T18:10:00Z',
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'ok': true, 'rows': []}), 200,
          headers: {'content-type': 'application/json'});
    });
    AutoSync.debugDb = db;
    AutoSync.instance.start(_client(mock));
    addTearDown(() {
      AutoSync.instance.stop();
      AutoSync.debugDb = null;
    });
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildPharmacyTheme(),
        home: InvoicesScreen(returns: ReturnRepository(db: db)),
      ));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await tester.pump();
      hits.clear();
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    });

    expect(hits, contains('/api/sales'), reason: 'الزر لازم يسحب من السيرفر');
    expect(find.textContaining('تم السحب من السيرفر'), findsOneWidget);
    expect(find.textContaining('TT03-000602'), findsWidgets,
        reason: 'الفاتورة اللي جت من السيرفر بضغطة التحديث');
  });
}
