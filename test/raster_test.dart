import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/escpos_raster.dart';
import 'package:pharmacy_native/data/receipt.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:pharmacy_native/data/print_service.dart';

class _NullTransport implements EscPosTransport {
  final List<int> written = [];
  @override
  Future<void> write(Uint8List bytes) async => written.addAll(bytes);
}

void main() {
  group('أمر طباعة الصورة GS v 0', () {
    test('الرأس صح والبايتات بتتحول لبتات بالترتيب الصح', () {
      // ٨ نقط عرض × ٢ صف: الصف الأول النقطة الأولى والرابعة سودا
      final image = RasterImage(
        width: 8,
        height: 2,
        bits: [
          true, false, false, true, false, false, false, false,
          false, false, false, false, false, false, false, true,
        ],
      );
      final bytes = encodeRasterCommand(image);
      expect(bytes.sublist(0, 8), [0x1D, 0x76, 0x30, 0x00, 1, 0, 2, 0]);
      expect(bytes[8], 0x90); // 1001 0000
      expect(bytes[9], 0x01); // 0000 0001
      expect(bytes.length, 10);
    });

    test('العرض لازم يكون من مضاعفات ٨', () {
      expect(() => encodeRasterCommand(const RasterImage(width: 10, height: 1, bits: [])),
          throwsArgumentError);
    });

    test('RGBA بيتحول لبتات والشفاف يعتبر أبيض', () {
      final rgba = Uint8List.fromList([
        0, 0, 0, 255, // أسود
        255, 255, 255, 255, // أبيض
        0, 0, 0, 0, // شفاف → أبيض
        255, 0, 0, 255, // أحمر غامق → أسود
      ]);
      final image = rasterFromRgba(rgba, 4, 1);
      expect(image.width, 8); // متكمّل لمضاعف ٨
      expect(image.bits.sublist(0, 4), [true, false, false, true]);
      expect(image.bits.sublist(4, 8), everyElement(isFalse));
    });
  });

  group('رسم الإيصال كصورة', () {
    test('بيعمل صورة فيها محتوى (مش بيضاء خالصة)', () async {
      final raster = await renderReceiptRaster('صيدلية اختبار\nبنادول ٢ × ١٠ = ٢٠\nشكرًا');
      expect(raster.width, 576);
      expect(raster.height, greaterThan(10));
      final black = raster.bits.where((b) => b).length;
      expect(black, greaterThan(100));
      expect(black, lessThan(raster.bits.length)); // فيه أبيض كمان
    });

    test('الطابعة بتبعت أمر الصورة + قطع', () async {
      final transport = _NullTransport();
      final printer = RasterEscPosReceiptPrinter(transport: transport);
      await printer.print(ReceiptData(
        pharmacyName: 'صيدلية اختبار',
        invoiceNo: 'A-1',
        dateTime: DateTime(2026, 12, 22, 10),
        cashierName: 'حسن',
        paymentMethod: 'cash',
        lines: const [ReceiptLine(name: 'بنادول', qty: 2, unitPrice: 10, total: 20)],
        total: 20,
        paid: 20,
        change: 0,
      ));
      expect(transport.written.sublist(0, 3), [0x1B, 0x40, 0x1B]);
      final rasterIndex = _indexOf(transport.written, [0x1D, 0x76, 0x30, 0x00]);
      expect(rasterIndex, greaterThan(0));
      expect(transport.written.sublist(transport.written.length - 6), [0x1B, 0x64, 0x03, 0x1D, 0x56, 0x00]);
    });
  });

  group('الإعداد بيوصل للطابعة', () {
    test('raster مفعّل → طابعة صورة، ومقفول → طابعة نص', () {
      AppSettings settings({required bool raster}) => AppSettings(
            installId: 'x',
            serverUrl: 'https://example.test',
            tenantSlug: 'test-pharmacy',
            deviceName: 'test',
            printerKind: 'network',
            printerHost: '192.168.1.50',
            printerRaster: raster,
          );
      expect(PrintService(settings(raster: true)).printer, isA<RasterEscPosReceiptPrinter>());
      expect(PrintService(settings(raster: false)).printer, isA<EscPosReceiptPrinter>());
    });
  });
}

int _indexOf(List<int> haystack, List<int> needle) {
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return i;
  }
  return -1;
}
