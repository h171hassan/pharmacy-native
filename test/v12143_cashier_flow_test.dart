import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:flutter/material.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/input_rules.dart';
import 'package:pharmacy_native/screens/login_screen.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/sync_engine.dart';

/// v1.21.43 — عيوب الكاشير/التعليق/المزامنة:
/// 1) الصنف اللي العلم المحلي بيقول إنه اتشال بيتأكد من السيرفر قبل المنع.
/// 2) الفاتورة المعلّقة بترجع بوحدتها الحقيقية (قرص/علبة/شريط) وفئتها.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });
  tearDown(() async => db.close());

  ApiClient clientReturning(Object body, {int status = 200}) => ApiClient(
        baseUrl: 'https://test.example',
        deviceId: 'dev-1',
        httpClient: MockClient((req) async => http.Response(
              jsonEncode(body),
              status,
              headers: {'content-type': 'application/json; charset=utf-8'},
            )),
      );

  group('الصنف «مش على السيرفر»: بنسأل السيرفر مش العلم المحلي', () {
    Future<int> seedRemoved({int serverId = 7, String barcode = '6221001'}) async {
      final products = ProductRepository(db: db);
      final id = await products.saveProduct(Product(
          name: 'أموكسيسيلين', barcode: barcode, priceStrip: 50, unitsPerBox: 20));
      await db.update('products', {'server_id': serverId, 'on_server': 0},
          where: 'id = ?', whereArgs: [id]);
      return id;
    }

    test('السيرفر شايفه مفعّل → يرجّع on ويصلّح العلم المحلي', () async {
      final id = await seedRemoved();
      final repo = ProductRepository(
        db: db,
        api: clientReturning({
          'ok': true,
          'rows': [
            {'id': 7, 'name': 'أموكسيسيلين', 'barcode': '6221001', 'active': 1}
          ]
        }),
      );

      expect(await repo.serverState(id), 'removed', reason: 'قبل: العلم المحلي بيقول اتشال');
      expect(await repo.verifyOnServer(id), 'on');
      expect(await repo.serverState(id), 'on', reason: 'بعد: اتصحح من السيرفر');
    });

    test('السيرفر شايفه متوقف → inactive (مش «اعمل تحديث»)', () async {
      final id = await seedRemoved();
      final repo = ProductRepository(
        db: db,
        api: clientReturning({
          'ok': true,
          'rows': [
            {'id': 7, 'name': 'أموكسيسيلين', 'barcode': '6221001', 'active': 0}
          ]
        }),
      );
      expect(await repo.verifyOnServer(id), 'inactive');
      expect(await repo.serverState(id), 'removed');
    });

    test('السيرفر مش لاقيه → missing', () async {
      final id = await seedRemoved();
      final repo = ProductRepository(
        db: db,
        api: clientReturning({'ok': true, 'rows': []}),
      );
      expect(await repo.verifyOnServer(id), 'missing');
    });

    test('مفيش اتصال → unknown (ما نمنعش بناءً على تخمين)', () async {
      final id = await seedRemoved();
      final repo = ProductRepository(
        db: db,
        api: ApiClient(
          baseUrl: 'https://test.example',
          deviceId: 'dev-1',
          httpClient: MockClient((req) async => http.Response('boom', 500)),
        ),
      );
      expect(await repo.verifyOnServer(id), 'unknown');
    });
  });

  group('تعليق الفاتورة واستكمالها', () {
    test('سطر بالقرص بيرجع قرص مش ١٠ شرائط، والفئة بتفضل', () async {
      final sales = SaleRepository(db: db);
      const line = CartLine(
        productId: 3,
        name: 'أموكسيسيلين',
        unitPrice: 5, // سعر القرص
        qty: 10, // ١٠ أقراص
        unit: SellUnit.unit,
        unitsPerBox: 20,
        unitsPerStrip: 10,
        unitLabel: 'قرص',
        category: 'مضاد حيوي',
        discount: 2,
      );
      final cart = const Cart().add(line);
      expect(line.strips, 1, reason: '١٠ أقراص = شريط واحد');

      final id = await sales.holdSale(cart, userName: 'كاشير');
      final held = await sales.heldSales();
      final resumed = sales.cartFromHeld(held.firstWhere((r) => (r['id'] as num).toInt() == id));

      expect(resumed, isNotNull);
      final back = resumed!.lines.single;
      expect(back.unit, SellUnit.unit, reason: 'الوحدة بتترجع زي ما كانت');
      expect(back.qty, 10);
      expect(back.strips, 1, reason: '١٠ أقراص = شريط، مش ١٠ شرائط');
      expect(back.unitPrice, 5, reason: 'سعر القرص مش سعر الشريط');
      expect(back.unitsPerStrip, 10);
      expect(back.unitLabel, 'قرص');
      expect(back.category, 'مضاد حيوي', reason: 'العروض بتتطابق بالفئة');
      expect(back.discount, 2);
      expect(back.total, 48);
      expect(cart.total, resumed.total);
    });

    test('سطر بالعلبة بيرجع علبة بكميتها', () async {
      final sales = SaleRepository(db: db);
      const line = CartLine(
        productId: 4,
        name: 'صنف',
        unitPrice: 200,
        qty: 2,
        unit: SellUnit.box,
        unitsPerBox: 20,
      );
      final id = await sales.holdSale(const Cart().add(line));
      final held = await sales.heldSales();
      final back = sales.cartFromHeld(held.firstWhere((r) => (r['id'] as num).toInt() == id))!.lines.single;
      expect(back.unit, SellUnit.box);
      expect(back.qty, 2);
      expect(back.strips, 40);
      expect(back.total, 400);
    });
  });

  group('رفض السيرفر أثناء المزامنة في الخلفية', () {
    test('فاتورة مرفوضة ٤٠٠ بتتعلم rejected والكمية بترجع ورصيد العميل يرجع', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'صنف', priceStrip: 100));
      // الصنف متزامن (عنده server_id) — عشان الفاتورة تتطلع للسيرفر فعلًا.
      await db.update('products', {'server_id': 11}, where: 'id = ?', whereArgs: [pid]);
      await products.saveBatch(
          Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 10));
      final customerId = await db.insert(
          'customers', {'name': 'أحمد', 'phone': '0100', 'balance': 0, 'server_id': 5});

      final sale = await SaleRepository(db: db).createSale(
        Cart().add(CartLine(productId: pid, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'credit',
        paid: 0,
        customerId: customerId,
        userName: 'حسن',
      );
      var batch = (await db.query('batches')).first;
      expect((batch['qty_strips'] as num).toDouble(), 8, reason: 'قبل: اخصم ٢');
      var customer = (await db.query('customers')).first;
      expect((customer['balance'] as num).toDouble(), 200);

      // الطابور: الفاتورة بس (الأصناف/التشغيلات خلصت قبل كده).
      await db.delete('outbox', where: "entity <> 'sale'");

      final client = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        tenantSlug: 'test-pharmacy',
        httpClient: MockClient((request) async {
          if (request.url.path.contains('/api/checkout')) {
            return http.Response(
                jsonEncode({'ok': false, 'error': 'صنف غير موجود'}), 400,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          return http.Response(jsonEncode({'ok': true}), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );
      await SyncEngine(api: client, db: db).push();

      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect(row['status'], 'rejected', reason: 'مش تفضل مكتملة والسيرفر مش شايفها');
      batch = (await db.query('batches')).first;
      expect((batch['qty_strips'] as num).toDouble(), 10, reason: 'الكمية رجعت للمخزون');
      customer = (await db.query('customers')).first;
      expect((customer['balance'] as num).toDouble(), 0, reason: 'رصيد العميل رجع');
      final queue = await db.query('outbox', where: "entity = 'sale'");
      expect(queue.single['status'], 'failed');
      expect((queue.single['last_error'] ?? '').toString(), contains('صنف غير موجود'));
    });
  });

  group('سحب الكتالوج ما يعلّمش أصناف موجودة إنها اتشالت', () {
    test('رد /api/products فاضي (200) → الكتالوج المحلي مايتعلّمش محذوف', () async {
      // صنفين متزامنين على الجهاز.
      final products = ProductRepository(db: db);
      final a = await products.saveProduct(Product(name: 'صنف أ', priceStrip: 10));
      final b = await products.saveProduct(Product(name: 'صنف ب', priceStrip: 20));
      await db.update('products', {'server_id': 1}, where: 'id = ?', whereArgs: [a]);
      await db.update('products', {'server_id': 2}, where: 'id = ?', whereArgs: [b]);

      final api = ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev-1',
        tenantSlug: 'tt03',
        httpClient: MockClient((req) async {
          final path = req.url.path;
          Map<String, dynamic> body;
          if (path == '/api/bootstrap') {
            // bootstrap بيرجّع عيّنة: صنف واحد بس.
            body = {
              'ok': true,
              'tenant': {'slug': 'tt03'},
              'products': [
                {'id': 1, 'name': 'صنف أ', 'price_strip': 10, 'stock_strips': 0, 'active': 1}
              ],
            };
          } else if (path == '/api/products') {
            // 200 بـrows فاضية — مش دليل إن الكتالوج فاضي.
            body = {'ok': true, 'rows': <dynamic>[], 'server_time': '2026-12-30T20:00:00Z'};
          } else {
            body = {'ok': true, 'rows': <dynamic>[], 'server_time': '2026-12-30T20:00:00Z'};
          }
          return http.Response(jsonEncode(body), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );

      await CatalogSync(api: api, db: db).pullAll();

      expect(await products.serverState(a), 'on');
      expect(await products.serverState(b), 'on',
          reason: 'صنف موجود على السيرفر مايتعلّمش «اتشال» بسبب رد ناقص');
    });
  });

  group('حدود الطول في الويندوز', () {
    test('حدود البريد والعنوان معرّفة', () {
      expect(InputRules.emailMax, 254);
      expect(InputRules.addressMax, 200);
    });

    testWidgets('خانة البريد في الدخول ما بتقبلش أكتر من ٢٥٤ حرف', (tester) async {
      await tester.binding.setSurfaceSize(const Size(480, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: buildPharmacyTheme(),
        home: LoginScreen(
          license: null,
          offlineNote: null,
          initialEmail: '',
          onLogin: ({required email, required password, required pin}) async {},
        ),
      ));
      await tester.pump();

      final field = find.byWidgetPredicate(
          (w) => w is TextField && (w.decoration?.hintText ?? '') == 'name@pharmacy.com');
      await tester.enterText(field, 'a' * 300);
      await tester.pump();
      final widget = tester.widget<TextField>(field);
      expect(widget.controller!.text.length, 254, reason: '٣٠٠ حرف كانوا بيقبلوا قبل كده');
    });
  });
}
