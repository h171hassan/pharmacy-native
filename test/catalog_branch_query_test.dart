import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/active_branch.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/catalog_sync.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/pharmacy_code.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// سحب الأصناف لازم يبعت فرع الكاشير في `branch_id` — السيرفر بيحسب `stock`
/// على الفرع المبعوت، ولو مش مبعوت بيرجع للفرع الافتراضي بتاع الحساب.
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    PharmacyCode.resetForTests();
    ActiveBranch.resetForTests();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDown(() async => db.close());

  test('الفرع المختار بيتبعت مع /api/products', () async {
    ActiveBranch.resetForTests();
    await ActiveBranch.save(1003);
    expect(await ActiveBranch.current(), 1003);

    Uri? productsUri;
    final api = ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'dev',
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/products') productsUri = req.url;
        return http.Response(jsonEncode({'ok': true, 'rows': []}), 200,
            headers: {'content-type': 'application/json'});
      }),
    );
    await CatalogSync(api: api, db: db).pullAll();
    expect(productsUri, isNotNull);
    expect(productsUri!.queryParameters['all'], '1');
    expect(productsUri!.queryParameters['branch_id'], '1003');
  });
}
