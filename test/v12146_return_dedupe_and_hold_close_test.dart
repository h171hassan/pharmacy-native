import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sales_sync.dart';

/// v1.21.46 — فاتورة واحدة ما تبقاش سطرين، ومعلّقة مقفولة ما ترجعش معلّقة.
///
/// 1) فاتورة اتعملت على الجهاز (سطور محلية من غير server_id) واتسحبت تاني من
///    السيرفر: قبل كده السحب كان بيضيف سطر تاني لنفس الصنف، فشيت المرتجع
///    يعرض الصنف مرتين والكمية القابلة للمرتجع تتحسب مرتين.
/// 2) فاتورة معلّقة اتكملت واتصرفت (أو اتلغت) محليًا: السحب ما يرجّعهاش معلّقة.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  ApiClient client(MockClient mock) => ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev-1',
        tenantSlug: 'tt03',
        httpClient: mock,
      )..sessionCookie = 'x';

  Map<String, dynamic> saleRow({
    required int id,
    required String clientUuid,
    String status = 'completed',
    List<Map<String, dynamic>> items = const [],
  }) =>
      {
        'id': id,
        'code': 'DN02-${id.toString().padLeft(6, '0')}',
        'client_uuid': clientUuid,
        'status': status,
        'total': 126.0,
        'subtotal': 126.0,
        'created_at': '2026-12-31T05:56:00Z',
        'items': items,
      };

  Future<int> localProduct() async => db.insert('products', {
        'name': 'أتورفاستاتين 20 مجم 30 قرص',
        'price_strip': 42,
        'price_box': 126,
        'units_per_box': 3,
        'tablets_per_strip': 10,
        'is_active': 1,
        'on_server': 1,
        'server_id': 1009,
      });

  test('فاتورة الجهاز اللي اتسحبت من السيرفر: سطر واحد مش اتنين', () async {
    final pid = await localProduct();
    final localSale = await db.insert('sales', {
      'client_uuid': 'cu-1',
      'invoice_no': 'DN02-000040',
      'status': 'completed',
      'subtotal': 126,
      'total': 126,
      'created_at': '2026-12-31T05:56:00.000',
    });
    // السطر المحلي زي ما createSale بيكتبه: من غير server_id.
    await db.insert('sale_items', {
      'sale_id': localSale,
      'product_id': pid,
      'product_name': 'أتورفاستاتين 20 مجم 30 قرص',
      'qty_strips': 3,
      'unit': 'box',
      'unit_factor': 3,
      'qty': 1,
      'price': 42,
      'total': 126,
    });

    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'ok': true,
          'rows': [
            saleRow(id: 3133, clientUuid: 'cu-1', items: [
              {
                'id': 3369,
                'product_id': 1009,
                'product_name': 'أتورفاستاتين 20 مجم 30 قرص',
                'qty_strips': 3,
                'unit': 'box',
                'unit_factor': 3,
                'qty_units': 1,
                'unit_price': 42,
                'total': 126,
              }
            ])
          ],
          'server_time': '2026-12-31T06:00:00Z',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));

    final report = await SalesSync(api: client(mock), db: db).pull();
    expect(report.error, isNull);

    final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [localSale]);
    expect(items.length, 1, reason: 'سطر واحد للصنف — مش سطر محلي + سطر من السحب');
    expect(items.single['server_id'], 3369, reason: 'نفس السطر أخد server_id بدل التكرار');

    final lines = await ReturnRepository(db: db).returnableLines(localSale);
    expect(lines.length, 1, reason: 'شيت المرتجع بيعرض الصنف مرة واحدة');
    expect(lines.single.soldStrips, 3);
    expect(lines.single.pricePerStrip, 42);
  });

  test('فاتورة قديمة فيها سطرين متطابقين: الشيت يعرضهم مرة واحدة', () async {
    final pid = await localProduct();
    final sale = await db.insert('sales', {
      'invoice_no': 'DN02-000039',
      'status': 'completed',
      'total': 126,
      'created_at': '2026-12-31T05:00:00.000',
    });
    for (var i = 0; i < 2; i++) {
      await db.insert('sale_items', {
        'sale_id': sale,
        'product_id': pid,
        'product_name': 'أتورفاستاتين 20 مجم 30 قرص',
        'qty_strips': 3,
        'unit': 'box',
        'unit_factor': 3,
        'qty': 1,
        'price': 42,
        'total': 126,
      });
    }

    final lines = await ReturnRepository(db: db).returnableLines(sale);
    expect(lines.length, 1);
    expect(lines.single.soldStrips, 3, reason: 'المباع 3 شرائط مش 6');
  });

  test('مرتجع اتسحب من السيرفر يغيّر حالة الفاتورة محليًا (كامل/جزئي)', () async {
    await localProduct();
    final full = await db.insert('sales', {
      'server_id': 90,
      'invoice_no': 'DN02-000090',
      'status': 'completed',
      'total': 126,
      'created_at': '2026-12-31T05:00:00.000',
    });
    final part = await db.insert('sales', {
      'server_id': 91,
      'invoice_no': 'DN02-000091',
      'status': 'completed',
      'total': 126,
      'created_at': '2026-12-31T05:10:00.000',
    });

    var call = 0;
    final mock = MockClient((req) async {
      call++;
      return http.Response(
          jsonEncode({
            'ok': true,
            'rows': <dynamic>[],
            'returns': call == 1
                ? [
                    {
                      'id': 500,
                      'sale_id': 90,
                      'code': 'RET-1',
                      'total': 126.0,
                      'created_at': '2026-12-31T06:00:00Z',
                      'items': <dynamic>[],
                    }
                  ]
                : [
                    {
                      'id': 501,
                      'sale_id': 91,
                      'code': 'RET-2',
                      'total': 40.0,
                      'created_at': '2026-12-31T06:05:00Z',
                      'items': <dynamic>[],
                    }
                  ],
            'server_time': '2026-12-31T06:10:00Z',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });

    await SalesSync(api: client(mock), db: db).pull();
    await SalesSync(api: client(mock), db: db).pull();

    final a = (await db.query('sales', where: 'id = ?', whereArgs: [full])).single;
    final b = (await db.query('sales', where: 'id = ?', whereArgs: [part])).single;
    expect(a['status'], 'returned', reason: 'مرتجع بكامل الإجمالي');
    expect(b['status'], 'partial_return', reason: 'مرتجع جزئي');
  });

  test('إلغاء فاتورة على السيرفر بيوصل بالسحب التفاضلي (status=cancelled)', () async {
    await localProduct();
    final sale = await db.insert('sales', {
      'server_id': 3137,
      'invoice_no': 'DN02-000099',
      'status': 'completed',
      'total': 60,
      'created_at': '2026-12-31T05:00:00.000',
    });

    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'ok': true,
          'rows': [
            saleRow(id: 3137, clientUuid: 'cu-x', status: 'cancelled', items: [
              {
                'id': 3372,
                'product_id': 1009,
                'product_name': 'أتورفاستاتين 20 مجم 30 قرص',
                'qty_strips': 1,
                'unit': 'strip',
                'unit_factor': 1,
                'qty_units': 1,
                'unit_price': 60,
                'total': 60,
              }
            ])
          ],
          'server_time': '2026-12-31T06:55:00Z',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));

    await SalesSync(api: client(mock), db: db).pull();

    final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale])).single;
    expect(row['status'], 'cancelled', reason: 'الإلغاء لازم يوصل الأجهزة التانية');
  });

  test('معلّقة مقفولة محليًا ما ترجعش معلّقة من السحب', () async {
    await localProduct();
    final sale = await db.insert('sales', {
      'server_id': 77,
      'client_uuid': 'cu-h',
      'invoice_no': 'HOLD-77',
      'status': 'cancelled',
      'total': 126,
      'created_at': '2026-12-31T05:00:00.000',
    });

    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'ok': true,
          'rows': [saleRow(id: 77, clientUuid: 'cu-h', status: 'held')],
          'server_time': '2026-12-31T06:00:00Z',
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));

    await SalesSync(api: client(mock), db: db).pull();

    final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale])).single;
    expect(row['status'], 'cancelled', reason: 'المعلّقة اللي اتقفلت ما تظهرش تاني في القايمة');
  });
}
