import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/cash_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/data/shift_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// مراجعة الفلوس: كل حالة بحساب يدوي متوقع ومطابقة باللي التطبيق بيطلعه.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  group('المدفوع أقل من الإجمالي (فاتورة TT03-000075)', () {
    test('الناقص بيتحسب صح: ١٤٤.٠٠ − ١٢٩.٥٠ = ١٤.٥٠', () {
      expect(CashMath.shortfall(total: 144, parts: {'cash': 129.5}), 14.5);
      expect(CashMath.shortfall(total: 144, parts: {'cash': 144}), 0);
      expect(CashMath.shortfall(total: 144, parts: {'cash': 100, 'credit': 44}), 0);
      expect(CashMath.shortfall(total: 144, parts: {'card': 44, 'wallet': 100}), 0);
    });

    test('الباقي = المدفوع − الإجمالي، والناقص بيتعرض «متبقي» مش صفر', () {
      final pay = CheckoutMath.settle(144, 129.5);
      expect(pay.due, 14.5);
      expect(pay.change, 0);
      expect(pay.settled, isFalse);
      final full = CheckoutMath.settle(144, 150);
      expect(full.change, 6);
      expect(full.due, 0);
      expect(full.settled, isTrue);
    });

    test('إيصال بمدفوع أقل بيطبع «متبقي» والقيمة الصح', () {
      final text = formatText(ReceiptData(
        pharmacyName: 'الصيدلية',
        invoiceNo: 'TT03-000075',
        dateTime: DateTime(2026, 12, 22, 21, 0),
        lines: const [ReceiptLine(name: 'ترومومتر رقمى', qty: 1, unitPrice: 144, total: 144)],
        total: 144,
        paid: 129.5,
        change: 0,
        paymentMethod: 'cash',
      ));
      expect(text, contains('14.50'));
      expect(text, contains('متبقي'));
    });
  });

  group('فاتورة TT03-000075 (عرض ١٠٪ + تقريب ٠.٥)', () {
    test('الإجمالي = total بعد العرض والتقريب، مش subtotal', () async {
      // ١٤٤ − ١٤.٤ (عرض ١٠٪) = ١٢٩.٦ → تقريب ٠.٥ = ١٢٩.٥ (فرق −٠.١)
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: 'أجهزة', unitPrice: 144, qty: 1)],
        offers: const [Offer(title: 'عرض ١٠٪', discountPercent: 10, category: 'أجهزة')],
        roundingStep: 0.5,
      );
      expect(totals.subtotal, 144);
      expect(totals.offerDiscount, 14.4);
      expect(totals.total, 129.5);
      expect(totals.roundingAmount, -0.1);

      final repo = ProductRepository(db: db);
      await repo.saveProduct(const Product(name: 'ترومومتر رقمى', priceStrip: 144, unitsPerBox: 1, category: 'أجهزة'));
      await repo.saveBatch(const Batch(productId: 1, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 5));
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'ترومومتر رقمى', unitPrice: 144, qty: 1)),
        paymentMethod: 'cash',
        paid: 129.5,
        totals: totals,
      );
      expect(sale.total, 129.5, reason: 'الإجمالي هو total مش subtotal');
      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect((row['subtotal'] as num).toDouble(), 144);
      expect((row['total'] as num).toDouble(), 129.5);
      expect((row['discount'] as num).toDouble(), 14.4);
      expect((row['paid_cash'] as num).toDouble(), 129.5);
      expect((row['change_due'] as num).toDouble(), 0);
    });
  });

  group('أسعار الوحدات المشتقة (علبة ١٣٠٠ / ٢٨ شريط)', () {
    test('سعر الشريط المشتق بيتقرب لقرشين زي السيرفر', () {
      const p = Product(name: 'ترامادول', priceBox: 1300, unitsPerBox: 28);
      expect(p.stripPrice, 46.43);
      expect(p.boxPrice, 1300);
      const strip = CartLine(productId: 1, name: 'x', unitPrice: 46.43, qty: 1, unitsPerBox: 28);
      expect(strip.total, 46.43);
      const box = CartLine(productId: 1, name: 'x', unitPrice: 1300, qty: 1, unit: SellUnit.box, unitsPerBox: 28);
      expect(box.total, 1300);
      expect(box.strips, 28);
    });

    test('سعر القرص المشتق لقرشين', () {
      const p = Product(name: 'x', priceStrip: 100, unitsPerBox: 4, unitsPerStrip: 12);
      expect(p.singleUnitPrice, 8.33);
      const line = CartLine(
          productId: 1, name: 'x', unitPrice: 8.33, qty: 12, unit: SellUnit.unit, unitsPerStrip: 12);
      expect(line.total, 99.96);
      expect(Product.round2(line.stripUnitPrice), 99.96, reason: '١٢ قرص = شريط = ٩٩.٩٦');
    });
  });

  group('الخصم والضريبة والمدفوع في فاتورة واحدة', () {
    test('يدوي: ٣ × ١٠٠ = ٣٠٠ − ٥٠ خصم + ١٤٪ ضريبة = ٢٨٥.٠٠', () {
      final totals = computeTotals(
        const [PricingLine(productId: 1, category: '', unitPrice: 100, qty: 3)],
        manualDiscount: 50,
        taxRate: 14,
      );
      expect(totals.subtotal, 300);
      expect(totals.discountApplied, 50);
      expect(totals.taxAmount, 35);
      expect(totals.total, 285);
      final pay = CheckoutMath.settle(totals.total, 300);
      expect(pay.change, 15);
    });

    test('خصم نسبة على السطر: ٢ × ١٠٠ بخصم ١٠٪ = ١٨٠', () {
      const cart = Cart(lines: [
        CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 2, discount: 20),
      ]);
      expect(cart.subtotal, 200);
      expect(cart.total, 180);
    });
  });

  group('المرتجع الجزئي', () {
    test('١.٥ شريط من ٤ بسعر ١٠٠ = ١٥٠، والباقي ٢.٥', () async {
      final repo = ProductRepository(db: db);
      final id = await repo.saveProduct(const Product(name: 'صنف', priceStrip: 100));
      await repo.saveBatch(const Batch(productId: 1, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 10));
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 4)),
        paymentMethod: 'cash',
        paid: 400,
      );
      await db.update('sales', {'server_id': 777}, where: 'id = ?', whereArgs: [sale.saleId]);
      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(sale.saleId);
      final plan = ReturnMath.plan({1: 1.5}, lines);
      expect(plan.ok, isTrue);
      expect(plan.total, 150);
      final invoice = (await returns.invoices()).first;
      await returns.createReturn(invoice: invoice, plan: plan, reason: 'جزئي');
      final after = await returns.returnableLines(sale.saleId);
      expect(after.first.remaining, 2.5);
      final batch = (await repo.batchesFor(id)).first;
      expect(batch.exactStrips, 10 - 4 + 1.5);
      expect(id, greaterThan(0));
    });
  });

  group('الوردية والخزنة', () {
    test('يدوي: ٢٠٠ عهدة + ٣٠٠ كاش − ٥٠ مرتجع − ٥٠ مصروف = ٤٠٠', () {
      final expected = CashMath.expectedCash(
          openingCash: 200, cashSales: 300, cashRefunds: 50, cashExpenses: 50);
      expect(expected, 400);
      expect(CashMath.difference(counted: 390, expected: 400), -10);
      expect(CashMath.difference(counted: 400, expected: 400), 0);
    });

    test('فاتورة كارت مش بتزود الدرج، والمقسّمة بتزود الجزء الكاش بس', () async {
      final repo = ProductRepository(db: db);
      await repo.saveProduct(const Product(name: 'صنف', priceStrip: 100));
      await repo.saveBatch(const Batch(productId: 1, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 50));
      final sales = SaleRepository(db: db);
      await sales.createSale(const Cart().add(CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 1)),
          paymentMethod: 'card', paid: 100);
      await sales.createSale(const Cart().add(CartLine(productId: 1, name: 'x', unitPrice: 100, qty: 1)),
          paymentMethod: 'split', paid: 40, paidParts: {'cash': 40, 'card': 60});
      final cash = await ShiftRepository(db: db).cashSalesSince('2000-01-01T00:00:00');
      expect(cash, 40);
    });
  });

  group('أرقام عقد السيرفر (TT03 / تقريب ٠.٢٥ / ضريبة ١٤٪ داخلي)', () {
    const pricing = (taxRate: 14.0, taxIncluded: true, roundingStep: 0.25);
    test('شريط ١٦.٥٠ · علبة ٤٧.٧٥ · علبتين ٩٥.٥٠', () {
      final strip = computeTotals(
        const [PricingLine(productId: 2074, category: '', unitPrice: 16.5, qty: 1)],
        taxRate: pricing.taxRate,
        taxIncluded: pricing.taxIncluded,
        roundingStep: pricing.roundingStep,
      );
      expect(strip.total, 16.5);
      final box = computeTotals(
        const [PricingLine(productId: 2074, category: '', unitPrice: 47.75, qty: 1)],
        taxRate: pricing.taxRate,
        taxIncluded: pricing.taxIncluded,
        roundingStep: pricing.roundingStep,
      );
      expect(box.total, 47.75);
      final two = computeTotals(
        const [PricingLine(productId: 2074, category: '', unitPrice: 47.75, qty: 2)],
        taxRate: pricing.taxRate,
        taxIncluded: pricing.taxIncluded,
        roundingStep: pricing.roundingStep,
      );
      expect(two.total, 95.5);
    });

    test('علبة ب بـ١٢٣ بخصم ١٠٪ = ١١٠.٧٥', () {
      final totals = computeTotals(
        const [PricingLine(productId: 2075, category: 'أخرى', unitPrice: 123, qty: 1)],
        offers: const [Offer(title: 'خصم ١٠٪', discountPercent: 10, category: 'أخرى')],
        taxRate: pricing.taxRate,
        taxIncluded: pricing.taxIncluded,
        roundingStep: pricing.roundingStep,
      );
      expect(totals.subtotal, 123);
      expect(totals.offerDiscount, 12.3);
      expect(totals.roundingAmount, 0.05);
      expect(totals.total, 110.75);
    });

    test('مدفوع ٥٠ لفاتورة ٤٧.٧٥ → الباقي ٢.٢٥', () {
      final pay = CheckoutMath.settle(47.75, 50);
      expect(pay.change, 2.25);
      expect(pay.due, 0);
    });

    test('مرتجع شريط من فاتورة علبة = ١٥.٩٢ (سعر الشريط بعد البيع)', () async {
      final repo = ProductRepository(db: db);
      await repo.saveProduct(const Product(name: 'صنف أ', priceBox: 47.75, unitsPerBox: 3, priceStrip: 16.5));
      await repo.saveBatch(const Batch(productId: 1, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 30));
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(
            productId: 1, name: 'صنف أ', unitPrice: 47.75, qty: 1, unit: SellUnit.box, unitsPerBox: 3)),
        paymentMethod: 'cash',
        paid: 47.75,
      );
      final items = await db.query('sale_items', where: 'sale_id = ?', whereArgs: [sale.saleId]);
      expect((items.first['price'] as num).toDouble(), closeTo(15.9167, 0.001));
      await db.update('sales', {'server_id': 3095}, where: 'id = ?', whereArgs: [sale.saleId]);
      final returns = ReturnRepository(db: db);
      final lines = await returns.returnableLines(sale.saleId);
      final plan = ReturnMath.plan({1: 1}, lines);
      expect(plan.total, 15.92);
    });

    test('قراءة حقول الصنف الجديدة من السيرفر', () {
      final p = Product.fromApi({
        'id': 2074,
        'name': 'صنف أ',
        'barcode': '7201000000035',
        'unit': 'box',
        'strips_per_box': 3,
        'price_box': 47.75,
        'price_strip': 16.5,
        'stock_strips': 25,
        'stock_boxes': 8.333,
        'stock_all_strips': 31,
        'stock_all_boxes': 10.333,
        'stock_other_branches': [
          {'branch_id': 1004, 'branch_name': 'فرع اختبار التطبيق', 'qty_strips': 6, 'qty_boxes': 2},
        ],
      });
      expect(p.stockStrips, 25);
      expect(p.stockBoxes, 8.333);
      expect(p.stockAllStrips, 31);
      expect(p.otherBranches.single.name, 'فرع اختبار التطبيق');
      expect(p.otherBranches.single.qtyStrips, 6);
      expect(p.boxPrice, 47.75);
      expect(p.stripPrice, 16.5);
    });
  });

  group('تماسك الفاتورة المحفوظة', () {
    test('أجزاء الدفع = الإجمالي، والمتبقي صفر', () async {
      final repo = ProductRepository(db: db);
      await repo.saveProduct(const Product(name: 'ترومومتر', priceStrip: 144, unitsPerBox: 1));
      await repo.saveBatch(const Batch(productId: 1, batchNo: 'B', expiryDate: '2027-01-01', qtyStrips: 5));
      final sale = await SaleRepository(db: db).createSale(
        const Cart().add(CartLine(productId: 1, name: 'ترومومتر', unitPrice: 144, qty: 1)),
        paymentMethod: 'cash',
        paid: 150,
        paidParts: {'cash': 144},
      );
      final row = (await db.query('sales', where: 'id = ?', whereArgs: [sale.saleId])).first;
      expect((row['total'] as num).toDouble(), 144);
      expect((row['paid_cash'] as num).toDouble(), 144);
      expect((row['paid_card'] as num).toDouble(), 0);
      expect((row['change_due'] as num).toDouble(), 6);
    });
  });
}

// اختبارات إدخال العلب/الشرائط بتتأكد إن التحويل الداخلي بالشريط.
