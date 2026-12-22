import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  sqfliteFfiInit();
  late Database db;
  late ProductRepository repo;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    repo = ProductRepository(db: db);
    // ٥ أصناف: ٣ عليهم مخزون و٢ مخزونهم صفر
    final names = ['أ', 'ب', 'ج', 'د', 'ه'];
    for (var i = 0; i < names.length; i++) {
      final id = await db.insert('products', {
        'name': 'صنف ${names[i]}',
        'price_strip': 10.0 + i,
        'units_per_box': 10,
        'is_active': 1,
      });
      final stock = i < 3 ? 5 : 0;
      await db.insert('batches', {
        'product_id': id,
        'batch_no': 'B$i',
        'expiry_date': '2027-12-31',
        'qty_strips': stock,
        'cost_strip': 6.0,
      });
    }
  });

  tearDown(() async => db.close());

  test('الأصناف اللي عليها مخزون تيجي الأول والمخزون صفر في الآخر', () async {
    final rows = await repo.page();
    expect(rows.length, 5);
    final stocks = rows.map((r) => r.sellable).toList();
    // أول ٣ عندهم مخزون، وآخر ٢ صفر
    expect(stocks.take(3).every((s) => s > 0), isTrue);
    expect(stocks.skip(3).every((s) => s == 0), isTrue);
  });

  test('التحميل بالتدريج: صفحة ٢ أصناف بترجع الباقي من غير تكرار', () async {
    final first = await repo.page(limit: 2, offset: 0);
    final second = await repo.page(limit: 2, offset: 2);
    final third = await repo.page(limit: 2, offset: 4);
    expect(first.length, 2);
    expect(second.length, 2);
    expect(third.length, 1);
    final all = [...first, ...second, ...third].map((r) => r.product.name).toList();
    expect(all.toSet().length, 5, reason: 'مفيش صنف متكرر');
  });

  test('البحث بيفلتر القايمة', () async {
    final rows = await repo.page(query: 'صنف ج');
    expect(rows.length, 1);
    expect(rows.first.product.name, 'صنف ج');
  });

  test('البحث بالباركود كمان', () async {
    await db.update('products', {'barcode': '6221001'}, where: 'name = ?', whereArgs: ['صنف د']);
    final rows = await repo.page(query: '6221001');
    expect(rows.length, 1);
    expect(rows.first.product.name, 'صنف د');
  });
}
