import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/cash_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// الفحص المالي للكاشير: كل بند بيتثبت باختبار بأرقامه.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  // صنف ٥٠٠ مجم ١٢ كبسولة: علبة = ٤ شريط = ٤٨ كبسولة، الشريط بـ ١٠٠.
  const amox = Product(
    name: 'أموكسيسيل 500 مجم',
    priceStrip: 100,
    unitsPerBox: 4,
    unitsPerStrip: 12,
    unitKind: 'capsule',
  );

  Future<int> seed({double priceStrip = 100, int stripsPerBox = 4, int perStrip = 12, int qty = 100}) async {
    final repo = ProductRepository(db: db);
    final id = await repo.saveProduct(Product(
      name: 'أموكسيسيل 500 مجم',
      priceStrip: priceStrip,
      unitsPerBox: stripsPerBox,
      unitsPerStrip: perStrip,
      unitKind: 'capsule',
    ));
    await repo.saveBatch(Batch(productId: id, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: qty));
    return id;
  }

  group('١) حساب السطر وتحويل الوحدات', () {
    test('علبة = ٤ شريط = ٤٨ كبسولة، والأسعار متسقة بالقرش', () {
      expect(amox.boxPrice, 400);
      // سعر القرص بيتقرب لقرشين (زي السيرفر)، فـ٤٨ قرص = ٣٩٩.٨٤ مش ٤٠٠ بالظبط.
      expect(round2(amox.singleUnitPrice * 48), 399.84);
      expect(round2(amox.stripPrice * 4), amox.boxPrice);
      const box = CartLine(productId: 1, name: 'x', unitPrice: 400, qty: 1, unit: SellUnit.box, unitsPerBox: 4);
      const strip = CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 3, unit: SellUnit.strip);
      const unit = CartLine(
          productId: 1, name: 'x', unitPrice: 8.33, qty: 5, unit: SellUnit.unit, unitsPerStrip: 12, unitLabel: 'كبسولة');
      expect(box.strips, 4);
      expect(strip.strips, 3);
      expect(unit.strips, closeTo(0.4167, 0.001));
      expect(box.total, 400);
      expect(strip.total, 300);
      expect(unit.total, 41.65);
      // سعر الشريط المستنتج من سطر العلبة والقرص واحد.
      expect(box.stripUnitPrice, 100);
      expect(unit.stripUnitPrice, closeTo(99.96, 0.01));
    });

    test('٣ شرائط + ٥ كبسولات = كمية صحيحة بالوحدة الأساسية', () {
      const cart = Cart(lines: [
        CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 3),
        CartLine(productId: 1, name: 'x', unitPrice: 8.33, qty: 5, unit: SellUnit.unit, unitsPerStrip: 12),
      ]);
      expect(cart.stripsCount, closeTo(3.4167, 0.001));
      expect(cart.subtotal, 341.65);
    });
  });

  group('٢) الخصم', () {
    test('خصم السطر والفاتورة بيتحسبوا مرة واحدة', () {
      const cart = Cart(lines: [
        CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 5, discount: 50),
      ], invoiceDiscount: 25);
      expect(cart.subtotal, 500);
      expect(cart.linesDiscount, 50);
      expect(cart.total, 425);
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 5)],
        manualDiscount: cart.linesDiscount + cart.invoiceDiscount,
      );
      expect(totals.discountApplied, 75);
      expect(totals.total, 425);
    });

    test('الخصم مش بيتخطى الإجمالي', () {
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 1)],
        manualDiscount: 500,
      );
      expect(totals.discountApplied, 100);
      expect(totals.total, 0);
    });
  });

  group('٣) الضريبة', () {
    test('بتتحسب على الصافي بعد الخصم', () {
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 1000, qty: 1)],
        manualDiscount: 100,
        taxRate: 14,
      );
      expect(totals.taxAmount, 126);
      expect(totals.total, 1026);
    });

    test('الضريبة الشاملة بتستخرج من الإجمالي', () {
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 1140, qty: 1)],
        taxRate: 14,
        taxIncluded: true,
      );
      expect(totals.taxAmount, 140);
      expect(totals.total, 1140);
    });
  });

  group('٤) التقريب', () {
    test('التقريب مرة واحدة في الآخر مش على كل سطر', () {
      final totals = computeTotals(const [
        PricingLine(productId: 1, category: '', unitPrice: 33.333, qty: 1),
        PricingLine(productId: 2, category: '', unitPrice: 33.333, qty: 1),
        PricingLine(productId: 3, category: '', unitPrice: 33.333, qty: 1),
      ]);
      expect(totals.subtotal, 100);
      final rounded = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 100.62, qty: 1)],
        roundingStep: 0.25,
      );
      expect(rounded.total, 100.5);
      expect(rounded.roundingAmount, -0.12);
    });
  });

  group('٥) الإجمالي والمدفوع والباقي', () {
    test('الباقي = المدفوع − الإجمالي ومفيش سالب', () {
      final pay = CheckoutMath.settle(425, 500);
      expect(pay.change, 75);
      expect(pay.due, 0);
      final short = CheckoutMath.settle(425, 400);
      expect(short.change, 0);
      expect(short.due, 25);
    });
  });

  group('٦) الدفع المقسّم', () {
    test('مجموع الأجزاء = الإجمالي بالظبط', () {
      final s = CashMath.split(total: 425, cash: 100, card: 200, wallet: 125);
      expect(s.total, 425);
      expect(s.parts.values.fold<double>(0, (a, b) => a + b), 425);
    });

    test('الزيادة بترد باقي والنقص بيتحول آجل لو فيه عميل', () {
      final over = CashMath.split(total: 100, cash: 150);
      expect(over.total, 100);
      expect(over.cash, 100);
      final credit = CashMath.split(total: 425, cash: 100, card: 100, allowCredit: true);
      expect(credit.credit, 225);
      expect(credit.paid, 200);
      final noCustomer = CashMath.split(total: 425, cash: 100, card: 100);
      expect(noCustomer.credit, 0);
      expect(noCustomer.cash, 325);
    });
  });

  group('٧) الآجل', () {
    test('بيزوّد رصيد العميل بالظبط ومرة واحدة', () async {
      final id = await seed(qty: 10);
      final customerId = await db.insert('customers', {'name': 'عميل', 'phone': '0100', 'balance': 0});
      final repo = SaleRepository(db: db);
      final sale = await repo.createSale(
        Cart(lines: [CartLine(productId: id, name: 'أموكسيسيل', unitPrice: 400, qty: 1, unit: SellUnit.box, unitsPerBox: 4)]),
        paymentMethod: 'credit',
        paid: 0,
        customerId: customerId,
      );
      expect(sale.total, 400);
      var rows = await db.query('customers', where: 'id = ?', whereArgs: [customerId]);
      expect((rows.first['balance'] as num).toDouble(), 400);
      final saleRow = await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId]);
      expect((saleRow.first['paid_credit'] as num).toDouble(), 400);
      expect((saleRow.first['paid_cash'] as num).toDouble(), 0);

      await repo.createSale(
        Cart(lines: [CartLine(productId: id, name: 'أموكسيسيل', unitPrice: 100, qty: 2)]),
        paymentMethod: 'credit',
        paid: 0,
        customerId: customerId,
      );
      rows = await db.query('customers', where: 'id = ?', whereArgs: [customerId]);
      expect((rows.first['balance'] as num).toDouble(), 600);
    });
  });

  group('٨) المرتجع', () {
    test('مش بيرجع أكتر من المتبقي وبيخصم من درج الوردية', () async {
      await seed(qty: 20);
      final repo = SaleRepository(db: db);
      final sale = await repo.createSale(
        const Cart().add(CartLine(productId: 1, name: 'أموكسيسيل', unitPrice: 100, qty: 4)),
        paymentMethod: 'cash',
        paid: 400,
      );
      await db.update('sales', {'server_id': 999}, where: 'id = ?', whereArgs: [sale.saleId]);

      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(sale.saleId);
      expect(lines.first.remaining, 4);
      final tooMany = ReturnMath.plan({1: 5}, lines);
      expect(tooMany.ok, isFalse, reason: 'مش بيرجع أكتر من المتبقي');

      final invoice = (await returns.invoices()).first;
      final plan = ReturnMath.plan({1: 4}, lines);
      final done = await returns.createReturn(invoice: invoice, plan: plan, reason: 'إغلاق');
      expect(done.total, 400);

      final shift = ShiftRepository(db: db);
      final refunds = await shift.cashRefundsSince('2000-01-01T00:00:00');
      expect(refunds, 400);
    });
  });

  group('٩) المخزون', () {
    test('بينزل مرة واحدة بالوحدة الأساسية (شريط) مع تحويل الوحدات', () async {
      final id = await seed(qty: 10);
      await SaleRepository(db: db).createSale(
        Cart(lines: [
          CartLine(productId: id, name: 'أموكسيسيل', unitPrice: 400, qty: 1, unit: SellUnit.box, unitsPerBox: 4),
          CartLine(productId: id, name: 'أموكسيسيل', unitPrice: 8.33, qty: 6, unit: SellUnit.unit, unitsPerStrip: 12),
        ]),
        paymentMethod: 'cash',
        paid: 449.98,
      );
      final rows = await db.query('batches', where: 'product_id = ?', whereArgs: [id]);
      // ٤ شرائط علبة + ٦ كبسولات (نص شريط) = ٤.٥ شريط
      expect((rows.first['qty_strips'] as num).toDouble(), 5.5);
    });
  });

  group('١٠) الوردية والخزنة', () {
    test('الدرج المتوقع = كاش بس، ومبيعات الكاش بتشمل الدفع المقسّم', () async {
      final id = await seed(qty: 100);
      final repo = SaleRepository(db: db);
      await repo.createSale(const Cart().add(CartLine(productId: id, name: 'x', unitPrice: 100, qty: 1)),
          paymentMethod: 'cash', paid: 100);
      await repo.createSale(const Cart().add(CartLine(productId: id, name: 'x', unitPrice: 100, qty: 1)),
          paymentMethod: 'card', paid: 100);
      await repo.createSale(const Cart().add(CartLine(productId: id, name: 'x', unitPrice: 100, qty: 1)),
          paymentMethod: 'split', paid: 50, paidParts: {'cash': 50, 'card': 50});

      final shift = ShiftRepository(db: db);
      final cash = await shift.cashSalesSince('2000-01-01T00:00:00');
      expect(cash, 150, reason: 'كاش ١٠٠ + نص المقسّمة، والكارت بره الدرج');
      final expected = CashMath.expectedCash(
          openingCash: 500, cashSales: cash, cashRefunds: 20, cashExpenses: 30);
      expect(expected, 600);
      expect(CashMath.difference(counted: 590, expected: expected), -10);
    });
  });

  group('١١) تماسك الفاتورة المحلية', () {
    test('مجموع السطور = إجمالي الفاتورة', () async {
      final id = await seed(qty: 20);
      final sale = await SaleRepository(db: db).createSale(
        Cart(lines: [
          CartLine(productId: id, name: 'أموكسيسيل', unitPrice: 400, qty: 1, unit: SellUnit.box, unitsPerBox: 4),
          CartLine(productId: id, name: 'أموكسيسيل', unitPrice: 100, qty: 2),
        ]),
        paymentMethod: 'cash',
        paid: 600,
      );
      final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [sale.saleId]);
      final sum = items.fold<double>(0, (a, r) => a + (r['total'] as num).toDouble());
      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect(sum, (row['total'] as num).toDouble());
    });
  });

  group('١٢) مطابقة معادلة السيرفر', () {
    test('١٠ حالات بأرقام محسوبة بالسيرفر', () {
      final cases = <Map<String, dynamic>>[
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 2)],
          'total': 200.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 33.33, qty: 3)],
          'total': 99.99,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 936, qty: 1)],
          'manual': 36.0,
          'total': 900.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: 'ألبان', unitPrice: 100, qty: 2)],
          'offers': const [Offer(title: 'عرض', discountPercent: 10, category: 'ألبان')],
          'total': 180.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 500, qty: 1)],
          'coupon': 50.0,
          'total': 450.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 500, qty: 1)],
          'loyalty': 5.0,
          'total': 495.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 1000, qty: 1)],
          'tax': 14.0,
          'total': 1140.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 1140, qty: 1)],
          'tax': 14.0,
          'included': true,
          'total': 1140.0,
        },
        {
          'lines': const [PricingLine(productId: 1, category: '', unitPrice: 100.3, qty: 1)],
          'rounding': 0.5,
          'total': 100.5,
        },
        {
          'lines': const [PricingLine(productId: 1, category: 'ألبان', unitPrice: 250, qty: 4)],
          'offers': const [Offer(title: 'عرض', discountPercent: 10, category: 'ألبان')],
          'manual': 50.0,
          'tax': 14.0,
          'total': 969.0,
        },
      ];
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final totals = computeTotals(
          c['lines'] as List<PricingLine>,
          offers: (c['offers'] as List<Offer>?) ?? const [],
          manualDiscount: (c['manual'] as double?) ?? 0,
          couponDiscount: (c['coupon'] as double?) ?? 0,
          loyaltyDiscount: (c['loyalty'] as double?) ?? 0,
          taxRate: (c['tax'] as double?) ?? 0,
          taxIncluded: (c['included'] as bool?) ?? false,
          roundingStep: (c['rounding'] as double?) ?? 0,
        );
        expect(totals.total, c['total'], reason: 'حالة ${i + 1}');
      }
    });
  });

  group('السلة: صنف واحد = سطر واحد', () {
    test('نفس الصنف بنفس الوحدة بيزوّد الكمية على نفس السطر', () {
      var cart = const Cart().add(const CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 2));
      cart = cart.add(const CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 3));
      expect(cart.lines.length, 1);
      expect(cart.lines.first.qty, 5);
      expect(cart.subtotal, 500);
    });

    test('تغيير الوحدة لنفس الصنف يفضل على نفس السطر بتحويل صحيح', () {
      // علبة (٤ شرائط) + ٢ شريط = ٦ شرائط على سطر واحد
      var cart = const Cart().add(const CartLine(
          productId: 1, name: 'x', unitPrice: 400, qty: 1, unit: SellUnit.box, unitsPerBox: 4, unitsPerStrip: 12));
      cart = cart.add(const CartLine(
          productId: 1, name: 'x', unitPrice: 100, qty: 2, unit: SellUnit.strip, unitsPerBox: 4, unitsPerStrip: 12));
      expect(cart.lines.length, 1);
      expect(cart.lines.first.unit, SellUnit.strip);
      expect(cart.lines.first.qty, 6);
      expect(cart.lines.first.total, 600);

      // ونفس الصنف بالقرص كمان: ٦ شرائط + ١٢ قرص = ٧ شرائط
      cart = cart.add(const CartLine(
          productId: 1,
          name: 'x',
          unitPrice: 8.33,
          qty: 12,
          unit: SellUnit.unit,
          unitsPerBox: 4,
          unitsPerStrip: 12));
      expect(cart.lines.length, 1);
      expect(cart.lines.first.unit, SellUnit.unit);
      expect(cart.lines.first.qty, 84);
      expect(cart.lines.first.strips, 7);
      expect(cart.lines.first.total, 699.72);
    });

    test('الكمية فوق المتاح بتتعلّم كزيادة على المخزون', () {
      const line = CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 5, availableStrips: 3);
      expect(line.overStock, isTrue);
      const ok = CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 3, availableStrips: 3);
      expect(ok.overStock, isFalse);
    });
  });

  group('كود الصيدلية والباركود', () {
    test('بادئة الباركود من السيرفر + تسلسل محلي ٦ أرقام', () async {
      await db.insert('app_meta', {'key': 'pharmacy_code', 'value': 'TT03'});
      await db.insert('app_meta', {'key': 'barcode_prefix', 'value': '7201'});
      PharmacyCode.resetForTests();
      final repo = ProductRepository(db: db);
      final a = await repo.saveProduct(const Product(name: 'صنف أ'));
      final b = await repo.saveProduct(const Product(name: 'صنف ب'));
      final rows = await db.query('products', orderBy: 'id');
      expect(rows[0]['barcode'], '7201000001');
      expect(rows[1]['barcode'], '7201000002');
      expect(a, greaterThan(0));
      expect(b, greaterThan(a));
    });

    test('من غير بادئة الباركود بياخد كود الصيدلية', () async {
      await db.insert('app_meta', {'key': 'pharmacy_code', 'value': 'TT03'});
      PharmacyCode.resetForTests();
      final repo = ProductRepository(db: db);
      await repo.saveProduct(const Product(name: 'صنف'));
      final rows = await db.query('products');
      expect(rows.first['barcode'], 'TT03-000001');
    });

    test('بيقرا الكود والبادئة من /api/context', () async {
      PharmacyCode.resetForTests();
      await PharmacyCode.saveContext({
        'tenant': {'code': 'TT03', 'pharmacy_code': 'TT03', 'barcode_prefix': '7201'},
      });
      expect(await PharmacyCode.current(), 'TT03');
      expect(await PharmacyCode.barcodePrefix(db), '7201');
      expect(sellUnitCode(SellUnit.strip), 'strip');
      expect(sellUnitCode(SellUnit.box), 'box');
      expect(sellUnitCode(SellUnit.unit), 'unit');
    });
  });

  group('اختيار الوحدة في الكاشير (علبة ٩٣٦ / شريط ٧٨)', () {
    test('«شريط» يضيف بسعر الشريط وكمية شريط واحد', () {
      final price = unitPriceFor(SellUnit.strip, box: 936, strip: 78, single: 6.5);
      expect(price, 78);
      final cart = const Cart().add(CartLine(
          productId: 2074, name: 'أموكسيسيل 500 مجم', unitPrice: price, qty: 1, unit: SellUnit.strip, unitsPerBox: 12));
      expect(cart.lines.single.unit, SellUnit.strip);
      expect(cart.lines.single.qty, 1);
      expect(cart.lines.single.strips, 1);
      expect(cart.lines.single.total, 78);
      expect(cart.subtotal, 78);
    });

    test('«علبة» يضيف بسعر العلبة و١٢ شريط', () {
      final price = unitPriceFor(SellUnit.box, box: 936, strip: 78, single: 6.5);
      expect(price, 936);
      final cart = const Cart().add(CartLine(
          productId: 2074, name: 'أموكسيسيل', unitPrice: price, qty: 1, unit: SellUnit.box, unitsPerBox: 12));
      expect(cart.lines.single.strips, 12);
      expect(cart.lines.single.total, 936);
      expect(cart.subtotal, 936);
    });

    test('«قرص» يضيف بسعر القرص', () {
      final price = unitPriceFor(SellUnit.unit, box: 936, strip: 78, single: 6.5);
      expect(price, 6.5);
      final cart = const Cart().add(CartLine(
          productId: 2074,
          name: 'أموكسيسيل',
          unitPrice: price,
          qty: 2,
          unit: SellUnit.unit,
          unitsPerBox: 12,
          unitsPerStrip: 12));
      expect(cart.lines.single.strips, closeTo(0.1667, 0.001));
      expect(cart.lines.single.total, 13);
    });

    test('التحذير بيحسب بنفس وحدة السطر (١ شريط مش ١٢)', () {
      const stripLine = CartLine(
          productId: 2074, name: 'x', unitPrice: 78, qty: 1, unit: SellUnit.strip, unitsPerBox: 12, availableStrips: 8);
      expect(stripLine.overStock, isFalse, reason: 'شريط واحد والمتاح ٨');
      const boxLine = CartLine(
          productId: 2074, name: 'x', unitPrice: 936, qty: 1, unit: SellUnit.box, unitsPerBox: 12, availableStrips: 8);
      expect(boxLine.overStock, isTrue, reason: 'علبة = ١٢ شريط والمتاح ٨');
    });
  });

  group('وحدات العد', () {
    test('صنف بوحدة واحدة (علبة) بيشتغل من غير كسر', () {
      const p = Product(name: 'شاش', priceStrip: 50, unitsPerBox: 1, unitKind: 'piece');
      expect(p.boxPrice, 50);
      const line = CartLine(productId: 1, name: 'شاش', unitPrice: 50, qty: 2, unit: SellUnit.box, unitsPerBox: 1);
      expect(line.strips, 2);
      expect(line.total, 100);
    });

    test('١٠ حالات كمية/سعر بأرقامها', () {
      final cases = <(double, SellUnit, int, double)>[
        (100, SellUnit.strip, 3, 300),
        (400, SellUnit.box, 2, 800),
        (8.33, SellUnit.unit, 12, 99.96),
        (100, SellUnit.strip, 1, 100),
        (400, SellUnit.box, 1, 400),
        (8.33, SellUnit.unit, 1, 8.33),
        (100, SellUnit.strip, 7, 700),
        (400, SellUnit.box, 3, 1200),
        (8.33, SellUnit.unit, 24, 199.92),
        (100, SellUnit.strip, 12, 1200),
      ];
      for (final c in cases) {
        final line = CartLine(
          productId: 1,
          name: 'x',
          unitPrice: c.$1,
          qty: c.$3,
          unit: c.$2,
          unitsPerBox: 4,
          unitsPerStrip: 12,
        );
        expect(round2(line.total), c.$4, reason: '${c.$2.name} × ${c.$3}');
        final strips = switch (c.$2) {
          SellUnit.box => (c.$3 * 4).toDouble(),
          SellUnit.strip => c.$3.toDouble(),
          SellUnit.unit => c.$3 / 12,
        };
        expect(line.strips, closeTo(strips, 0.0001));
      }
    });
  });
}
