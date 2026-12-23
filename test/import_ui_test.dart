import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/import_service.dart';
import 'package:pharmacy_native/features/products/import_products_screen.dart';

/// زرار الاستيراد + اختيار الملف + المعاينة قبل الإضافة.
void main() {
  const csv = 'name,barcode,price_box,price_strip\n'
      'أوجمنتين,6221001,210,15\n'
      'بانادول,6221002,60,5\n'
      ',6221003,0,0\n';

  testWidgets('«اختيار ملف» بينادي مستعرض الملفات ويعرض معاينة صالح/مرفوض', (tester) async {
    var calls = 0;
    await tester.binding.setSurfaceSize(const Size(420, 900));
    await tester.pumpWidget(MaterialApp(
      home: ImportProductsScreen(
        picker: () async {
          calls++;
          return (name: 'products.csv', bytes: Uint8List.fromList(utf8.encode(csv)));
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('اختيار ملف'), findsOneWidget);
    await tester.tap(find.text('اختيار ملف'));
    await tester.pumpAndSettle();

    expect(calls, 1);
    expect(find.textContaining('صالح'), findsWidgets);
    expect(find.textContaining('مرفوض'), findsWidgets);
    // السطر الثالث مرفوض (اسم فاضي + سعر صفر) وبيبان برقم سطره.
    expect(find.textContaining('سطر 4'), findsWidgets);
    expect(find.textContaining('إضافة 2'), findsOneWidget);
  });

  testWidgets('autoPick بيفتح المستعرض لوحده', (tester) async {
    var calls = 0;
    await tester.binding.setSurfaceSize(const Size(420, 900));
    await tester.pumpWidget(MaterialApp(
      home: ImportProductsScreen(
        autoPick: true,
        picker: () async {
          calls++;
          return (name: 'products.csv', bytes: Uint8List.fromList(utf8.encode(csv)));
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.textContaining('إضافة 2'), findsOneWidget);
  });

  testWidgets('ملف غلط → رسالة واضحة بدون كسر الشاشة', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 900));
    await tester.pumpWidget(MaterialApp(
      home: ImportProductsScreen(
        picker: () async => (name: 'x.pdf', bytes: Uint8List.fromList(utf8.encode('%PDF-1.4'))),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('اختيار ملف'));
    await tester.pumpAndSettle();
    expect(find.textContaining('نوع الملف مش مدعوم'), findsOneWidget);
  });

  test('الخدمة بترجع صفوف صالحة/مرفوضة بنفس ترتيب الملف', () async {
    final rows = await ImportService().parse(Uint8List.fromList(utf8.encode(csv)), 'p.csv');
    expect(rows.length, 3);
    expect(rows[0].valid, isTrue);
    expect(rows[1].valid, isTrue);
    expect(rows[2].valid, isFalse);
    expect(rows[2].line, 4);
  });
}
