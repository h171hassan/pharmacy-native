import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/qty_format.dart';

void main() {
  group('عرض الكميات بالعلبة والكسر', () {
    test('علب كاملة', () {
      expect(formatPacks(28, stripsPerBox: 14, unitsPerStrip: 10), '2 علبة');
    });

    test('علبة + شرائط', () {
      expect(formatPacks(43, stripsPerBox: 14, unitsPerStrip: 10), '3 علبة + 1 شريط');
    });

    test('علبة + أقراص', () {
      expect(formatPacks(30.3, stripsPerBox: 14, unitsPerStrip: 10), '2 علبة + 2 شريط + 3 قرص');
    });

    test('أقل من شريط', () {
      expect(formatPacks(0.3, stripsPerBox: 14, unitsPerStrip: 10), '3 قرص');
    });

    test('شرائط بس لو مفيش علبة', () {
      expect(formatPacks(7, stripsPerBox: 0, unitsPerStrip: 10), '7 شريط');
    });

    test('علبة = شريط واحد → شرائط', () {
      expect(formatPacks(47, stripsPerBox: 1, unitsPerStrip: 10), '47 شريط');
    });

    test('صفر', () {
      expect(formatPacks(0, stripsPerBox: 14), '0 شريط');
    });
  });
}
