import 'dart:io';
import '../app/i18n.dart';

import 'package:flutter/services.dart';
import 'windows_print.dart';

/// سطر في الفاتورة المطبوعة.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.total,
    this.discount = 0,
    this.discountLabel = '',
    this.unitLabel = '',
  });

  final String name;
  final num qty;
  final double unitPrice;
  final double total;

  /// خصم السطر (عرض/خصم صنف) — بيطبع تحته بسطر واضح.
  final double discount;
  final String discountLabel;

  /// الوحدة المباعة (علبة/شريط/قرص) — بتظهر جنب الكمية في الإيصال.
  final String unitLabel;
}

/// بيانات الفاتورة للطباعة.
class ReceiptData {
  const ReceiptData({
    required this.pharmacyName,
    required this.invoiceNo,
    required this.dateTime,
    required this.lines,
    required this.total,
    this.paid = 0,
    this.change = 0,
    this.discount = 0,
    this.cashierName = '',
    this.phone = '',
    this.paymentMethod = '',
    this.footer = 'شكرًا لتعاملكم معنا',
    this.pharmacyCode = '',
    this.branchName = '',
    this.customerName = '',
    this.taxAmount = 0,
    this.taxIncluded = false,
    this.rounding = 0,
    this.paidParts = const {},
    this.returnPolicy = '',
    this.subtotal = 0,
    this.isReturn = false,
    this.returnNo = '',
    this.originalInvoiceNo = '',
    this.originalDate = '',
    this.refundMethod = '',
    this.customerPhone = '',
    this.customerAddress = '',
    this.showTax = true,
  });

  final String pharmacyName;
  final String invoiceNo;
  final DateTime dateTime;
  final List<ReceiptLine> lines;
  final double total;
  final double paid;
  final double change;
  final double discount;
  final String cashierName;
  final String phone;
  final String paymentMethod;
  final String footer;

  /// كود الصيدلية (TT03) واسم الفرع — في ترويسة الإيصال.
  final String pharmacyCode;
  final String branchName;

  /// اسم العميل لو الفاتورة على حساب/آجل.
  final String customerName;

  /// الضريبة وقيمتها، وهل داخلة في السعر.
  final double taxAmount;
  final bool taxIncluded;

  /// فرق التقريب (موجب = زيادة على العميل، سالب = خصم).
  final double rounding;

  /// تفصيل الدفع المقسّم: كاش/كارت/محفظة/آجل.
  final Map<String, double> paidParts;

  /// سياسة الاسترجاع — بتطبع في الفوتر لو متسجلة.
  final String returnPolicy;

  /// المجموع قبل الخصم — بيطبع لما يكون فيه خصم عشان الحساب يتراجع سطر بسطر.
  final double subtotal;

  /// مستند مرتجع (له ترويسة ورقم خاص).
  final bool isReturn;
  final String returnNo;

  /// الفاتورة الأصلية للمرتجع.
  final String originalInvoiceNo;
  final String originalDate;

  /// طريقة استرداد المبلغ (cash/card/wallet/credit).
  final String refundMethod;

  /// تليفون العميل — بيتطبع في الترويسة مع الاسم.
  final String customerPhone;

  /// عنوان العميل (لو متسجل) — بيتطبع تحت اسمه.
  final String customerAddress;

  /// إظهار سطر الضريبة (إعداد `receipt_show_tax`).
  final bool showTax;
}

/// واجهة الطباعة — قابلة للتبديل بين حراري ESC/POS وطباعة النظام.
abstract class ReceiptPrinter {
  String get id;
  String get label;
  bool get requiresBluetooth;

  Future<void> print(ReceiptData data);
}

/// نقل البايتات للطابعة الحرارية (بلوتوث/USB/شبكة) — بيتنفّذ في طبقة الجهاز.
abstract class EscPosTransport {
  Future<void> write(Uint8List bytes);
}

/// طباعة حرارية ESC/POS مقاس ٨٠ مم (٤٨ حرف في السطر).
class EscPosReceiptPrinter implements ReceiptPrinter {
  EscPosReceiptPrinter({required this.transport, this.charsPerLine = 48, this.codepage = 'cp1256'});

  final EscPosTransport transport;
  final int charsPerLine;

  /// ترميز الحروف العربية — cp1256 هو الأشهر في الطابعات الحرارية بالسوق المصري.
  final String codepage;

  @override
  String get id => 'escpos-80';

  @override
  String get label => 'طابعة حرارية ESC/POS (٨٠ مم)';

  @override
  bool get requiresBluetooth => true;

  @override
  Future<void> print(ReceiptData data) async {
    await transport.write(Uint8List.fromList(buildEscPos(data, charsPerLine: charsPerLine)));
  }

  /// ترميز النص لصفحة الحروف العربية cp1256 (نفس اللي أمر اختيار الصفحة بيحددها).
  static List<int> _encode(String s, int charsPerLine) => encodeCp1256(s);

  /// بناء أوامر ESC/POS — دالة خالصة عشان تتختبر من غير طابعة.
  static List<int> buildEscPos(ReceiptData data, {int charsPerLine = 48}) {
    final bytes = <int>[];
    void raw(List<int> b) => bytes.addAll(b);
    void text(String s) => raw(_encode(s, charsPerLine));

    // تهيئة + اختيار الكود بيج + محاذاة وسط
    raw([0x1B, 0x40]);
    raw([0x1B, 0x74, 0x16]); // cp1256
    raw([0x1B, 0x61, 0x01]); // center

    text('${data.pharmacyName}\n');
    if (data.phone.isNotEmpty) text('${data.phone}\n');
    raw([0x1B, 0x61, 0x00]); // left
    text('-' * charsPerLine + '\n');
    // التذييل جوه نص الفاتورة نفسه — مفيش طباعة مكررة.
    text(_formatReceiptText(data, charsPerLine));
    raw([0x1B, 0x64, 0x03]); // feed 3 lines
    raw([0x1D, 0x56, 0x00]); // cut
    return bytes;
  }
}

/// ترميز النص لصفحة الحروف العربية cp1256 اللي الطابعات الحرارية بتفهمها.
///
/// الأوامر ESC/POS بتختار cp1256 (0x1B 0x74 0x16)، فلازم البايتات تكون
/// بنفس الصفحة — مش UTF-8 — وإلا العربي بيطبع رموز غلط.
const List<String> _cp1256High = [
  '€', 'پ', '‚', 'ƒ', '„', '…', '†', '‡', 'ˆ', '‰', 'ٹ', '‹', 'Œ', 'چ', 'ژ', 'ڈ', 'گ', '‘', 
  '’', '“', '”', '•', '–', '—', 'ک', '™', 'ڑ', '›', 'œ', '‌', '‍', 'ں', ' ', '،', '¢', '£', 
  '¤', '¥', '¦', '§', '¨', '©', 'ھ', '«', '¬', '­', '®', '¯', '°', '±', '²', '³', '´', 'µ', 
  '¶', '·', '¸', '¹', '؛', '»', '¼', '½', '¾', '؟', 'ہ', 'ء', 'آ', 'أ', 'ؤ', 'إ', 'ئ', 'ا', 
  'ب', 'ة', 'ت', 'ث', 'ج', 'ح', 'خ', 'د', 'ذ', 'ر', 'ز', 'س', 'ش', 'ص', 'ض', '×', 'ط', 'ظ', 
  'ع', 'غ', 'ـ', 'ف', 'ق', 'ك', 'à', 'ل', 'â', 'م', 'ن', 'ه', 'و', 'ç', 'è', 'é', 'ê', 'ë', 
  'ى', 'ي', 'î', 'ï', 'ً', 'ٌ', 'ٍ', 'َ', 'ô', 'ُ', 'ِ', '÷', 'ّ', 'ù', 'ْ', 'û', 'ü', '‎', 
  '‏', 'ے', 
];

List<int> encodeCp1256(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    if (rune == 0x0A || rune == 0x0D || rune == 0x09) {
      out.add(rune);
      continue;
    }
    if (rune < 0x80) {
      out.add(rune);
      continue;
    }
    // الأرقام العربية-الهندية (٠-٩ و ۰-۹) مفيش في cp1256 — بتتحول لأرقام عادية
    // عشان تطلع على الطابعة بدل ما تطلع «؟».
    if (rune >= 0x0660 && rune <= 0x0669) {
      out.add(0x30 + (rune - 0x0660));
      continue;
    }
    if (rune >= 0x06F0 && rune <= 0x06F9) {
      out.add(0x30 + (rune - 0x06F0));
      continue;
    }
    final ch = String.fromCharCode(rune);
    final index = _cp1256High.indexOf(ch);
    if (index >= 0) {
      out.add(0x80 + index);
    } else {
      // حرف مش موجود في الصفحة (نادر: إيموجي أو حرف أجنبي) → علامة استفهام
      out.add(0x3F);
    }
  }
  return out;
}

/// فك بايتات cp1256 لنص (للعرض والاختبارات).
String decodeCp1256(List<int> bytes) {
  final buffer = StringBuffer();
  for (final b in bytes) {
    if (b < 0x80) {
      buffer.writeCharCode(b);
    } else {
      final index = b - 0x80;
      buffer.write(index >= 0 && index < _cp1256High.length ? _cp1256High[index] : '?');
    }
  }
  return buffer.toString();
}

/// نقل ESC/POS عبر الشبكة المحلية (طابعة IP على بورت 9100) — من غير أي إذونات زيادة.
class TcpEscPosTransport implements EscPosTransport {
  TcpEscPosTransport({required this.host, this.port = 9100, this.timeout = const Duration(seconds: 6)});

  final String host;
  final int port;
  final Duration timeout;

  @override
  Future<void> write(Uint8List bytes) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      socket.add(bytes);
      await socket.flush();
      await socket.close();
    } finally {
      socket?.destroy();
    }
  }
}

/// جسر الطباعة مع نظام التشغيل (بلوتوث/USB) — التنفيذ في أندرويد Kotlin.
class PrinterPlatformBridge {
  const PrinterPlatformBridge({this.channel = const MethodChannel('pharmacy_native/printer')});

  final MethodChannel channel;

  /// أجهزة البلوتوث المقترنة (اسم + عنوان MAC).
  Future<List<Map<String, String>>> bluetoothDevices() async {
    final result = await channel.invokeMethod<List<dynamic>>('bluetooth.list') ?? const [];
    return result.whereType<Map>().map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString()))).toList();
  }

  /// طباعة من نظام التشغيل (نافذة الطباعة/الطابعة الافتراضية) — أندرويد.
  Future<void> systemPrint(String text) =>
      channel.invokeMethod<void>('system.print', {'text': text});

  /// أجهزة USB المتصلة (اسم + رقم الجهاز).
  Future<List<Map<String, String>>> usbDevices() async {
    final result = await channel.invokeMethod<List<dynamic>>('usb.list') ?? const [];
    return result.whereType<Map>().map((m) => m.map((k, v) => MapEntry(k.toString(), v.toString()))).toList();
  }

  Future<void> writeBluetooth(String address, Uint8List bytes) =>
      channel.invokeMethod<void>('bluetooth.write', {'address': address, 'bytes': bytes});

  Future<void> writeUsb(int deviceId, Uint8List bytes) =>
      channel.invokeMethod<void>('usb.write', {'deviceId': deviceId, 'bytes': bytes});
}

/// طابعة حرارية بلوتوث (ESC/POS ٨٠ مم) — بتمر عبر جسر النظام.
class BluetoothEscPosTransport implements EscPosTransport {
  BluetoothEscPosTransport({required this.address, PrinterPlatformBridge? bridge})
      : _bridge = bridge ?? const PrinterPlatformBridge();

  final String address;
  final PrinterPlatformBridge _bridge;

  @override
  Future<void> write(Uint8List bytes) => _bridge.writeBluetooth(address, bytes);
}

/// طابعة حرارية USB (ESC/POS) — بتمر عبر جسر النظام.
class UsbEscPosTransport implements EscPosTransport {
  UsbEscPosTransport({required this.deviceId, PrinterPlatformBridge? bridge})
      : _bridge = bridge ?? const PrinterPlatformBridge();

  final int deviceId;
  final PrinterPlatformBridge _bridge;

  @override
  Future<void> write(Uint8List bytes) => _bridge.writeUsb(deviceId, bytes);
}

/// طباعة ESC/POS خام على طابعة ويندوز مثبتة (USB أو شبكة) عبر spooler.
class WindowsEscPosTransport implements EscPosTransport {
  WindowsEscPosTransport({required this.printerName});

  final String printerName;

  @override
  Future<void> write(Uint8List bytes) => WindowsPrinter.printRaw(printerName, bytes);
}

/// طباعة من نظام التشغيل (PDF/معاينة) — مفيش أذونات إضافية.
class SystemPrintReceiptPrinter implements ReceiptPrinter {
  SystemPrintReceiptPrinter({required this.handler});

  final Future<void> Function(String text) handler;

  @override
  String get id => 'system';

  @override
  String get label => 'طباعة من النظام';

  @override
  bool get requiresBluetooth => false;

  @override
  Future<void> print(ReceiptData data) => handler(formatText(data));
}

/// نص الفاتورة — بيستخدمه الطباعة العادية والاختبارات.
String formatText(ReceiptData data, {int width = 42}) => _formatReceiptText(data, width);

String _formatReceiptText(ReceiptData data, int width) {
  final b = StringBuffer();
  // ترويسة: اسم الصيدلية + الكود + الفرع + التليفون.
  if (data.isReturn) {
    b.writeln('*** ${tr('فاتورة مرتجع')} ***');
  }
  b.writeln(data.pharmacyName);
  final headerBits = [
    if (data.pharmacyCode.isNotEmpty) '${tr('كود')}: ${data.pharmacyCode}',
    if (data.branchName.isNotEmpty) '${tr('فرع')}: ${data.branchName}',
  ];
  if (headerBits.isNotEmpty) b.writeln(headerBits.join(' · '));
  if (data.phone.isNotEmpty) b.writeln(data.phone);
  b.writeln('-' * width);
  // لافتات الإيصال بتتبع لغة التطبيق، وأسماء الأصناف والعملاء تفضل زي ما هي.
  if (data.isReturn) {
    b.writeln('${tr('رقم المرتجع')}: ${data.returnNo.isEmpty ? data.invoiceNo : data.returnNo}');
    if (data.originalInvoiceNo.isNotEmpty) {
      b.writeln('${tr('الفاتورة الأصلية')}: ${data.originalInvoiceNo}');
    }
    if (data.originalDate.isNotEmpty) {
      b.writeln('${tr('تاريخ الفاتورة الأصلية')}: ${data.originalDate}');
    }
  } else {
    b.writeln('${tr('فاتورة')}: ${data.invoiceNo}');
  }
  b.writeln('${tr('التاريخ')}: ${_fmtDate(data.dateTime)}');
  if (data.cashierName.isNotEmpty) b.writeln('${tr('الكاشير')}: ${data.cashierName}');
  // العميل دايمًا بيبان: اسمه وتليفونه، أو «عميل نقدي».
  final customer = data.customerName.trim().isEmpty ? tr('عميل نقدي') : data.customerName.trim();
  b.writeln('${tr('العميل')}: $customer${data.customerPhone.trim().isEmpty ? '' : ' · ${data.customerPhone.trim()}'}');
  if (data.customerAddress.trim().isNotEmpty) {
    b.writeln('${tr('العنوان')}: ${data.customerAddress.trim()}');
  }
  b.writeln('-' * width);
  for (final line in data.lines) {
    final qty = line.qty == line.qty.roundToDouble()
        ? line.qty.toStringAsFixed(0)
        : line.qty.toStringAsFixed(2);
    final unit = line.unitLabel.isEmpty ? '' : ' ${line.unitLabel}';
    final left = '$qty$unit × ${line.name}';
    if (left.length + line.total.toStringAsFixed(2).length + 1 <= width) {
      b.writeln(_pair(left, line.total.toStringAsFixed(2), width));
    } else {
      // الاسم طويل: بيتطبع كامل على سطر (أو أكتر) وبعده الكمية والسعر —
      // مفيش قطع بالـ«…» في الفاتورة.
      for (final chunk in _wrap(left, width)) {
        b.writeln(chunk);
      }
      b.writeln(_pair('', line.total.toStringAsFixed(2), width));
    }
    if (line.unitPrice > 0) {
      b.writeln(_pair('  ${tr('سعر الوحدة')}', line.unitPrice.toStringAsFixed(2), width));
    }
    if (line.discount > 0) {
      final label = line.discountLabel.isEmpty ? tr('خصم') : line.discountLabel;
      b.writeln(_pair('  $label', '−${line.discount.toStringAsFixed(2)}', width));
    }
  }
  b.writeln('-' * width);
  if (data.discount > 0) {
    if (data.subtotal > 0) {
      b.writeln(_pair(tr('المجموع قبل الخصم'), data.subtotal.toStringAsFixed(2), width));
    }
    b.writeln(_pair(tr('الخصم'), data.discount.toStringAsFixed(2), width));
  }
  if (data.showTax && data.taxAmount > 0) {
    b.writeln(_pair(
        data.taxIncluded ? tr('الضريبة (داخل السعر)') : tr('الضريبة'),
        data.taxAmount.toStringAsFixed(2),
        width));
  }
  if (data.rounding != 0) {
    b.writeln(_pair(tr('التقريب'), data.rounding.toStringAsFixed(2), width));
  }
  if (data.isReturn) {
    b.writeln(_pair(tr('الإجمالي المسترد'), data.total.toStringAsFixed(2), width));
    if (data.refundMethod.isNotEmpty) {
      b.writeln(_pair(tr('طريقة الاسترداد'), _methodLabel(data.refundMethod), width));
    }
  } else {
    b.writeln(_pair(tr('الإجمالي'), data.total.toStringAsFixed(2), width));
  }
  if (data.paymentMethod.isNotEmpty) {
    b.writeln(_pair(tr('طريقة الدفع'), _methodLabel(data.paymentMethod), width));
  }
  if (data.paidParts.isNotEmpty) {
    for (final entry in data.paidParts.entries) {
      if (entry.value <= 0) continue;
      b.writeln(_pair('  ${_methodLabel(entry.key)}', entry.value.toStringAsFixed(2), width));
    }
  }
  if (data.paid > 0) {
    b.writeln(_pair(tr('المدفوع'), data.paid.toStringAsFixed(2), width));
    final due = data.total - data.paid;
    if (due > 0.005) {
      b.writeln(_pair(tr('متبقي'), due.toStringAsFixed(2), width));
    } else {
      b.writeln(_pair(tr('الباقي'), data.change.toStringAsFixed(2), width));
    }
  }
  b.writeln('-' * width);
  if (data.returnPolicy.isNotEmpty) b.writeln(data.returnPolicy);
  // تذييل الفاتورة — بييجي من إعدادات الصيدلية (تذييل الإيصال).
  final footer = data.footer.trim();
  if (footer.isNotEmpty) {
    for (final chunk in _wrap(footer, width)) {
      b.writeln(chunk);
    }
  }
  return b.toString();
}

/// تقسيم نص طويل على سطور بعرض الإيصال (بدون قطع النص).
List<String> _wrap(String text, int width) {
  if (width <= 0) return [text];
  final out = <String>[];
  var rest = text;
  while (rest.length > width) {
    var cut = rest.lastIndexOf(' ', width);
    if (cut <= 0) cut = width;
    out.add(rest.substring(0, cut).trimRight());
    rest = rest.substring(cut).trimLeft();
  }
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

/// سطر بسطر: النص شمال والقيمة يمين على نفس السطر.
String _pair(String left, String right, int width) {
  final space = width - left.length - right.length;
  if (space <= 0) return '$left $right';
  return '$left${' ' * space}$right';
}

String _methodLabel(String method) {
  switch (method) {
    case 'cash':
      return tr('كاش');
    case 'card':
      return tr('كارت');
    case 'wallet':
      return tr('محفظة');
    case 'credit':
      return tr('آجل');
    case 'split':
      return tr('دفع مقسّم');
    default:
      return method;
  }
}

String _fmtDate(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}
