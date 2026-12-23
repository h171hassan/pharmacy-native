import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/qty_format.dart';
import 'package:pharmacy_native/data/product_models.dart';

/// رصيد الكارت = رصيد فرع المستخدم بس، والفروع التانية سطر لكل فرع.
void main() {
  final json = <String, dynamic>{
    'id': 500,
    'name': 'صنف تجربة أ — أموكسيسيلين 500',
    'price_box': 47.75,
    'price_strip': 16.50,
    'strips_per_box': 3,
    'tablets_per_strip': 10,
    'unit_kind': 'tablet',
    'stock_strips': 60,
    'stock_boxes': 20,
    'stock_all_strips': 66,
    'stock_all_boxes': 22,
    'stock_other_branches': [
      {'branch_id': 1004, 'branch_name': 'فرع اختبار التطبيق', 'qty_strips': 6, 'qty_boxes': 2},
    ],
  };

  test('الرصيد الأساسي من stock_strips مش stock_all', () {
    final p = Product.fromApi(json);
    expect(p.stockStrips, 60);
    expect(p.stockBoxes, 20);
    expect(p.stockAllStrips, 66);
    // الكارت بيعرض 20 علبة (60 شريط) — مش 22 علبة.
    final label = formatPacks(p.stockStrips,
        stripsPerBox: p.unitsPerBox.toDouble(), unitsPerStrip: p.unitsPerStrip.toDouble(), unitLabel: p.unitKindLabel);
    expect(label.contains('20'), isTrue, reason: label);
    expect(label.contains('22'), isFalse, reason: label);
  });

  test('الفروع التانية من stock_other_branches برصيدها', () {
    final p = Product.fromApi(json);
    expect(p.otherBranches.length, 1);
    expect(p.otherBranches.first.branchId, 1004);
    expect(p.otherBranches.first.name, 'فرع اختبار التطبيق');
    expect(p.otherBranches.first.qtyStrips, 6);
    final label = formatPacks(p.otherBranches.first.qtyStrips,
        stripsPerBox: p.unitsPerBox.toDouble(), unitsPerStrip: p.unitsPerStrip.toDouble(), unitLabel: p.unitKindLabel);
    expect(label.contains('2'), isTrue, reason: label);
  });

  test('لو السيرفر مش باعت تفصيل فروع، stock بيتقرا كرصيد فرع', () {
    final p = Product.fromApi({'id': 501, 'name': 'صنف', 'strips_per_box': 3, 'stock': 12});
    expect(p.stockStrips, 12);
  });

  test('stock هو رصيد فرعي زي ما السيرفر بيحسبه — مفيش طرح', () {
    final p = Product.fromApi({
      'id': 502,
      'name': 'صنف',
      'strips_per_box': 3,
      'stock': 10,
      'stock_all_strips': 20,
      'stock_other_branches': [
        {'branch_id': 1004, 'branch_name': 'فرع تاني', 'qty_strips': 4},
        {'branch_id': 1005, 'branch_name': 'فرع تالت', 'qty_strips': 6},
      ],
    });
    expect(p.stockStrips, 10);
    expect(p.stockIsTotal, isFalse);
    expect(p.otherBranches.length, 2);
    expect(p.otherBranches.map((b) => b.qtyStrips).reduce((a, b) => a + b), 10);
  });

  test('branches_stock: اسم كل فرع وكميته بالعلبة والشريط', () {
    final p = Product.fromApi({
      'id': 504,
      'name': 'صنف',
      'strips_per_box': 3,
      'stock_strips': 0,
      'stock_all_strips': 12,
      'branches_stock': [
        {'branch_id': 1, 'branch_name': 'فرع المعادي', 'qty_strips': 12, 'qty_boxes': 4.0},
        {'branch_id': 2, 'branch_name': 'فرع مدينة نصر', 'qty_strips': 0, 'qty_boxes': 0},
      ],
      'stock_other_branches': [
        {'branch_id': 1, 'branch_name': 'فرع المعادي', 'qty_strips': 12, 'qty_boxes': 4.0},
      ],
    });
    expect(p.branchesStock.length, 2);
    expect(p.branchesStock.first.name, 'فرع المعادي');
    expect(p.branchesStock.first.qtyStrips, 12);
    expect(p.otherBranches.single.name, 'فرع المعادي');
  });

  test('حساب مالوش فرع: stock = stock_all وفيه أكتر من فرع → إجمالي كل الفروع', () {
    final p = Product.fromApi({
      'id': 505,
      'name': 'صنف',
      'strips_per_box': 3,
      'stock': 12,
      'stock_all_strips': 12,
      'branches_stock': [
        {'branch_id': 1, 'branch_name': 'فرع المعادي', 'qty_strips': 6, 'qty_boxes': 2.0},
        {'branch_id': 2, 'branch_name': 'فرع مدينة نصر', 'qty_strips': 6, 'qty_boxes': 2.0},
      ],
    });
    expect(p.stockIsTotal, isTrue);
    expect(p.stockStrips, 12);
  });

  test('الإجمالي المجمّع لوحده (من غير stock) مايتقراش رصيد فرعي', () {
    final p = Product.fromApi({
      'id': 503,
      'name': 'صنف',
      'strips_per_box': 3,
      'stock_all': 25,
      'stock_other_branches': [
        {'branch_id': 1004, 'branch_name': 'فرع تاني', 'qty_strips': 25},
      ],
    });
    expect(p.stockStrips, 0);
  });
}
