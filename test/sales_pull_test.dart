import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sales_sync.dart';
import 'package:pharmacy_native/data/sync_cursor.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'device-B',
      tenantSlug: 'tt03',
      httpClient: mock,
    )..sessionCookie = 'x';

Map<String, dynamic> _saleRow({
  int id = 501,
  String code = 'TT03-000501',
  String status = 'completed',
  String uuid = 'uuid-501',
  double total = 143.75,
  String payment = 'cash',
}) =>
    {
      'id': id,
      'client_uuid': uuid,
      'invoice_no': code,
      'status': status,
      'payment_method': payment,
      'subtotal': 143.75,
      'discount': 0,
      'total': total,
      'paid': total,
      'paid_cash': total,
      'tax_amount': 17.65,
      'user_name': 'هدى',
      'customer_id': 44,
      'customer_name': 'منى',
      'created_at': '2026-12-26T12:30:00.000',
      'items': [
        {'id': 9001, 'product_id': 11, 'product_name': 'بانادول', 'qty_strips': 2, 'unit_price': 33.0, 'total': 66.0},
        {'id': 9002, 'product_id': 12, 'product_name': 'فيتامين سي', 'qty_strips': 1, 'unit_price': 77.75, 'total': 77.75},
      ],
    };

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    // أصناف محلية مربوطة بالسيرفر (عشان بنود الفواتير تلاقيها).
    for (final p in [
      {'server_id': 11, 'name': 'بانادول', 'price_strip': 33.0},
      {'server_id': 12, 'name': 'فيتامين سي', 'price_strip': 77.75},
    ]) {
      await db.insert('products', {...p, 'is_active': 1});
    }
    await db.insert('customers', {'server_id': 44, 'name': 'منى', 'phone': '01000000000', 'active': 1});
    // رصيد مخزون قبل السحب — لازم يفضل زي ما هو.
    await db.insert('batches', {
      'server_id': 77,
      'product_id': 1,
      'qty_strips': 40,
      'cost_strip': 10.0,
      'expiry_date': '2027-01-01',
      'batch_no': 'B1',
    });
  });
  tearDown(() async => db.close());

  test('فاتورة من جهاز تاني بتوصل بالبنود والحالة، والمخزون مابيتغيرش', () async {
    var requestUrl = '';
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        requestUrl = req.url.toString();
        return http.Response(
            jsonEncode({'ok': true, 'rows': [_saleRow()], 'server_time': '2026-12-26T13:00:00Z'}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }
      return http.Response(jsonEncode({'ok': true, 'rows': <dynamic>[]}), 200,
          headers: {'content-type': 'application/json'});
    });
    final sync = SalesSync(api: _client(mock), db: db);
    final report = await sync.pull(branchId: 1);

    expect(report.error, isNull);
    expect(report.sales, 1);
    expect(report.items, 2);
    expect(requestUrl, contains('branch_id=1'));

    final sale = (await db.query('sales')).single;
    expect(sale['invoice_no'], 'TT03-000501');
    expect(sale['status'], 'completed');
    expect((sale['total'] as num).toDouble(), 143.75);
    expect((sale['customer_id'] as num).toInt(), 1, reason: 'مربوطة بالعميل المحلي');

    // شاشة الفواتير بتعرض اسم العميل من الجدول المحلي (join).
    final rows = await ReturnRepository(db: db).invoices(todayOnly: false);
    expect(rows.single.customerName, 'منى');

    final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [sale['id']]);
    expect(items.length, 2);
    expect(items.map((i) => i['product_name']), containsAll(['بانادول', 'فيتامين سي']));

    // المخزون مااتلمسش — الخصم على السيرفر بس.
    final batch = (await db.query('batches')).single;
    expect((batch['qty_strips'] as num).toDouble(), 40);
  });

  test('السحب التفاضلي: since بيتبعت والتاني بيرجّع صفر', () async {
    var calls = 0;
    String? firstSince;
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        calls++;
        final since = req.url.queryParameters['since'];
        firstSince ??= since;
        // أول سحب بيبعت since=1970 (بدل ما يبعته فاضي).
        final first = since == null || since == SalesSync.epochSince;
        final rows = first ? [_saleRow()] : <dynamic>[];
        return http.Response(
            jsonEncode({'ok': true, 'rows': rows, 'server_time': '2026-12-26T13:00:00Z'}),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final sync = SalesSync(api: _client(mock), db: db);
    await sync.pull();
    expect(await SyncCursor.since(db, SalesSync.salesKind, tenant: 'tt03'), '2026-12-26T13:00:00Z');
    expect(firstSince, SalesSync.epochSince, reason: 'أول سحب بيبعت بداية الزمن');

    final second = await sync.pull();
    expect(calls, 2);
    expect(second.incremental, isTrue);
    expect(second.sales, 0);
    expect((await db.query('sales')).length, 1, reason: 'مفيش تكرار');
  });

  test('deleted_ids بتشيل الفاتورة نهائيًا من المحلي', () async {
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        final since = req.url.queryParameters['since'];
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': since == null ? [_saleRow()] : <dynamic>[],
              'deleted_ids': since == null ? <int>[] : [501],
              'server_time': '2026-12-26T14:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final sync = SalesSync(api: _client(mock), db: db);
    await sync.pull();
    final second = await sync.pull();
    expect(second.deleted, 1);
    expect(await db.query('sales'), isEmpty, reason: 'المحذوف نهائيًا بيتشال من المحلي');
    expect(await db.query('sale_items'), isEmpty, reason: 'بنودها بتتشال معاها');
  });

  test('المرتجع بيشتغل على فاتورة جاية من جهاز تاني', () async {
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        return http.Response(
            jsonEncode({'ok': true, 'rows': [_saleRow()], 'server_time': '2026-12-26T13:00:00Z'}),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true, 'rows': <dynamic>[]}), 200,
          headers: {'content-type': 'application/json'});
    });
    final api = _client(mock);
    await SalesSync(api: api, db: db).pull();

    final sale = (await db.query('sales')).single;
    final saleId = (sale['id'] as num).toInt();
    // بنود الفاتورة اتسحبت مع الفاتورة → شاشة المرتجع بتلاقيها.
    final lines = await ReturnRepository(db: db, api: api).returnableLines(saleId);
    expect(lines.length, 2);
    expect(lines.map((l) => l.productName), containsAll(['بانادول', 'فيتامين سي']));
  });

  test('بنود مش موجودة محليًا بتتسحب عند الطلب (ensureItems)', () async {
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        final row = Map<String, dynamic>.from(_saleRow())..remove('items');
        return http.Response(
            jsonEncode({'ok': true, 'rows': [row], 'server_time': '2026-12-26T13:00:00Z'}),
            200,
            headers: {'content-type': 'application/json'});
      }
      if (req.url.path == '/api/sales/501') {
        return http.Response(jsonEncode({'ok': true, 'sale': _saleRow()}), 200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final api = _client(mock);
    final sync = SalesSync(api: api, db: db);
    await sync.pull();
    final sale = (await db.query('sales')).single;
    final saleId = (sale['id'] as num).toInt();
    expect(await db.query('sale_items'), isEmpty);

    final lines = await ReturnRepository(db: db, api: api).returnableLines(saleId);
    expect(lines.length, 2, reason: 'البنود اتسحبت عند أول احتياج');
  });

  test('إجمالي الفواتير بيشمل كل الأجهزة', () async {
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': [_saleRow(total: 100), _saleRow(id: 502, code: 'TT03-000502', uuid: 'uuid-502', total: 50)],
              'server_time': '2026-12-26T13:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    await SalesSync(api: _client(mock), db: db).pull();
    final total = await ReturnRepository(db: db).invoicesTotal(todayOnly: false);
    expect(total, 150.0, reason: '100 من جهاز + 50 من جهاز تاني');
  });

  test('السيرفر لسه مالوش endpoint للفواتير: خطأ بس ومفيش بيانات ضاعت', () async {
    final mock = MockClient((req) async =>
        http.Response(jsonEncode({'ok': false, 'error': 'not found'}), 404,
            headers: {'content-type': 'application/json'}));
    final report = await SalesSync(api: _client(mock), db: db).pull();
    expect(report.error, isNotNull);
    expect(await db.query('sales'), isEmpty);
    expect((await db.query('batches')).length, 1);
  });

  test('returns[] كفواتير مستقلة مربوطة بالأصل بكود RT', () async {
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        return http.Response(
            jsonEncode({
              'ok': true,
              'delta': true,
              'rows': [_saleRow()],
              'returns': [
                {
                  'id': 801,
                  'code': 'RT-000005',
                  'sale_id': 501,
                  'sale_code': 'TT03-000501',
                  'total': 33.0,
                  'reason': 'صنف غلط',
                  'refund_method': 'cash',
                  'user_name': 'هدى',
                  'created_at': '2026-12-26T13:10:00.000',
                  'items': [
                    {'product_id': 11, 'product_name': 'بانادول', 'qty_strips': 1, 'unit_price': 33.0, 'total': 33.0},
                  ],
                }
              ],
              'server_time': '2026-12-26T13:15:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final report = await SalesSync(api: _client(mock), db: db).pull();
    expect(report.returns, 1);
    final ret = (await db.query('returns')).single;
    expect(ret['invoice_no'], 'RT-000005');
    expect((ret['total'] as num).toDouble(), 33.0);
    final sale = (await db.query('sales')).single;
    expect(ret['sale_id'], sale['id'], reason: 'مربوط بالفاتورة الأصلية');
    expect((await db.query('return_items')).length, 1);
  });

  test('reset:true بيستبدل المحلي بالكامل والكيرسور = server_time', () async {
    var first = true;
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        if (first) {
          return http.Response(
              jsonEncode({'ok': true, 'rows': [_saleRow()], 'server_time': '2026-12-26T10:00:00Z'}),
              200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(
            jsonEncode({
              'ok': true,
              'reset': true,
              'rows': [_saleRow(id: 900, code: 'TT03-000900', uuid: 'uuid-900', total: 10)],
              'server_time': '2026-12-26T15:00:00Z',
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final sync = SalesSync(api: _client(mock), db: db);
    await sync.pull();
    expect((await db.query('sales')).length, 1);

    first = false;
    await sync.pull();
    final rows = await db.query('sales');
    expect(rows.length, 1, reason: 'الاستبدال الكامل شال القديم');
    expect(rows.single['server_id'], 900);
    expect(await SyncCursor.since(db, SalesSync.salesKind, tenant: 'tt03'), '2026-12-26T15:00:00Z');
  });

  test('truncated + next_since بيكرر لحد ما يخلص', () async {
    var page = 0;
    final sinceUsed = <String?>[];
    final mock = MockClient((req) async {
      if (req.url.path == '/api/sales') {
        page++;
        sinceUsed.add(req.url.queryParameters['since']);
        final truncated = page < 3;
        return http.Response(
            jsonEncode({
              'ok': true,
              'rows': [_saleRow(id: 600 + page, code: 'TT03-00060$page', uuid: 'uuid-60$page', total: 10)],
              'server_time': '2026-12-26T16:0$page:00Z',
              'truncated': truncated,
              if (truncated) 'next_since': '2026-12-26T16:0$page:30Z',
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
    });
    final report = await SalesSync(api: _client(mock), db: db).pull();
    expect(page, 3, reason: '٣ صفحات لحد ما truncated اتشالت');
    expect(report.sales, 3);
    expect(sinceUsed[1], '2026-12-26T16:01:30Z', reason: 'الصفحة التانية بتبدأ من next_since');
    expect((await db.query('sales')).length, 3);
  });
}
