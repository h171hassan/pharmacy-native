import 'package:flutter/material.dart';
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
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/widgets/invoice_document.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

/// مستند الفاتورة الكامل: نفس الأرقام والشكل في الكاشير وصفحة الفواتير والمرتجع.
void main() {
  sqfliteFfiInit();

  const profile = ReceiptProfile(
    pharmacyName: 'صيدلية النور',
    phone: '0223456789',
    pharmacyCode: 'TT03',
    branchName: 'الفرع الرئيسي',
    footer: 'الاسترجاع خلال ٣ أيام بالإيصال',
  );

  Map<String, Object?> saleRow() => {
        'id': 7,
        'invoice_no': 'TT03-000123',
        'created_at': '2026-12-23T09:15:00.000',
        'user_name': 'حسن',
        'customer_name': 'أحمد محمود',
        'customer_phone': '01001234567',
        'customer_address': 'شارع الجيش، القاهرة',
        'payment_method': 'cash',
        'subtotal': 620.0,
        'discount': 20.0,
        'total': 600.0,
        'paid': 600.0,
        'change_due': 0.0,
        'paid_cash': 600.0,
        'paid_card': 0.0,
        'paid_wallet': 0.0,
        'paid_credit': 0.0,
        'tax_amount': 0.0,
        'rounding_amount': 0.0,
        'branch_id': 1003,
      };

  List<Map<String, Object?>> saleItems() => [
        {
          'product_id': 1,
          'product_name': 'بانادول ٥٠٠',
          'qty_strips': 6.0,
          'unit': 'box',
          'unit_factor': 3.0,
          'qty': 2,
          'price': 100.0,
          'discount': 0.0,
          'total': 600.0,
        },
        {
          'product_id': 2,
          'product_name': 'فيتامين سي',
          'qty_strips': 1.0,
          'unit': 'strip',
          'unit_factor': 1.0,
          'qty': 1,
          'price': 20.0,
          'discount': 0.0,
          'total': 20.0,
        },
      ];

  test('فاتورة محفوظة → مستند كامل: الوحدة المباعة وسعرها والإجماليات والعميل والتذييل', () {
    final data = receiptDataFromSale(
      sale: saleRow(),
      items: saleItems(),
      profile: profile,
      fallbackCashier: 'كاشير',
    );

    expect(data.pharmacyName, 'صيدلية النور');
    expect(data.phone, '0223456789');
    expect(data.pharmacyCode, 'TT03');
    expect(data.branchName, 'الفرع الرئيسي');
    expect(data.footer, 'الاسترجاع خلال ٣ أيام بالإيصال');
    expect(data.invoiceNo, 'TT03-000123');
    expect(data.cashierName, 'حسن');
    expect(data.customerName, 'أحمد محمود');
    expect(data.customerPhone, '01001234567');
    expect(data.customerAddress, 'شارع الجيش، القاهرة');
    expect(data.paymentMethod, 'cash');
    expect(data.subtotal, 620.0);
    expect(data.discount, 20.0);
    expect(data.total, 600.0);
    expect(data.paid, 600.0);

    // السطر الأول اتباع بالعلبة: ٢ علبة × ٣٠٠ (سعر العلبة) — مش ٦ شرائط.
    expect(data.lines.first.qty, 2);
    expect(data.lines.first.unitLabel, 'علبة');
    expect(data.lines.first.unitPrice, 300.0);
    expect(data.lines.first.total, 600.0);
    expect(data.lines.last.qty, 1);
    expect(data.lines.last.unitLabel, 'شريط');
    expect(data.lines.last.unitPrice, 20.0);
  });

  test('النص المطبوع فيه كل بيانات الإيصال والحساب سطر بسطر', () {
    final data = receiptDataFromSale(sale: saleRow(), items: saleItems(), profile: profile);
    final text = formatText(data, width: 42);

    for (final expected in [
      'صيدلية النور',
      'كود: TT03',
      'فرع: الفرع الرئيسي',
      '0223456789',
      'TT03-000123',
      'حسن',
      'أحمد محمود',
      '01001234567',
      'شارع الجيش، القاهرة',
      'المجموع قبل الخصم',
      '620.00',
      'الخصم',
      '20.00',
      '600.00',
      'المدفوع',
      'الباقي',
      'الاسترجاع خلال ٣ أيام بالإيصال',
    ]) {
      expect(text.contains(expected), isTrue, reason: 'ناقص في الإيصال: $expected');
    }
    // نفس معادلة الكاشير: المجموع − الخصم = الإجمالي، والمدفوع − الإجمالي = الباقي.
    expect(data.subtotal - data.discount, closeTo(data.total, 0.005));
    expect(data.paid - data.total, closeTo(data.change, 0.005));
  });

  test('مرتجع محفوظ: رقم المرتجع من السيرفر والفاتورة الأصلية من صف الفاتورة', () {
    final sale = saleRow();
    final ret = {
      'id': 12,
      // بعد المزامنة العمود ده بيتكتب فوقه رقم المرتجع (مش رقم الفاتورة).
      'invoice_no': 'RT-000045',
      'created_at': '2026-12-23T11:40:00.000',
      'user_name': 'حسن',
      'refund_method': 'card',
      'total': 320.0,
    };
    final items = [
      {
        'product_id': 1,
        'product_name': 'بانادول ٥٠٠',
        'qty_strips': 3.0,
        'price': 100.0,
        'total': 300.0,
      },
      {
        'product_id': 2,
        'product_name': 'فيتامين سي',
        'qty_strips': 1.0,
        'price': 20.0,
        'total': 20.0,
      },
    ];
    final data = receiptDataFromReturn(
      sale: sale,
      ret: ret,
      items: items,
      profile: profile,
      fallbackCashier: 'كاشير',
    );

    expect(data.isReturn, isTrue);
    expect(data.returnNo, 'RT-000045');
    expect(data.originalInvoiceNo, 'TT03-000123');
    expect(data.invoiceNo, 'TT03-000123');
    expect(data.originalDate, '2026-12-23');
    expect(data.refundMethod, 'card');
    expect(data.total, 320.0);
    expect(data.customerName, 'أحمد محمود');
    expect(data.lines.length, 2);

    final text = formatText(data, width: 42);
    expect(text.contains('فاتورة مرتجع'), isTrue);
    expect(text.contains('RT-000045'), isTrue);
    expect(text.contains('TT03-000123'), isTrue);
    expect(text.contains('طريقة الاسترداد'), isTrue);
    expect(text.contains('الإجمالي المسترد'), isTrue);
    expect(text.contains('320.00'), isTrue);
  });

  test('مرتجع لسه ما اتزامنش: رقم محلي RT-000012 والفاتورة الأصلية زي ما هي', () {
    final data = receiptDataFromReturn(
      sale: saleRow(),
      ret: {
        'id': 12,
        'invoice_no': 'TT03-000123',
        'created_at': '2026-12-23T11:40:00.000',
        'refund_method': 'cash',
        'total': 20.0,
      },
      items: const [],
      profile: profile,
    );
    expect(data.returnNo, 'RT-000012');
    expect(data.originalInvoiceNo, 'TT03-000123');
  });

  testWidgets('المستند على الشاشة بيعرض ترويسة الصيدلية والعميل والبنود والإجمالي والتذييل',
      (tester) async {
    final data = receiptDataFromSale(sale: saleRow(), items: saleItems(), profile: profile);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: InvoiceDocumentBody(data: data))),
    ));
    // المستند بقى «نسخة الطباعة» بس — نفس نص الإيصال اللي بيروح للطابعة.
    for (final expected in [
      'صيدلية النور',
      'TT03-000123',
      'أحمد محمود',
      'بانادول ٥٠٠',
      '600.00',
      'الاسترجاع خلال ٣ أيام بالإيصال',
    ]) {
      expect(find.textContaining(expected), findsWidgets, reason: 'ناقص على الشاشة: $expected');
    }

    // مفيش تكرار: كل بيانات الفاتورة بتبان **مرة واحدة** في المستند.
    final printed = formatText(data, width: 40);
    final shown = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    expect(shown, printed, reason: 'اللي على الشاشة هو نسخة الطباعة بالحرف');
    for (final field in ['TT03-000123', 'أحمد محمود', 'الاسترجاع خلال ٣ أيام بالإيصال']) {
      expect(printed.split(field).length - 1, 1, reason: '«$field» متكرر في المطبوع');
    }
  });

  testWidgets('مستند المرتجع على الشاشة: رقم المرتجع والفاتورة الأصلية والإجمالي المسترد',
      (tester) async {
    final data = receiptDataFromReturn(
      sale: saleRow(),
      ret: {
        'id': 12,
        'invoice_no': 'RT-000045',
        'created_at': '2026-12-23T11:40:00.000',
        'refund_method': 'card',
        'total': 320.0,
      },
      items: [
        {'product_id': 1, 'product_name': 'بانادول ٥٠٠', 'qty_strips': 3.0, 'price': 100.0, 'total': 300.0},
      ],
      profile: profile,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: InvoiceDocumentBody(data: data))),
    ));
    expect(find.textContaining('RT-000045'), findsWidgets);
    expect(find.textContaining('TT03-000123'), findsWidgets);
    expect(find.textContaining('الإجمالي المسترد'), findsWidgets);
    expect(find.textContaining('320.00'), findsWidgets);
  });

  group('الضريبة والتقريب على الفاتورة المحفوظة', () {
    late Database db;
    setUp(() async {
      PharmacyCode.resetForTests();
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('createSale بيخزن الضريبة والتقريب، والمستند بيطبعهم', () async {
      final products = ProductRepository(db: db);
      final pid = await products.saveProduct(Product(name: 'صنف', priceStrip: 100));
      await products.saveBatch(
          Batch(productId: pid, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 10));
      final totals = const CartTotals(
        subtotal: 100,
        offerDiscount: 0,
        manualDiscount: 0,
        couponDiscount: 0,
        loyaltyDiscount: 0,
        taxAmount: 15.25,
        total: 115.0,
        roundingAmount: 0.25,
      );
      final sale = await SaleRepository(db: db).createSale(
        Cart().add(const CartLine(productId: 1, name: 'صنف', unitPrice: 100, qty: 1)),
        paymentMethod: 'cash',
        paid: 200,
        userName: 'حسن',
        totals: totals,
      );

      final returns = ReturnRepository(db: db);
      final invoice = (await returns.invoices()).firstWhere((r) => r.id == sale.saleId);
      expect(invoice.row['tax_amount'], 15.25);
      expect(invoice.row['rounding_amount'], 0.25);

      final data = receiptDataFromSale(
        sale: invoice.row,
        items: await returns.itemsOf(sale.saleId),
        profile: profile,
      );
      expect(data.taxAmount, 15.25);
      expect(data.rounding, 0.25);
      expect(data.total, 115.0);
      final text = formatText(data, width: 42);
      expect(text.contains('الضريبة'), isTrue);
      expect(text.contains('15.25'), isTrue);
      expect(text.contains('التقريب'), isTrue);
      expect(text.contains('0.25'), isTrue);
    });
  });

  testWidgets('showInvoiceDocument بيفتح مستند كامل بأزرار نسخ/طباعة/تمام', (tester) async {
    final data = receiptDataFromSale(sale: saleRow(), items: saleItems(), profile: profile);
    await tester.pumpWidget(MaterialApp(
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showInvoiceDocument(ctx, data: data),
                child: const Text('افتح'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('افتح'));
    await tester.pumpAndSettle();

    expect(find.textContaining('فاتورة:'), findsWidgets, reason: 'نسخة الطباعة فيها رقم الفاتورة');
    expect(find.textContaining('TT03-000123'), findsWidgets);
    expect(find.text('نسخ'), findsOneWidget);
    expect(find.text('تمام'), findsOneWidget);
    // مفيش خدمة طباعة في الاختبار — زرار الطباعة مايظهرش.
    expect(find.text('طباعة'), findsNothing);

    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();
    expect(find.text('رقم الفاتورة'), findsNothing);
  });
}
