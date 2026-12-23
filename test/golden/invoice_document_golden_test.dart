// لقطات مستند الفاتورة الكامل (بيع + مرتجع) — للتأكد إن مفيش تراكب ولا قطع
// وإن الأرقام والإجماليات بتظهر كاملة.
// التشغيل: flutter test test/golden/invoice_document_golden_test.dart --update-goldens
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/widgets/invoice_document.dart';

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
  final icons = '$home/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  for (final entry in {
    'Tajawal': ['assets/fonts/Tajawal-Regular.ttf', 'assets/fonts/Tajawal-Bold.ttf'],
    if (File(icons).existsSync()) 'MaterialIcons': [icons],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final bytes = File(path).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ReceiptData saleData() {
    final totals = computeTotals(
      const [
        PricingLine(productId: 1, category: 'عام', unitPrice: 16.50, qty: 2),
        PricingLine(productId: 2, category: 'عام', unitPrice: 123.00, qty: 1),
      ],
      offers: const [Offer(id: 1, title: 'خصم عرض', discountPercent: 10, productId: 2)],
      taxRate: 14,
      taxIncluded: true,
      roundingStep: 0.25,
    );
    return ReceiptData(
      pharmacyName: 'صيدلية النور',
      pharmacyCode: 'TT03',
      branchName: 'فرع المعادي',
      phone: '0100 123 4567',
      invoiceNo: 'TT03-000123',
      dateTime: DateTime(2026, 12, 23, 22, 15),
      cashierName: 'حسن',
      customerName: 'أحمد محمود',
      customerPhone: '01001234567',
      customerAddress: 'شارع الجيش، القاهرة',
      paymentMethod: 'cash',
      footer: 'الاسترجاع خلال ٣ أيام بالإيصال',
      taxIncluded: true,
      lines: [
        const ReceiptLine(
            name: 'بانادول ٥٠٠ مجم أقراص', qty: 2, unitPrice: 16.50, total: 33.00, unitLabel: 'شريط'),
        ReceiptLine(
            name: 'أوجمنتين ١ جم أقراص مغلفة',
            qty: 1,
            unitPrice: 123.00,
            total: 110.70,
            discount: 12.30,
            discountLabel: 'خصم عرض 10%',
            unitLabel: 'علبة'),
      ],
      subtotal: totals.subtotal,
      discount: totals.discountApplied,
      taxAmount: totals.taxAmount,
      rounding: totals.roundingAmount,
      total: totals.total,
      paid: 150,
      change: round2(150 - totals.total),
    );
  }

  ReceiptData returnData() => ReceiptData(
        pharmacyName: 'صيدلية النور',
        pharmacyCode: 'TT03',
        branchName: 'فرع المعادي',
        phone: '0100 123 4567',
        invoiceNo: 'TT03-000123',
        returnNo: 'RT-000045',
        originalInvoiceNo: 'TT03-000123',
        originalDate: '2026-12-23',
        dateTime: DateTime(2026, 12, 23, 22, 40),
        cashierName: 'حسن',
        customerName: 'أحمد محمود',
        customerPhone: '01001234567',
        customerAddress: 'شارع الجيش، القاهرة',
        footer: 'الاسترجاع خلال ٣ أيام بالإيصال',
        isReturn: true,
        refundMethod: 'card',
        lines: const [
          ReceiptLine(name: 'بانادول ٥٠٠ مجم أقراص', qty: 1, unitPrice: 16.50, total: 16.50, unitLabel: 'شريط'),
        ],
        total: 16.50,
      );

  Future<void> shoot(WidgetTester tester, ReceiptData data, String name) async {
    await _loadFonts();
    await tester.binding.setSurfaceSize(const Size(420, 1200));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: InvoiceDocumentBody(data: data),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(InvoiceDocumentBody), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('مستند فاتورة بيع كامل', (tester) async {
    await shoot(tester, saleData(), 'invoice_doc_sale');
  });

  testWidgets('مستند مرتجع كامل', (tester) async {
    await shoot(tester, returnData(), 'invoice_doc_return');
  });
}
