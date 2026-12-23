import 'dart:io';

import 'escpos_raster.dart';
import 'receipt.dart';
import 'storage.dart';
import 'windows_print.dart';
import '../app/i18n.dart';

/// بيختار الطابعة حسب الإعدادات ويرجّع نسخة جاهزة للطباعة.
class PrintService {
  PrintService(this.settings, {this.onSystemText});

  final AppSettings settings;

  /// لما الطباعة النظامية بتتطلب — التطبيق بيعرض النص/يشاركه.
  final Future<void> Function(String text)? onSystemText;

  /// بيختار الناقل حسب نوع الطباعة المحفوظ في الإعدادات.
  /// هل إحنا على ويندوز؟ (الطباعة هناك بتختلف عن الموبايل).
  bool get onWindows => Platform.isWindows;

  ReceiptPrinter get printer {
    switch (settings.printerKind) {
      case 'windows':
        if (settings.printerName.isNotEmpty) {
          return _escpos(WindowsEscPosTransport(printerName: settings.printerName));
        }
      case 'system':
        // «طباعة من النظام»: على ويندوز بنبعت للطابعة المثبتة (أو الافتراضية)،
        // وعلى أندرويد بنفتح نافذة الطباعة الحقيقية بتاعة النظام.
        if (onWindows) {
          return SystemPrintReceiptPrinter(
              handler: (text) => WindowsPrinter.printText(settings.printerName, text));
        }
        return SystemPrintReceiptPrinter(
            handler: (text) => const PrinterPlatformBridge().systemPrint(text));

      case 'network':
        if (settings.printerHost.isNotEmpty) {
          return _escpos(TcpEscPosTransport(host: settings.printerHost, port: settings.printerPort));
        }
      case 'bluetooth':
        if (settings.printerAddress.isNotEmpty) {
          return _escpos(BluetoothEscPosTransport(address: settings.printerAddress));
        }
      case 'usb':
        if (settings.printerUsbId != 0) {
          return _escpos(UsbEscPosTransport(deviceId: settings.printerUsbId));
        }
    }
    // مفيش طابعة متظبطة: بنفتح طباعة النظام على الإيصال نفسه — مفيش سكوت.
    // (كان بيحصل نسخ للنص للحافظة بس، فمكانش بيوصل أي أمر للطابعة.)
    return SystemPrintReceiptPrinter(handler: (text) async {
      if (onWindows) {
        await WindowsPrinter.printText(settings.printerName, text);
      } else {
        await const PrinterPlatformBridge().systemPrint(text);
      }
      if (onSystemText != null) await onSystemText!(text);
    });
  }

  /// بتبني طابعة ESC/POS، وبتستخدم طباعة الصورة لو الإعداد مفعّل
  /// (حل مشكلة الحروف العربية على الطابعات اللي مش بتدعمها).
  ReceiptPrinter _escpos(EscPosTransport transport) {
    if (settings.printerRaster) {
      return RasterEscPosReceiptPrinter(transport: transport);
    }
    return EscPosReceiptPrinter(transport: transport);
  }

  /// إيصال تجربة للطباعة.
  ReceiptData sampleReceipt() => ReceiptData(
        pharmacyName: tr('صيدلية تجريبية'),
        invoiceNo: 'TEST-0001',
        dateTime: DateTime.now(),
        cashierName: tr('اختبار الطباعة'),
        paymentMethod: 'cash',
        lines: [
          ReceiptLine(name: tr('باراسيتامول ٥٠٠'), qty: 2, unitPrice: 12.5, total: 25),
          ReceiptLine(name: tr('فيتامين سي'), qty: 1, unitPrice: 30, total: 30),
        ],
        total: 55,
        paid: 100,
        change: 45,
      );

  String get label => printer.label;

  Future<void> print(ReceiptData data) => printer.print(data);
}
