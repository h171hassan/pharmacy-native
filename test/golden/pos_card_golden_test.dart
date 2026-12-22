// لقطات كارت الصنف في الكاشير بعروض مختلفة — للتأكد إن مفيش تراكب ولا قطع.
// التشغيل: flutter test test/golden/pos_card_golden_test.dart --update-goldens
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/pricing_math.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/features/pos/pos_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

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
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'pharmacy_native',
      packageName: 'pharmacy_native',
      version: '1.18.3',
      buildNumber: '1051',
      buildSignature: '',
    );
  });

  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final repo = ProductRepository(db: db);
    final a = await repo.saveProduct(Product(
        name: 'صنف تجربة أ — أموكسيسيلين ٥٠٠ مجم كبسولات',
        priceStrip: 16.50,
        unitsPerBox: 3,
        unitsPerStrip: 10,
        unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: a, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 0));
    final b = await repo.saveProduct(Product(
        name: 'صنف تجربة ب — أوميبرازول ٢٠ مجم',
        priceStrip: 41,
        unitsPerBox: 3,
        unitsPerStrip: 10,
        unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: b, batchNo: 'B2', expiryDate: '2027-06-01', qtyStrips: 6));
  });

  tearDown(() async => db.close());

  Future<void> shoot(WidgetTester tester, double width) async {
    await _loadFonts();
    // رصيد السيرفر: الصنف أ 25 شريط (8.33 علبة) في فرع تاني، والصنف ب 6 شرائط.
    final client = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/products') {
          return http.Response(
              jsonEncode({
                'ok': true,
                'rows': [
                  {
                    'id': 9001,
                    'name': 'صنف تجربة أ — أموكسيسيلين ٥٠٠ مجم كبسولات',
                    'price_strip': 16.50,
                    'units_per_box': 3,
                    'stock_strips': 25,
                    'stock_boxes': 8.33,
                    'branches_stock': [
                      {'branch_id': 2, 'branch_name': 'فرع اختبار التطبيق الرئيسي', 'qty_strips': 25}
                    ],
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true}), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await tester.binding.setSurfaceSize(Size(width, 780));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      builder: (context, widget) => Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: MediaQueryData(size: Size(width, 780)),
          child: widget ?? const SizedBox.shrink(),
        ),
      ),
      home: PosScreen(
        products: ProductRepository(db: db),
        sales: SaleRepository(db: db),
        userName: 'حسن',
        pharmacyName: 'صيدلية النور',
        branchId: 1,
        api: client,
      ),
    ));
    // الشاشة بتعمل تحميلات متكررة (مزامنة/تحديث) فبنصوّر بعد كام إطار،
    // وبنسمح لاستعلامات القاعدة الحقيقية تخلص (runAsync).
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
    });
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  for (final width in [360.0, 390.0, 412.0]) {
    testWidgets('كارت الصنف — عرض ${width.toInt()}', (tester) async {
      await shoot(tester, width);
      await expectLater(
          find.byType(MaterialApp), matchesGoldenFile('goldens/pos_card_${width.toInt()}.png'));
    });
  }

  testWidgets('نموذج الفاتورة المطبوعة — أرقام محسوبة من معادلة السيرفر', (tester) async {
    await _loadFonts();
    // نفس معادلة السيرفر (pricing_math): بنود → خصم عرض ١٠٪ → تقريب ٠.٢٥.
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
    // الحساب لازم يقفل: المجموع − الخصم + التقريب = الإجمالي.
    expect(round2(totals.subtotal - totals.discountApplied + totals.roundingAmount), totals.total);
    final paid = 150.0;
    final change = round2(paid - totals.total);

    final data = ReceiptData(
      pharmacyName: 'صيدلية النور',
      pharmacyCode: 'TT03',
      branchName: 'فرع المعادي',
      phone: '0100 123 4567',
      invoiceNo: 'TT03-000123',
      dateTime: DateTime(2026, 12, 23, 22, 15),
      cashierName: 'حسن',
      customerName: 'أحمد محمود',
      paymentMethod: 'cash',
      lines: [
        const ReceiptLine(name: 'بانادول ٥٠٠ مجم أقراص', qty: 2, unitPrice: 16.50, total: 33.00, unitLabel: 'شريط'),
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
      taxIncluded: true,
      rounding: totals.roundingAmount,
      total: totals.total,
      paid: paid,
      change: change,
    );
    final text = formatText(data, width: 42);
    // مفيش قطع بالـ«…»: اسم الصنف كامل موجود في النص.
    expect(text.contains('بانادول ٥٠٠ مجم أقراص'), isTrue);
    expect(text.contains('أوجمنتين ١ جم أقراص مغلفة'), isTrue);
    expect(text.contains('…'), isFalse);

    await tester.binding.setSurfaceSize(const Size(460, 980));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: Center(
            child: Container(
              width: 400,
              padding: const EdgeInsets.all(14),
              color: Colors.white,
              child: Text(text,
                  style: const TextStyle(
                      fontFamily: 'Tajawal', fontSize: 12.5, height: 1.7, color: Colors.black)),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/receipt_sample.png'));
  });
}
