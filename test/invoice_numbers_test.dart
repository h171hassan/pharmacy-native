import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/receipt_from_records.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// أرقام الفاتورة جوه التطبيق: سلة حقيقية → البيع → الفاتورة المحفوظة → الإيصال.
/// نفس الحالة المرجعية: ٢ شريط × ١٦.٥٠ + ١ علبة ١٢٣.٠٠ بخصم عرض ١٠٪،
/// ضريبة ١٤٪ داخل السعر، وتقريب ٠.٢٥.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('حساب الفاتورة: مجموع، خصم، ضريبة، تقريب، إجمالي، مدفوع، باقي — بالسنت', () async {
    PharmacyCode.resetForTests();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    addTearDown(db.close);

    final products = ProductRepository(db: db);
    final strip = await products.saveProduct(Product(name: 'بانادول', priceStrip: 16.50));
    await products.saveBatch(
        Batch(productId: strip, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 10));
    final box = await products.saveProduct(Product(name: 'أوجمنتين', priceStrip: 41));
    await products.saveBatch(
        Batch(productId: box, batchNo: 'B2', expiryDate: '2027-06-01', qtyStrips: 10));

    // نفس معادلة السيرفر.
    final totals = computeTotals(
      const [
        PricingLine(productId: 1, category: 'عام', unitPrice: 16.50, qty: 2),
        PricingLine(productId: 2, category: 'عام', unitPrice: 41.00, qty: 3),
      ],
      offers: const [Offer(id: 1, title: 'خصم عرض', discountPercent: 10, productId: 2)],
      taxRate: 14,
      taxIncluded: true,
      roundingStep: 0.25,
    );

    final cart = Cart()
        .add(const CartLine(productId: 1, name: 'بانادول', unitPrice: 16.50, qty: 2))
        .add(const CartLine(
            productId: 2,
            name: 'أوجمنتين',
            unitPrice: 123.00,
            qty: 1,
            unit: SellUnit.box,
            unitsPerBox: 3));

    final sale = await SaleRepository(db: db).createSale(
      cart,
      paymentMethod: 'cash',
      paid: 150,
      userName: 'حسن',
      totals: totals,
    );

    // ١) الحساب نفسه (معادلة السيرفر): 156.00 − 12.30 + 0.05 = 143.75
    expect(totals.subtotal, 156.00);
    expect(totals.discountApplied, 12.30);
    expect(totals.roundingAmount, 0.05);
    expect(totals.total, 143.75);
    expect(round2(totals.subtotal - totals.discountApplied + totals.roundingAmount), totals.total);

    // ٢) اللي اتخزن في الفاتورة على الجهاز.
    final returns = ReturnRepository(db: db);
    final row = (await returns.invoices()).firstWhere((r) => r.id == sale.saleId);
    expect(row.total, 143.75);
    expect(row.subtotal, 156.00);
    expect(row.discount, 12.30);
    expect((row.row['paid'] as num).toDouble(), 150.00);
    expect((row.row['change_due'] as num).toDouble(), 6.25);
    expect((row.row['paid_cash'] as num).toDouble(), 143.75);
    expect((row.row['paid_credit'] as num).toDouble(), 0);

    // ٣) الإيصال اللي بيتعرض/بيتطبع: نفس الأرقام.
    final data = receiptDataFromSale(
      sale: row.row,
      items: await returns.itemsOf(sale.saleId),
      profile: const ReceiptProfile(pharmacyName: 'صيدلية النور', showTax: true),
      fallbackCashier: 'حسن',
    );
    expect(data.total, 143.75);
    expect(data.paid, 150.00);
    expect(data.change, 6.25);
    expect(data.subtotal, 156.00);
    expect(data.discount, 12.30);
    expect(data.total - data.paid, lessThan(0));
    final text = formatText(data, width: 42);
    for (final expected in ['156.00', '12.30', '143.75', '150.00', '6.25']) {
      expect(text.contains(expected), isTrue, reason: 'ناقص في الإيصال: $expected');
    }
    // مفيش مبلغ سالب في الإيصال (التواريخ فيها شرطات، فبنفحص الأرقام بعملة).
    expect(RegExp(r'(^|\s)-\d+\.\d{2}').hasMatch(text), isFalse);

    // ٤) الأصناف بالوحدة المباعة.
    final boxLine = data.lines.firstWhere((l) => l.name.contains('أوجمنتين'));
    expect(boxLine.unitLabel, 'علبة');
    expect(boxLine.qty, 1);
    expect(boxLine.unitPrice, 123.00);
    expect(boxLine.total, 123.00);
    final stripLine = data.lines.firstWhere((l) => l.name.contains('بانادول'));
    expect(stripLine.qty, 2);
    expect(stripLine.total, 33.00);
  });

  test('خصم كامل ١٠٠٪: الإجمالي صفر ومفيش باقي سالب', () async {
    PharmacyCode.resetForTests();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    addTearDown(db.close);

    final products = ProductRepository(db: db);
    final pid = await products.saveProduct(Product(name: 'صنف', priceStrip: 50));
    await products.saveBatch(
        Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 5));

    final totals = computeTotals(
      const [PricingLine(productId: 1, category: 'عام', unitPrice: 50, qty: 2)],
      manualDiscount: 100,
      taxRate: 14,
      taxIncluded: true,
    );
    expect(totals.total, 0);
    final sale = await SaleRepository(db: db).createSale(
      Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 50, qty: 2)),
      paymentMethod: 'cash',
      paid: 0,
      totals: totals,
    );
    final row = (await ReturnRepository(db: db).invoices()).firstWhere((r) => r.id == sale.saleId);
    expect(row.total, 0);
    expect((row.row['change_due'] as num).toDouble(), 0);
    expect((row.row['paid'] as num).toDouble(), 0);
  });
}
