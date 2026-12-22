import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/stock_math.dart';

BatchLike b(int id, String expiry, int qty, {double cost = 10}) =>
    BatchLike(id: id, batchNo: 'B$id', expiryDate: expiry, qtyStrips: qty, costStrip: cost);

void main() {
  final today = DateTime(2026, 12, 22);

  group('الرصيد', () {
    test('الرصيد الصالح بيستثني المنتهي', () {
      final batches = [
        b(1, '2026-12-01', 10), // منتهي
        b(2, '2027-06-01', 25),
        b(3, '2028-01-01', 5),
      ];
      expect(StockMath.totalStrips(batches), 40);
      expect(StockMath.sellableStrips(batches, now: today), 30);
    });

    test('تشغيلة بكمية صفر مش بتتحسب', () {
      expect(StockMath.sellableStrips([b(1, '2027-01-01', 0)], now: today), 0);
    });

    test('الكمية السالبة بتتحسب صفر', () {
      expect(StockMath.totalStrips([b(1, '2027-01-01', -5)]), 0);
    });
  });

  group('FEFO', () {
    test('الترتيب بالأقرب انتهاءً', () {
      final batches = [
        b(1, '2028-01-01', 10),
        b(2, '2027-03-01', 10),
        b(3, '2027-01-01', 10),
      ];
      final order = StockMath.fefoOrder(batches, today: today);
      expect(order.map((x) => x.id).toList(), [3, 2, 1]);
    });

    test('المنتهي بيطلع بره الترتيب', () {
      final order = StockMath.fefoOrder([b(1, '2026-01-01', 10), b(2, '2027-01-01', 5)], today: today);
      expect(order.map((x) => x.id).toList(), [2]);
    });

    test('بدون تاريخ صلاحية بيجي في الآخر', () {
      final order = StockMath.fefoOrder([b(1, '', 5), b(2, '2027-01-01', 5)], today: today);
      expect(order.map((x) => x.id).toList(), [2, 1]);
    });

    test('نفس الصلاحية → الأقدم id الأول', () {
      final order = StockMath.fefoOrder([b(9, '2027-05-01', 5), b(4, '2027-05-01', 5)], today: today);
      expect(order.map((x) => x.id).toList(), [4, 9]);
    });
  });

  group('توزيع الكمية', () {
    test('بيوزع على أكتر من تشغيلة بالترتيب', () {
      final result = StockMath.allocate(
        [b(1, '2027-06-01', 10), b(2, '2027-01-01', 10)],
        15,
        today: today,
      );
      expect(result.fulfilled, isTrue);
      expect(result.allocations.length, 2);
      expect(result.allocations.first.batch.id, 2);
      expect(result.allocations.first.qty, 10);
      expect(result.allocations.last.qty, 5);
      expect(result.shortfall, 0);
    });

    test('العجز بيتسجل والمنتهي بيتفصل', () {
      final result = StockMath.allocate(
        [b(1, '2027-01-01', 4), b(2, '2025-01-01', 6)],
        10,
        today: today,
      );
      expect(result.fulfilled, isFalse);
      expect(result.shortfall, 6);
      expect(result.expiredStrips, 6);
    });

    test('طلب صفر بيرجع فاضي', () {
      final result = StockMath.allocate([b(1, '2027-01-01', 5)], 0, today: today);
      expect(result.allocations, isEmpty);
      expect(result.shortfall, 0);
    });
  });

  group('متوسط التكلفة والحالة', () {
    test('متوسط مرجّح بالكمية', () {
      final cost = StockMath.averageCost(
        [b(1, '2027-01-01', 10, cost: 20), b(2, '2027-06-01', 30, cost: 10)],
        today: today,
      );
      expect(cost, closeTo(12.5, 0.001));
    });

    test('الحالات', () {
      expect(StockMath.stateOf([b(1, '2027-01-01', 50)], minStrips: 5, today: today), StockState.available);
      expect(StockMath.stateOf([b(1, '2027-01-01', 3)], minStrips: 5, today: today), StockState.low);
      expect(StockMath.stateOf(const [], today: today), StockState.out);
      expect(StockMath.stateOf([b(1, '2025-01-01', 9)], today: today), StockState.expiredOnly);
    });

    test('قرب الانتهاء ٩٠ يوم', () {
      expect(StockMath.isNearExpiry(b(1, '2027-02-01', 5), today: today), isTrue);
      expect(StockMath.isNearExpiry(b(1, '2027-09-01', 5), today: today), isFalse);
      expect(StockMath.isNearExpiry(b(1, '2025-09-01', 5), today: today), isFalse);
    });
  });
}
