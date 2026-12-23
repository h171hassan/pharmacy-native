// كارت الكاشير: الرصيد بتاع فرعي بس، ولو صفر بيظهر هاي لايت لكل فرع فيه رصيد.
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pharmacy_native/app/theme.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:pharmacy_native/data/sale_repository.dart';
import 'package:pharmacy_native/features/pos/pos_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
      version: '1.18.7',
      buildNumber: '38',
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
    // صنف فرعي صفر، وفروع تانية فيها رصيد.
    final a = await repo.saveProduct(Product(
        serverId: 1,
        name: 'أوجمنتين ١ جم أقراص مغلفة — ١٤ قرص',
        priceStrip: 78,
        unitsPerBox: 2,
        unitsPerStrip: 7,
        unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: a, batchNo: 'B1', expiryDate: '2027-06-01', qtyStrips: 0));
    final b = await repo.saveProduct(Product(
        serverId: 2,
        name: 'بانادول ٥٠٠ مجم أقراص',
        priceStrip: 16.50,
        unitsPerBox: 3,
        unitsPerStrip: 10,
        unitKind: 'tablet'));
    await repo.saveBatch(Batch(productId: b, batchNo: 'B2', expiryDate: '2027-06-01', qtyStrips: 9));
  });

  tearDown(() async => db.close());

  ApiClient client() => ApiClient(
        baseUrl: 'https://example.test',
        deviceId: 'dev',
        httpClient: MockClient((req) async {
          Map<String, dynamic> body = {'ok': true};
          if (req.url.path == '/api/branches') {
            body = {
              'ok': true,
              'rows': [
                {'id': 2, 'name': 'فرع المعادي'},
                {'id': 3, 'name': 'فرع مدينة نصر'},
              ],
            };
          } else if (req.url.path == '/api/branches-stock') {
            body = {
              'ok': true,
              'rows': [
                {'product_id': 1, 'branch_id': 2, 'branch_name': 'فرع المعادي', 'stock': 20},
                {'product_id': 1, 'branch_id': 3, 'branch_name': 'فرع مدينة نصر', 'stock': 6},
              ],
            };
          }
          return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
        }),
      );

  Future<void> pumpPos(WidgetTester tester) async {
    await _loadFonts();
    await tester.binding.setSurfaceSize(const Size(412, 900));
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPharmacyTheme(brightness: Brightness.light),
      builder: (context, widget) => Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(412, 900)),
          child: widget ?? const SizedBox.shrink(),
        ),
      ),
      home: PosScreen(
        products: ProductRepository(db: db),
        sales: SaleRepository(db: db),
        userName: 'حسن',
        pharmacyName: 'صيدلية النور',
        branchId: 1,
        api: client(),
      ),
    ));
    await tester.pump();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
    });
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
      if (i == 3) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 900));
        });
      }
    }
  }

  testWidgets('الصنف اللي رصيد فرعي صفر بيظهر فيه هاي لايت لكل فرع', (tester) async {
    await pumpPos(tester);
    // الرصيد الأساسي بتاع فرعي بس.
    expect(find.textContaining('متاح في فرعك'), findsWidgets);
    // هاي لايت بالفروع اللي فيها رصيد (من /api/branches-stock).
    expect(find.textContaining('متوفر في فرع'), findsWidgets);
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/pos_branch_highlight.png'));
  });
}
