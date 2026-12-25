import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/report_models.dart';
import 'package:pharmacy_native/data/report_repository.dart';
import 'package:pharmacy_native/data/stocktake_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

void main() {
  group('تصنيف ABC', () {
    test('أول ٢٠٪ A والنص الأول B والباقي C', () {
      // ١٠ أصناف: A = 0,1 — B = 2..4 — C = 5..9
      expect([for (var i = 0; i < 10; i++) abcClass(i, 10)],
          ['A', 'A', 'B', 'B', 'B', 'C', 'C', 'C', 'C', 'C']);
      expect(abcClass(0, 0), 'C');
    });
  });

  group('قراءة تقرير السيرفر', () {
    test('أرقام نصية وفاضية بتتقري صح، والصافي من أرقام الأستاذ بس', () {
      final data = ReportData.fromJson({
        'summary': {'n': '12', 'total': '1223.9', 'cash': 622.3, 'credit': '', 'insurance': null},
        'profit': {'p': '356', 'cogs': 838},
        'expenses': {'t': '28703'},
        'top': [
          {'name': 'بانادول', 'qty': '6', 'revenue': 267, 'profit': 87},
          {'name': 'لانتوس', 'qty': 1, 'revenue': '210', 'profit': '40'},
        ],
        'dead': [
          {'name': 'صنف قديم', 'stock': '20', 'last_sale': null},
        ],
      });
      expect(data.summary.invoices, 12);
      expect(data.summary.total, 1223.9);
      expect(data.summary.credit, 0);
      expect(data.grossProfit, 356);
      expect(data.cogs, 838);
      expect(data.expenses, 28703);
      // مفيش profit_ledger/expenses_ledger في الرد → مفيش صافي محسوب في التطبيق.
      expect(data.net, isNull);
      expect(data.top.first.cls, 'A');
      expect(data.top.first.name, 'بانادول');
      expect(data.dead.single.lastSale, '');
    });

    test('الصافي بيتحسب من ربح ومصروفات الأستاذ اللي راجعين من السيرفر', () {
      final data = ReportData.fromJson({
        'summary': {'n': 1, 'total': 100},
        'profit': {'p': 30, 'cogs': 70},
        'expenses': {'t': 5},
        'profit_ledger': 42.5,
        'expenses_ledger': 12.25,
      });
      expect(data.profitLedger, 42.5);
      expect(data.expensesLedger, 12.25);
      // أرقام مباشرة من غير net_profit ولا profit → مفيش صافي محسوب في
      // التطبيق. (طرح 42.5 − 12.25 ممنوع: بيخصم تكلفة البضاعة مرتين.)
      expect(data.net, isNull);
    });

    test('تواريخ الفترات', () {
      final presets = rangePresets(DateTime(2026, 12, 22));
      expect(presets[0].from, '2026-12-22');
      expect(presets[1].from, '2026-12-16');
      expect(presets[2].from, '2026-12-01');
    });
  });

  group('مستودع التقارير', () {
    sqfliteFfiInit();
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('بيجيب من السيرفر ويحفظ نسخة للعرض أوفلاين', () async {
      final mock = MockClient((req) async {
        expect(req.url.path, '/api/reports');
        expect(req.url.queryParameters['from'], '2026-12-01');
        return http.Response(
          jsonEncode({
            'ok': true,
            'summary': {'n': 2, 'total': 100},
            'profit': {'p': 30, 'cogs': 70},
            'expenses': {'t': 5},
            'profit_ledger': {'gross_profit': 30, 'profit': 25},
            'expenses_ledger': {'total': 5},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final repo = ReportRepository(db: db, api: _client(mock));
      final data = await repo.fetch(from: '2026-12-01', to: '2026-12-22');
      expect(data.summary.total, 100);
      final cached = await repo.cached(from: '2026-12-01', to: '2026-12-22');
      expect(cached, isNotNull);
      expect(cached!.net, 25, reason: 'الصافي من أرقام الأستاذ المحفوظة');
      expect(cached.fetchedAt, isNotNull);
    });
  });

  group('مستودع الجرد', () {
    sqfliteFfiInit();
    late Database db;
    late List<String> calls;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
      calls = [];
    });
    tearDown(() async => db.close());

    MockClient mock() => MockClient((req) async {
          calls.add('${req.method} ${req.url.path}${req.url.query.isEmpty ? '' : '?${req.url.query}'}');
          if (req.url.path == '/api/stocktake/start') {
            return http.Response(jsonEncode({'ok': true, 'id': 7}), 200,
                headers: {'content-type': 'application/json'});
          }
          if (req.url.path == '/api/stocktake/items') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'rows': [
                  {'id': 30, 'product_name': 'أتورفاستاتين', 'batch_no': 'AT2509', 'expiry_date': '2027-04-30', 'system_qty': '47'},
                  {'id': 31, 'product_name': 'كتافلام', 'batch_no': 'KT2503', 'expiry_date': '2027-01-15', 'system_qty': 21},
                ],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (req.url.path == '/api/stocktake/apply') {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['id'], 7);
            final items = (body['items'] as List).cast<Map>();
            expect(items.length, 2);
            expect((items.first['counted_qty'] as num).toDouble(), 45);
            return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
          }
          return http.Response(jsonEncode({'ok': false, 'error': 'unexpected'}), 404);
        });

    test('بدء جلسة وعدّ وحفظ مسودة ثم اعتماد', () async {
      final repo = StocktakeRepository(db: db, api: _client(mock()));
      final id = await repo.start();
      expect(id, 7);

      var lines = await repo.items(7);
      expect(lines.length, 2);
      expect(lines.first.systemQty, 47);
      expect(lines.first.counted, 47);
      expect(lines.first.changed, isFalse);

      lines = [lines[0].withCount(45), lines[1].withCount(21)];
      await repo.saveCounts(7, lines);
      expect(await repo.draftCount(7), 2);
      expect((await repo.savedCounts(7))[30], 45);

      // البنود بترجع بالعد المحفوظ
      final reloaded = await repo.items(7);
      expect(reloaded.first.counted, 45);
      expect(reloaded.first.difference, -2);
      expect(reloaded.first.changed, isTrue);

      await repo.apply(7, reloaded);
      expect(await repo.draftCount(7), 0);
      expect(calls.any((c) => c.startsWith('POST /api/stocktake/start')), isTrue);
      expect(calls.any((c) => c.startsWith('POST /api/stocktake/apply')), isTrue);
    });
  });
}
