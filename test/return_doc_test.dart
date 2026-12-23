import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/cart_math.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/return_math.dart';
import 'package:pharmacy_native/data/return_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// مستند المرتجع المستقل + بيانات العميل في الفواتير.
void main() {
  sqfliteFfiInit();

  test('مستند المرتجع: ترويسة «فاتورة مرتجع» + رقم RT + الفاتورة الأصلية + العميل + طريقة الاسترداد', () {
    final data = ReceiptData(
      pharmacyName: 'فاتورة مرتجع',
      invoiceNo: 'TT03-000123',
      returnNo: 'RT-000012',
      originalInvoiceNo: 'TT03-000123',
      originalDate: '2026-12-22',
      dateTime: DateTime(2026, 12, 23, 2, 5),
      cashierName: 'حسن',
      customerName: 'أحمد محمود',
      customerPhone: '01001234567',
      paymentMethod: 'card',
      refundMethod: 'card',
      isReturn: true,
      lines: const [
        ReceiptLine(name: 'بانادول ٥٠٠', qty: 1, unitPrice: 16.50, total: 16.50, unitLabel: 'شريط'),
      ],
      total: 15.92,
    );
    final text = formatText(data, width: 42);
    expect(text.contains('فاتورة مرتجع'), isTrue);
    expect(text.contains('RT-000012'), isTrue);
    expect(text.contains('TT03-000123'), isTrue);
    expect(text.contains('أحمد محمود'), isTrue);
    expect(text.contains('01001234567'), isTrue);
    expect(text.contains('الإجمالي المسترد'), isTrue);
    expect(text.contains('15.92'), isTrue);
    expect(text.contains('طريقة الاسترداد'), isTrue);
    expect(text.contains('حسن'), isTrue);
  });

  test('فاتورة بدون عميل: بتتكتب «عميل نقدي»', () {
    final data = ReceiptData(
      pharmacyName: 'صيدلية',
      invoiceNo: 'TT03-1',
      dateTime: DateTime(2026, 12, 23),
      lines: const [ReceiptLine(name: 'صنف', qty: 1, unitPrice: 10, total: 10, unitLabel: 'شريط')],
      total: 10,
    );
    final text = formatText(data, width: 42);
    expect(text.contains('عميل نقدي'), isTrue);
  });

  group('قايمة الفواتير', () {
    late Database db;
    setUp(() async {
      PharmacyCode.resetForTests();
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('فاتورة على عميل مسجل + مرتجع منها → العميل والمرتجع بيظهروا', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'صنف', priceStrip: 100));
      await products.saveBatch(Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 10));
      final customerId = await db.insert('customers', {
        'name': 'أحمد محمود',
        'phone': '01001234567',
        'balance': 0,
      });
      final sale = await SaleRepository(db: db).createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 2)),
        paymentMethod: 'cash',
        paid: 200,
        customerId: customerId,
      );
      await db.update('sales', {'server_id': 5}, where: 'id = ?', whereArgs: [sale.saleId]);

      final returns = ReturnRepository(db: db);
      final invoice = (await returns.invoices()).first;
      expect(invoice.customerName, 'أحمد محمود');
      expect(invoice.customerPhone, '01001234567');
      expect(invoice.hasReturns, isFalse);

      final lines = await returns.returnableLines(sale.saleId);
      await returns.createReturn(invoice: invoice, plan: ReturnMath.plan({1: 1}, lines), reason: 'عيب');

      final after = (await returns.invoices()).first;
      expect(after.hasReturns, isTrue);
      expect(after.returnsCount, 1);
      expect(after.returnedTotal, 100);
    });
  });
}
