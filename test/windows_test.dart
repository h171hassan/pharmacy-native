import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/print_service.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/data/windows_print.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

void main() {
  group('طباعة ويندوز — سكربت الإرسال الخام', () {
    test('بيستخدم winspool والبيانات RAW والمسار والطابعة', () {
      final script = WindowsPrinter.buildRawScript(
        printerName: 'POS-58',
        filePath: r'C:\Users\Hassan\AppData\Local\Temp\pharm_print_1.bin',
      );
      expect(script, contains('winspool.drv'));
      expect(script, contains('WritePrinter'));
      expect(script, contains('"RAW"'));
      expect(script, contains("'POS-58'"));
      expect(script, contains(r"'C:\Users\Hassan\AppData\Local\Temp\pharm_print_1.bin'"));
      expect(script, contains('PharmRawPrinter'));
    });

    test('بيهرّب علامات التنصيص المفردة في اسم الطابعة', () {
      final script = WindowsPrinter.buildRawScript(
        printerName: "Ali's Printer",
        filePath: 'x.bin',
      );
      expect(script, contains("'Ali''s Printer'"));
    });

    test('سكربت طباعة النص بيستخدم Out-Printer', () {
      final script = WindowsPrinter.buildTextScript(printerName: 'HP LaserJet', filePath: 'x.txt');
      expect(script, contains('Out-Printer'));
      expect(script, contains("'HP LaserJet'"));
      expect(script, contains('-Encoding UTF8'));
    });

    test('على غير ويندوز بيرفض الطباعة بدل ما يفضل ساكت', () async {
      if (Platform.isWindows) return;
      await expectLater(
        WindowsPrinter.printRaw('POS-58', [1, 2, 3]),
        throwsA(isA<UnsupportedError>()),
      );
      expect(await WindowsPrinter.listPrinters(), isEmpty);
    });
  });

  group('قاعدة البيانات على سطح المكتب (نفس مسار ويندوز)', () {
    test('المصنع على غير الموبايل هو FFI، والجداول بتتعمل عليه', () async {
      sqfliteFfiInit();
      final factory = LocalDb.databaseFactoryForPlatform();
      final dir = await Directory.systemTemp.createTemp('pharm_win_db');
      final db = await factory.openDatabase(
        '${dir.path}/pharmacy_native.db',
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, version) => LocalDb.createSchema(db),
        ),
      );
      await db.insert('app_meta', {'key': 'probe', 'value': 'ok', 'updated_at': ''});
      final rows = await db.query('app_meta', where: 'key = ?', whereArgs: ['probe']);
      expect(rows.single['value'], 'ok');
      // جدول من المراحل الأخيرة موجود كمان
      final tables = await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
      final names = tables.map((r) => r['name'].toString()).toSet();
      expect(names, containsAll(['products', 'sales', 'shifts', 'expenses', 'report_cache', 'stocktake_drafts']));
      await db.close();
      await dir.delete(recursive: true);
    });
  });

  group('ترميز العربي للطابعة الحرارية (cp1256)', () {
    test('الحروف العربية بتتحول لبايتات cp1256 مش UTF-8', () {
      final bytes = encodeCp1256('أبج');
      expect(bytes, [0xC3, 0xC8, 0xCC]); // أ ب ج في cp1256
      expect(bytes.length, 3); // UTF-8 كان هيبقى ٦ بايت
    });

    test('اللاتيني والأرقام والمسافات زي ما هي', () {
      expect(encodeCp1256('Panadol 500'), [80, 97, 110, 97, 100, 111, 108, 32, 53, 48, 48]);
      expect(encodeCp1256('ج.م'), [0xCC, 0x2E, 0xE3]);
    });

    test('الرموز اللي مش في الصفحة بتتحول علامة استفهام', () {
      expect(encodeCp1256('😀'), [0x3F]);
    });

    test('أوامر ESC/POS نفسها بايتات تحكم، والنص اللي جواها cp1256', () {
      final bytes = EscPosReceiptPrinter.buildEscPos(ReceiptData(
        pharmacyName: 'صيدلية',
        invoiceNo: 'A-1',
        dateTime: DateTime(2026, 12, 22, 10, 0),
        cashierName: 'حسن',
        paymentMethod: 'cash',
        lines: const [ReceiptLine(name: 'بنادول', qty: 1, unitPrice: 10, total: 10)],
        total: 10,
        paid: 10,
        change: 0,
      ));
      // اختيار صفحة cp1256
      expect(bytes.sublist(0, 3), [0x1B, 0x40, 0x1B]);
      expect(bytes.contains(0x74) && bytes.contains(0x16), isTrue);
      // العربي بقى بايت واحد لكل حرف، وبيفك صح بـcp1256
      final decoded = decodeCp1256(bytes);
      expect(decoded, contains('صيدلية'));
      expect(decoded, contains('بنادول'));
      expect(utf8.decode(bytes, allowMalformed: true), isNot(contains('صيدلية')));
    });
  });

  group('مسار قاعدة البيانات على ويندوز', () {
    test('بيعمل مجلد pharmacy_native جوه بيانات التطبيق', () async {
      final base = await Directory.systemTemp.createTemp('pharm_support');
      final path = LocalDb.desktopDatabasePath(base.path);
      expect(path, endsWith('pharmacy_native${Platform.pathSeparator}pharmacy_native.db'));
      expect(Directory('${base.path}${Platform.pathSeparator}pharmacy_native').existsSync(), isTrue);
      // نداء تاني مايكررش أو يرمي
      expect(LocalDb.desktopDatabasePath(base.path), path);
      await base.delete(recursive: true);
    });

    test('المسار الكامل بيوصل لقاعدة شغالة بنفس الجداول', () async {
      final base = await Directory.systemTemp.createTemp('pharm_support2');
      final factory = LocalDb.databaseFactoryForPlatform();
      final path = LocalDb.desktopDatabasePath(base.path);
      final db = await factory.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 9, onCreate: (db, v) => LocalDb.createSchema(db)),
      );
      await db.insert('products', {'name': 'باراسيتامول', 'price_strip': 5.5});
      final rows = await db.query('products');
      expect(rows.single['name'], 'باراسيتامول');
      await db.close();
      await base.delete(recursive: true);
    });
  });

  group('اختيار الطابعة على ويندوز', () {
    test('نوع windows بيبني ناقل خام باسم الطابعة', () {
      final settings = AppSettings(
        installId: 'x',
        serverUrl: 'https://example.test',
        tenantSlug: 'test-pharmacy',
        deviceName: 'test',
        printerKind: 'windows',
        printerName: 'POS-80',
      );
      final printer = PrintService(settings).printer;
      expect(printer, isA<EscPosReceiptPrinter>());
      final transport = (printer as EscPosReceiptPrinter).transport;
      expect(transport, isA<WindowsEscPosTransport>());
      expect((transport as WindowsEscPosTransport).printerName, 'POS-80');
    });

    test('نوع windows من غير اسم طابعة بيرجع للطباعة العادية', () {
      final settings = AppSettings(
        installId: 'x',
        serverUrl: 'https://example.test',
        tenantSlug: 'test-pharmacy',
        deviceName: 'test',
        printerKind: 'windows',
        printerName: '',
      );
      expect(PrintService(settings).printer, isA<SystemPrintReceiptPrinter>());
    });

    test('نوع الشبكة لسه بيشتغل على أي منصة', () {
      final settings = AppSettings(
        installId: 'x',
        serverUrl: 'https://example.test',
        tenantSlug: 'test-pharmacy',
        deviceName: 'test',
        printerKind: 'network',
        printerHost: '192.168.1.50',
        printerPort: 9100,
      );
      final printer = PrintService(settings).printer as EscPosReceiptPrinter;
      expect(printer.transport, isA<TcpEscPosTransport>());
    });
  });
}
