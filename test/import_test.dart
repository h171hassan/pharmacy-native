import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/import_service.dart';

/// استيراد الأصناف: xlsx وcsv حقيقيين، وأخطاء واضحة لكل حالة فشل.
void main() {
  final service = ImportService();

  Uint8List xlsxBytes(List<List<String?>> rows) {
    final excel = Excel.createExcel();
    final sheet = excel['Products'];
    for (final row in rows) {
      sheet.appendRow(row.map((c) => c == null ? null : TextCellValue(c)).toList());
    }
    return Uint8List.fromList(excel.encode()!);
  }

  const header = [
    'name',
    'barcode',
    'active_ingredient',
    'category',
    'form',
    'manufacturer',
    'price_box',
    'price_strip',
    'strips_per_box',
    'min_stock',
    'requires_rx',
    'controlled',
  ];

  test('ملف xlsx حقيقي بثلاث صفوف → ثلاث صفوف صالحة', () async {
    final bytes = xlsxBytes([
      header,
      ['أوجمنتين 1جم', '6221001', 'أموكسيسيلين', 'مضاد حيوي', 'أقراص', 'GSK', '210', '15', '14', '10', '0', '0'],
      ['بانادول 24', '6221002', 'باراسيتامول', 'مسكن', 'أقراص', 'GSK', '60', '5', '12', '6', '0', '0'],
      ['فولتارين جل', '6221003', 'ديكلوفيناك', 'مسكن', 'جل', 'نوفارتس', '85', '0', '1', '3', '0', '0'],
    ]);
    final rows = await service.parse(bytes, 'products.xlsx');
    expect(rows.length, 3);
    expect(rows.every((r) => r.valid), isTrue, reason: rows.map((r) => r.error).join(' · '));
    expect(rows.first.name, 'أوجمنتين 1جم');
    expect(rows.first.values['price_box'], '210');
  });

  test('ملف csv بفاصلة منقوطة وBOM وأعمدة بأحرف كبيرة', () async {
    const csv = '\uFEFFName;Barcode;Price_Box;Price_Strip;Strips_Per_Box\n'
        'أوجمنتين;6222001;210;15;14\n'
        'بانادول;6222002;60;5;12\n'
        'فولتارين;6222003;85;0;1\n';
    final rows = await service.parse(Uint8List.fromList(utf8.encode(csv)), 'p.csv');
    expect(rows.length, 3);
    expect(rows.every((r) => r.valid), isTrue, reason: rows.map((r) => r.error).join(' · '));
    expect(rows.first.name, 'أوجمنتين');
  });

  test('أعمدة بالعربي (نفس القالب المترجم) بتتقرا', () async {
    const csv = 'الاسم,الباركود,سعر العلبة,سعر الشريط,شرائط في العلبة\n'
        'أوجمنتين,6223001,210,15,14\n'
        'بانادول,6223002,60,5,12\n';
    final rows = await service.parse(Uint8List.fromList(utf8.encode(csv)), 'ar.csv');
    expect(rows.length, 2);
    expect(rows.first.name, 'أوجمنتين');
    expect(rows.first.values['price_box'], '210');
  });

  test('ملف xls القديم → رسالة واضحة مش استثناء غامض', () async {
    final ole = Uint8List.fromList([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0, 0, 0, 0]);
    await expectLater(
      service.parse(ole, 'old.xls'),
      throwsA(isA<ImportException>().having(
          (e) => e.message, 'message', contains('xls'))),
    );
  });

  test('نوع ملف غريب → رسالة «نوع الملف مش مدعوم»', () async {
    final pdf = Uint8List.fromList(utf8.encode('%PDF-1.4\n1 0 obj\n'));
    await expectLater(
      service.parse(pdf, 'file.pdf'),
      throwsA(isA<ImportException>().having(
          (e) => e.message, 'message', contains('نوع الملف مش مدعوم'))),
    );
  });

  test('عمود الاسم ناقص → رسالة بتقول العمود الناقص', () async {
    const csv = 'barcode,price_box\n6224001,210\n';
    await expectLater(
      service.parse(Uint8List.fromList(utf8.encode(csv)), 'p.csv'),
      throwsA(isA<ImportException>().having((e) => e.message, 'message', contains('name'))),
    );
  });

  test('صفوف فيها مشاكل: باركود مكرر وسعر غلط — مع رقم السطر', () async {
    const csv = 'name,barcode,price_box,price_strip\n'
        'أوجمنتين,6225001,210,15\n'
        'بانادول,6225001,60,5\n'
        'فولتارين,,0,0\n';
    final rows = await service.parse(Uint8List.fromList(utf8.encode(csv)), 'p.csv');
    expect(rows.length, 3);
    expect(rows[0].valid, isTrue);
    expect(rows[1].valid, isFalse);
    expect(rows[1].error.contains('2'), isTrue,
        reason: 'الرسالة بتقول أول سطر فيه الباركود: ${rows[1].error}');
    expect(rows[2].valid, isFalse);
    expect(rows[2].error.contains('السعر'), isTrue);
    expect(rows.where((r) => r.valid).length, 1);
  });

  test('سعر فيه «ج.م» أو فواصل بيتقرا كرقم', () async {
    const csv = 'name,barcode,price_box,price_strip\nأوجمنتين,6226001,"210.00 ج.م",15\n';
    final rows = await service.parse(Uint8List.fromList(utf8.encode(csv)), 'p.csv');
    expect(rows.first.valid, isTrue, reason: rows.first.error);
  });

  test('القالب الجاهز بيتقرا صالح', () async {
    final rows = await service.parse(Uint8List.fromList(utf8.encode(ImportService.template())), 'template.csv');
    expect(rows.length, 2);
    expect(rows.every((r) => r.valid), isTrue, reason: rows.map((r) => r.error).join(' · '));
  });

  group('الرفع للسيرفر', () {
    ApiClient client(MockClient mock) =>
        ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', httpClient: mock);

    test('المسار الجماعي موجود → بيستخدمه مرة واحدة', () async {
      final calls = <String>[];
      Map<String, dynamic>? sent;
      final mock = MockClient((req) async {
        calls.add(req.url.path);
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'ok': true, 'created': 3, 'updated': 0}), 200,
            headers: {'content-type': 'application/json'});
      });
      final rows = await service.parse(
          Uint8List.fromList(utf8.encode('name,barcode,price_box\nأ,1,10\nب,2,20\nج,3,30\n')), 'p.csv');
      final result = await ImportService(api: client(mock)).upload(rows);
      expect(result.created, 3);
      expect(result.failed, 0);
      expect(calls, ['/api/import/products']);
      // العقد: مصفوفة `products` بالحقول دي بالحرف.
      final products = (sent?['products'] as List).cast<Map<String, dynamic>>();
      expect(products.length, 3);
      expect(products.first.keys.toSet(), {
        'name', 'barcode', 'category', 'form', 'manufacturer', 'active_ingredient',
        'price_box', 'price_strip', 'strips_per_box', 'min_stock',
        'requires_rx', 'controlled', 'active',
      });
      expect(products.first['price_box'], 10);
      expect(products.first['active'], 1);
    });

    test('أخطاء السيرفر بتترجم لرقم السطر في الملف', () async {
      final mock = MockClient((req) async => http.Response(
          jsonEncode({
            'ok': true,
            'mode': 'array',
            'received': 3,
            'created': 2,
            'updated': 0,
            'ok_count': 2,
            'errors': [
              {'index': 1, 'name': 'ب', 'barcode': '2', 'error': 'باركود مكرر داخل نفس الطلب'}
            ],
          }),
          200,
          headers: {'content-type': 'application/json'}));
      final rows = await service.parse(
          Uint8List.fromList(utf8.encode('name,barcode,price_box\nأ,1,10\nب,2,20\nج,3,30\n')), 'p.csv');
      final result = await ImportService(api: client(mock)).upload(rows);
      expect(result.created, 2);
      expect(result.failed, 1);
      // الصف التاني في الطلب = السطر ٣ في الملف (سطر العناوين هو ١).
      expect(result.errors.first.contains('3'), isTrue, reason: result.errors.first);
      expect(result.errors.first.contains('باركود مكرر'), isTrue);
    });

    test('أكتر من ١٠٠ صف → بيقسم على دفعات', () async {
      final batches = <int>[];
      final mock = MockClient((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final count = (body['products'] as List).length;
        batches.add(count);
        return http.Response(jsonEncode({'ok': true, 'created': count, 'updated': 0}), 200,
            headers: {'content-type': 'application/json'});
      });
      final csv = StringBuffer('name,barcode,price_box\n');
      for (var i = 0; i < 150; i++) {
        csv.writeln('صنف $i,B$i,10');
      }
      final rows = await service.parse(Uint8List.fromList(utf8.encode(csv.toString())), 'p.csv');
      final result = await ImportService(api: client(mock)).upload(rows);
      expect(batches, [100, 50]);
      expect(result.created, 150);
    });

    test('المسار الجماعي 404 → بيرجع لإنشاء صنف صنف', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (req.url.path == '/api/import/products') {
          return http.Response(jsonEncode({'ok': false, 'error': 'Not found'}), 404,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true, 'id': 10}), 200,
            headers: {'content-type': 'application/json'});
      });
      final rows = await service.parse(
          Uint8List.fromList(utf8.encode('name,barcode,price_box\nأ,1,10\nب,2,20\nج,3,30\n')), 'p.csv');
      final result = await ImportService(api: client(mock)).upload(rows);
      expect(result.created, 3);
      expect(calls.where((c) => c == 'POST /api/products').length, 3);
    });

    test('صف مرفوض محليًا مايتحاولش يترفع، وبيتحسب في الفشل', () async {
      var posts = 0;
      final mock = MockClient((req) async {
        posts++;
        return http.Response(jsonEncode({'ok': true, 'created': 1}), 200,
            headers: {'content-type': 'application/json'});
      });
      final rows = await service.parse(
          Uint8List.fromList(utf8.encode('name,barcode,price_box\nأ,1,10\n,2,20\n')), 'p.csv');
      final result = await ImportService(api: client(mock)).upload(rows);
      expect(result.created, 1);
      expect(result.failed, 1);
      expect(posts, 1);
    });
  });
}
