import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/product_models.dart';
import 'package:pharmacy_native/data/product_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  group('قراءة الأصناف من السيرفر بتسامح', () {
    test('active فاضي أو نص أو رقم — الصنف بيفضل ظاهر', () {
      for (final active in <Object?>[1, '1', '', null, '']) {
        final p = Product.fromApi({
          'id': 1,
          'name': 'بانادول',
          'active': active,
          'price_strip': '45',
          'price_box': '',
        });
        expect(p.isActive, isTrue, reason: 'active=$active');
      }
      final inactive = Product.fromApi({'id': 2, 'name': 'قديم', 'active': 0});
      expect(inactive.isActive, isFalse);
      final inactiveText = Product.fromApi({'id': 3, 'name': 'قديم', 'active': '0'});
      expect(inactiveText.isActive, isFalse);
    });

    test('price_box صفر أو نص فاضي — السعر بيقري من price_strip', () {
      final p = Product.fromApi({
        'id': 1,
        'name': 'بانادول',
        'price_box': 0,
        'price_strip': '45',
        'strips_per_box': '24',
        'min_stock': '',
      });
      expect(p.priceBox, 0);
      expect(p.priceStrip, 45);
      expect(p.unitsPerBox, 24);
      expect(p.minStrips, 0);
    });
  });

  group('شاشة الأصناف مش بتخفي حاجة', () {
    sqfliteFfiInit();
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('الأصناف بسعر علبة صفر ومخزون صفر بتظهر في القائمة', () async {
      final repo = ProductRepository(db: db);
      await repo.saveProduct(const Product(serverId: 1, name: 'بسعر شريط فقط', priceStrip: 12, priceBox: 0));
      await repo.saveProduct(const Product(serverId: 2, name: 'مخزون صفر', priceStrip: 20));
      await repo.saveProduct(const Product(serverId: 3, name: 'عليه مخزون', priceStrip: 30));
      final productId = (await repo.list()).firstWhere((r) => r.product.name == 'عليه مخزون').product.id!;
      await repo.saveBatch(Batch(serverId: 11, productId: productId, batchNo: 'B1', expiryDate: '2027-06-30', qtyStrips: 5));

      final rows = await repo.list();
      final names = rows.map((r) => r.product.name).toSet();
      expect(names, containsAll(['بسعر شريط فقط', 'مخزون صفر', 'عليه مخزون']));
      expect(rows.firstWhere((r) => r.product.name == 'مخزون صفر').total, 0);
    });
  });
}
