import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';

/// v1.21.49 — «الفواتير اللي ما اتزامنتش»: السبب ظاهر وإعادة المحاولة ممكنة،
/// وتبعية صنف/عميل لسه ما اترفعش ما بتوقفش الطابور كله.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;
  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  Future<int> unsyncedSale({String invoice = 'MN01-000001', String? error, String status = 'pending'}) async {
    final saleId = await db.insert('sales', {
      'invoice_no': invoice,
      'status': 'completed',
      'total': 126,
      'created_at': '2026-12-31T07:57:00.000',
    });
    await db.insert('outbox', {
      'entity': 'sale',
      'op': 'create',
      'local_id': saleId,
      'status': status,
      'attempts': 2,
      'last_error': error,
      'created_at': '2026-12-31T07:57:00.000',
    });
    return saleId;
  }

  test('الفواتير اللي ما اتزامنتش بتيجي بسببها من الطابور', () async {
    await unsyncedSale(error: 'في صنف في الفاتورة لسه ما اتزامنش — لازم الصنف يتزامن الأول');
    // فاتورة متزامنة: ممنوع تظهر.
    final synced = await db.insert('sales', {
      'server_id': 9001,
      'invoice_no': 'DN02-000001',
      'status': 'completed',
      'total': 50,
      'created_at': '2026-12-31T06:00:00.000',
    });
    expect(synced, greaterThan(0));
    // فاتورة مرفوضة نهائيًا: مشكلة تانية مش «لسه ما اتزامنتش».
    await db.insert('sales', {
      'invoice_no': 'MN01-000002',
      'status': 'rejected',
      'total': 30,
      'created_at': '2026-12-31T06:30:00.000',
    });

    final rows = await SaleRepository(db: db).unsyncedSales();
    expect(rows.length, 1);
    expect(rows.single['invoice_no'], 'MN01-000001');
    expect(rows.single['last_error'], contains('لازم الصنف يتزامن الأول'));
    expect(rows.single['outbox_status'], 'pending');
  });

  test('فاتورة ملغاة قبل المزامنة: تظهر بسببها مش تختفي في صمت', () async {
    final saleId = await db.insert('sales', {
      'invoice_no': 'MN01-000010',
      'status': 'cancelled',
      'total': 126,
      'created_at': '2026-12-31T07:57:16.000',
    });
    await db.insert('outbox', {
      'entity': 'sale',
      'op': 'create',
      'local_id': saleId,
      'status': 'pending',
      'attempts': 0,
      'created_at': '2026-12-31T07:57:16.000',
    });
    // معلّقة محلية (مالهاش سطر طابور) — مش من شغل الشاشة دي.
    await db.insert('sales', {
      'invoice_no': 'HOLD-000001',
      'status': 'cancelled',
      'total': 50,
      'created_at': '2026-12-31T00:34:41.000',
    });

    final rows = await SaleRepository(db: db).unsyncedSales();
    expect(rows.length, 1, reason: 'الملغاة اللي كان ليها سطر طابور بس');
    expect(rows.single['invoice_no'], 'MN01-000010');
    expect(rows.single['status'], 'cancelled');
  });

  test('إجمالي القايمة = صافي الصفوف المعروضة بعد المرتجعات', () async {
    final repo = ReturnRepository(db: db);
    Future<int> sale(String code, String status, double total) => db.insert('sales', {
          'invoice_no': code,
          'status': status,
          'total': total,
          'created_at': DateTime.now().toIso8601String(),
        });
    final a = await sale('A-1', 'completed', 126);
    await sale('A-2', 'completed', 315);
    final b = await sale('A-3', 'partial_return', 879);
    final c = await sale('A-4', 'returned', 126);
    await db.insert('returns', {'sale_id': b, 'total': 315, 'created_at': '2026-12-31T06:55:47.000'});
    await db.insert('returns', {'sale_id': c, 'total': 126, 'created_at': '2026-12-31T05:56:54.000'});
    expect(a, greaterThan(0));

    final total = await repo.invoicesTotal(todayOnly: true);
    // 126 + 315 + (879-315) + (126-126) = 1005
    expect(total, 1005, reason: 'نفس الصفوف اللي بتتعرض، ناقص المرتجعات');
  });

  test('الصفوف الوهمية (معلّقة اتقفلت من غير رقم/سطور/طابور) بتتشال', () async {
    final repo = SaleRepository(db: db);
    // وهمي: ملغاة، من غير رقم، من غير سطور، من غير طابور.
    await db.insert('sales', {
      'status': 'cancelled',
      'total': 126,
      'created_at': '2026-12-31T07:57:16.000',
    });
    // مش وهمي: ملغاة بس ليها سطر طابور (اتلغت قبل المزامنة) → تفضل.
    final queued = await db.insert('sales', {
      'invoice_no': 'MN01-000010',
      'status': 'cancelled',
      'total': 126,
      'created_at': '2026-12-31T07:57:17.000',
    });
    await db.insert('outbox', {
      'entity': 'sale',
      'op': 'create',
      'local_id': queued,
      'status': 'pending',
      'attempts': 0,
      'created_at': '2026-12-31T07:57:17.000',
    });
    // مش وهمي: فاتورة حقيقية مكتملة.
    final real = await db.insert('sales', {
      'invoice_no': 'DN02-000042',
      'status': 'completed',
      'total': 315,
      'created_at': '2026-12-31T06:54:21.000',
    });

    final removed = await repo.purgePhantomSales();
    expect(removed, 1);
    final left = (await db.query('sales')).map((r) => r['id']).toList();
    expect(left, containsAll([queued, real]));
    expect(left.length, 2);
  });

  test('تكرار محلي (نفس client_uuid/رقم الفاتورة) بيتشال', () async {
    final repo = SaleRepository(db: db);
    final first = await db.insert('sales', {
      'invoice_no': 'MN01-000020',
      'client_uuid': 'cu-dup',
      'status': 'completed',
      'total': 100,
      'created_at': '2026-12-31T07:00:00.000',
    });
    await db.insert('sales', {
      'invoice_no': 'MN01-000020',
      'client_uuid': 'cu-dup',
      'status': 'completed',
      'total': 100,
      'created_at': '2026-12-31T07:00:01.000',
    });
    final removed = await repo.dedupeLocalSales();
    expect(removed, 1);
    final left = await db.query('sales');
    expect(left.length, 1);
    expect(left.single['id'], first);
  });

  test('إعادة المحاولة بترجّع سطر الطابور pending وتصفّر المحاولات', () async {
    final saleId = await unsyncedSale(error: 'خطأ قديم', status: 'failed');
    await SaleRepository(db: db).retrySync(saleId);
    final out = (await db.query('outbox', where: 'local_id = ?', whereArgs: [saleId])).single;
    expect(out['status'], 'pending');
    expect(out['attempts'], 0);
    expect(out['last_error'], isNull);
  });

  test('فاتورة من غير سطر طابور: إعادة المحاولة بتعمل سطر جديد', () async {
    final saleId = await db.insert('sales', {
      'invoice_no': 'MN01-000003',
      'status': 'completed',
      'total': 20,
      'created_at': '2026-12-31T07:00:00.000',
    });
    await SaleRepository(db: db).retrySync(saleId);
    final out = await db.query('outbox', where: 'local_id = ?', whereArgs: [saleId]);
    expect(out.length, 1);
    expect(out.single['status'], 'pending');
  });

  test('صنف لسه ما اتزامنش: الفاتورة تتأجل مش تفشل، والطابور يكمّل', () async {
    // صنف محلي من غير server_id — الفاتورة بتاعته مينفعش تترفع.
    final pid = await db.insert('products', {'name': 'صنف محلي', 'price_strip': 10, 'is_active': 1});
    final saleId = await db.insert('sales', {
      'invoice_no': 'MN01-000004',
      'status': 'completed',
      'total': 10,
      'created_at': '2026-12-31T07:10:00.000',
    });
    await db.insert('sale_items', {
      'sale_id': saleId,
      'product_id': pid,
      'product_name': 'صنف محلي',
      'qty_strips': 1,
      'unit': 'strip',
      'unit_factor': 1,
      'qty': 1,
      'price': 10,
      'total': 10,
    });
    await db.insert('outbox', {
      'entity': 'sale',
      'op': 'create',
      'local_id': saleId,
      'payload': jsonEncode({
        'client_uuid': 'cu-1',
        'total': 10,
        'items': [
          {'local_product_id': pid, 'qty_strips': 1, 'unit_price': 10, 'total': 10}
        ],
      }),
      'status': 'pending',
      'attempts': 0,
      'created_at': '2026-12-31T07:10:00.000',
    });

    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev-1',
      tenantSlug: 'tt03',
      httpClient: MockClient((req) async => http.Response('{}', 200)),
    );
    final report = await SyncEngine(api: api, db: db).push();

    final out = (await db.query('outbox', where: 'local_id = ?', whereArgs: [saleId])).single;
    expect(out['status'], 'pending', reason: 'ما تفشلش — تتأجل لحد ما الصنف يترفع');
    expect('${out['last_error']}', contains('لازم الصنف يتزامن الأول'));
    expect(report.failed, 0);
    expect(report.deferred, 1);
  });


}
