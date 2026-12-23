
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/receipt.dart';

ReceiptData sample() => ReceiptData(
      pharmacyName: 'صيدلية تجريبية',
      invoiceNo: 'INV-20261222-101500',
      dateTime: DateTime(2026, 12, 22, 10, 15),
      lines: const [
        ReceiptLine(name: 'أوجمنتين ١ جم', qty: 2, unitPrice: 25.5, total: 51),
        ReceiptLine(name: 'بنادول', qty: 1, unitPrice: 12, total: 12),
      ],
      total: 63,
      paid: 100,
      change: 37,
      cashierName: 'مستخدم اختبار',
    );

void main() {
  group('نص الفاتورة', () {
    test('فيه رقم الفاتورة والتاريخ والإجمالي', () {
      final text = formatText(sample());
      expect(text, contains('INV-20261222-101500'));
      expect(text, contains('2026-12-22 10:15'));
      expect(text, contains('63.00'));
      expect(text, contains('الباقي'));
    });

    test('كل سطر في حدود العرض', () {
      final text = formatText(sample(), width: 42);
      for (final line in text.split('\n')) {
        expect(line.length, lessThanOrEqualTo(42), reason: 'سطر طويل: $line');
      }
    });

    test('السطور بتبان بالكمية والاسم', () {
      final text = formatText(sample());
      expect(text, contains('2 × أوجمنتين ١ جم'));
      expect(text, contains('1 × بنادول'));
    });
  });

  group('ESC/POS', () {
    test('بيبدأ بأمر التهيئة وينتهي بأمر القطع', () {
      final bytes = EscPosReceiptPrinter.buildEscPos(sample());
      expect(bytes.sublist(0, 2), [0x1B, 0x40]);
      expect(bytes.sublist(bytes.length - 3), [0x1D, 0x56, 0x00]);
    });

    test('فيه اسم الصيدلية ورقم الفاتورة', () {
      final bytes = EscPosReceiptPrinter.buildEscPos(sample());
      final decoded = decodeCp1256(bytes);
      expect(decoded, contains('صيدلية تجريبية'));
      expect(decoded, contains('INV-20261222-101500'));
    });

    test('الطابعة الحرارية بتطلب بلوتوث، النظامية لأ', () {
      final esc = EscPosReceiptPrinter(transport: _NullTransport());
      final sys = SystemPrintReceiptPrinter(handler: (_) async {});
      expect(esc.requiresBluetooth, isTrue);
      expect(sys.requiresBluetooth, isFalse);
      expect(esc.id, isNot(sys.id));
    });

    test('الطباعة النظامية بتبعت النص للمعالج', () async {
      String? captured;
      final printer = SystemPrintReceiptPrinter(handler: (t) async => captured = t);
      await printer.print(sample());
      expect(captured, contains('INV-20261222-101500'));
    });
  });

  customerTests();
}

/// بيانات العميل وتذييل الفاتورة وإظهار الضريبة — من إعدادات التطبيق.
void customerTests() {
  test('اسم العميل وتليفونه وعنوانه بيطبعوا في الفاتورة', () {
    final data = ReceiptData(
      pharmacyName: 'صيدلية تجريبية',
      invoiceNo: 'TT03-000099',
      dateTime: DateTime(2026, 12, 23, 7, 30),
      lines: const [ReceiptLine(name: 'بنادول', qty: 1, unitPrice: 12, total: 12)],
      total: 12,
      customerName: 'حسن السيد',
      customerPhone: '01000000000',
      customerAddress: 'شارع التحرير ٥ — القاهرة',
      footer: 'شكرًا لزيارتكم — الترجيع خلال ٧ أيام',
    );
    final text = formatText(data);
    expect(text, contains('حسن السيد'));
    expect(text, contains('01000000000'));
    expect(text, contains('العنوان'));
    expect(text, contains('شارع التحرير ٥ — القاهرة'));
    expect(text, contains('الترجيع خلال ٧ أيام'));
    final esc = decodeCp1256(EscPosReceiptPrinter.buildEscPos(data));
    expect(esc, contains('حسن السيد'));
    // الطابعة الحرارية بتطبع الأرقام العربية-الهندية أرقام عادية.
    expect(esc, contains('الترجيع خلال 7 أيام'));
  });

  test('تذييل الفاتورة من الإعدادات بيطبع زي ما هو', () {
    final data = ReceiptData(
      pharmacyName: 'صيدلية',
      invoiceNo: 'TT03-1',
      dateTime: DateTime(2026, 12, 23),
      lines: const [],
      total: 0,
      footer: 'تذييل مخصص من الإعدادات',
    );
    expect(formatText(data), contains('تذييل مخصص من الإعدادات'));
    expect(decodeCp1256(EscPosReceiptPrinter.buildEscPos(data)), contains('تذييل مخصص من الإعدادات'));
  });

  test('إظهار/إخفاء سطر الضريبة حسب الإعداد', () {
    final shown = ReceiptData(
      pharmacyName: 'صيدلية',
      invoiceNo: 'TT03-2',
      dateTime: DateTime(2026, 12, 23),
      lines: const [],
      total: 115,
      taxAmount: 15,
    );
    expect(formatText(shown), contains('الضريبة'));
    final hidden = ReceiptData(
      pharmacyName: 'صيدلية',
      invoiceNo: 'TT03-2',
      dateTime: DateTime(2026, 12, 23),
      lines: const [],
      total: 115,
      taxAmount: 15,
      showTax: false,
    );
    expect(formatText(hidden).contains('الضريبة'), isFalse);
    // الإجمالي نفسه مايتغيرش — الإعداد بيخفي السطر بس.
    expect(formatText(hidden), contains('115.00'));
  });
}

class _NullTransport implements EscPosTransport {
  @override
  Future<void> write(List<int> bytes) async {}
}
