import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/print_service.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/data/windows_print.dart';

/// الطباعة لازم توصل للطابعة فعلًا — أو تقول للمستخدم إنها مش متظبطة.
AppSettings _settings() => AppSettings(
      installId: 'test',
      serverUrl: 'https://example.test',
      tenantSlug: 'tt03',
      deviceName: 'dev',
    );

void main() {
  test('من غير طابعة متظبطة: بيروح لطباعة النظام مش للسكوت', () {
    final settings = _settings()
      ..printerKind = 'bluetooth'
      ..printerAddress = '';
    final service = PrintService(settings);
    // مفيش طابعة متظبطة → طباعة النظام على الإيصال نفسه (نافذة/طابعة افتراضية).
    expect(service.printer, isA<SystemPrintReceiptPrinter>());
  });

  test('«طباعة من النظام» على أندرويد/ويندوز بتروح لمسار النظام مش للحافظة', () {
    final settings = _settings()..printerKind = 'system';
    final service = PrintService(settings, onSystemText: (text) async {});
    if (Platform.isWindows) {
      expect(service.printer.id, 'system');
    } else {
      // على الموبايل: نفس الطابعة النظامية — بتبعت للجسر اللي بيفتح نافذة الطباعة.
      expect(service.printer, isA<SystemPrintReceiptPrinter>());
    }
    expect(service.printer.label.isNotEmpty, isTrue);
  });

  test('ويندوز: من غير اسم طابعة بيطبع على الافتراضية (من غير -Name)', () {
    final script = WindowsPrinter.buildTextScript(printerName: '', filePath: 'x.txt');
    expect(script, contains('Out-Printer'));
    expect(script.contains('-Name'), isFalse);
  });
}
