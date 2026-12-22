import 'dart:convert';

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
      final decoded = utf8.decode(bytes, allowMalformed: true);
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
}

class _NullTransport implements EscPosTransport {
  @override
  Future<void> write(List<int> bytes) async {}
}
