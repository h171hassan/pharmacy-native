import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'receipt.dart';
import '../app/i18n.dart';

/// صورة أحادية اللون (1-bit) جاهزة لأمر GS v 0 في ESC/POS.
class RasterImage {
  const RasterImage({required this.width, required this.height, required this.bits});

  /// العرض لازم يكون من مضاعفات ٨ (بايت لكل ٨ نقط).
  final int width;
  final int height;

  /// بت لكل نقطة، صف ورا صف: 1 = نقطة سودا، 0 = أبيض.
  final List<bool> bits;

  bool bitAt(int x, int y) => bits[y * width + x];

  int get bytesPerRow => width ~/ 8;

  int get byteLength => bytesPerRow * height;
}

/// أمر ESC/POS لطباعة صورة: GS v 0 m xL xH yL yH + بيانات.
///
/// البيانات كل بايت فيه ٨ نقط أفقية، والأولوية للبت الأعلى (نقطة أقصى الشمال).
List<int> encodeRasterCommand(RasterImage image) {
  if (image.width % 8 != 0 || image.width <= 0 || image.height < 0) {
    throw ArgumentError(tr('عرض الصورة لازم يكون من مضاعفات ٨'));
  }
  final bytesPerRow = image.bytesPerRow;
  final data = <int>[];
  for (var y = 0; y < image.height; y++) {
    for (var bx = 0; bx < bytesPerRow; bx++) {
      var byte = 0;
      for (var bit = 0; bit < 8; bit++) {
        final x = bx * 8 + bit;
        final on = image.bits[y * image.width + x];
        if (on) byte |= 0x80 >> bit;
      }
      data.add(byte);
    }
  }
  final header = <int>[
    0x1D, 0x76, 0x30, 0x00,
    bytesPerRow & 0xFF, (bytesPerRow >> 8) & 0xFF,
    image.height & 0xFF, (image.height >> 8) & 0xFF,
  ];
  return [...header, ...data];
}

/// تحويل صورة RGBA (من dart:ui) لصورة أحادية اللون بمقاس ٥٧٦ نقطة (٨٠ مم).
RasterImage rasterFromRgba(Uint8List rgba, int width, int height, {int threshold = 128}) {
  final padded = width % 8 == 0 ? width : width + (8 - width % 8);
  final bits = List<bool>.filled(padded * height, false);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      final a = rgba[i + 3];
      final r = rgba[i];
      final g = rgba[i + 1];
      final b = rgba[i + 2];
      // النقطة تتطبع لو اللون غامق بما يكفي (مع مراعاة الشفافية)
      final luma = a == 0 ? 255 : (0.299 * r + 0.587 * g + 0.114 * b);
      bits[y * padded + x] = luma < threshold;
    }
  }
  return RasterImage(width: padded, height: height, bits: bits);
}

/// بترسم نص الإيصال كصورة (عربي متصل ومظبوط) — بديل الترميز لو الطابعة
/// مش بتوصّل الحروف العربية.
Future<RasterImage> renderReceiptRaster(
  String text, {
  int width = 576,
  double fontSize = 22,
  double padding = 8,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  final builder = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontSize: fontSize, color: const Color(0xFF000000), height: 1.35),
    ),
    textDirection: TextDirection.rtl,
    textAlign: TextAlign.right,
  )..layout(maxWidth: width - padding * 2);

  final height = (builder.height + padding * 2).ceil().clamp(1, 20000);

  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  builder.paint(canvas, Offset(padding, padding));

  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  picture.dispose();
  image.dispose();
  if (data == null) throw StateError(tr('مش قادر أرسم الإيصال كصورة'));
  return rasterFromRgba(data.buffer.asUint8List(), width, height);
}

/// طابعة ESC/POS بترسل الإيصال كصورة بدل نص.
class RasterEscPosReceiptPrinter implements ReceiptPrinter {
  RasterEscPosReceiptPrinter({required this.transport, this.charsPerLine = 48, this.width = 576});

  final EscPosTransport transport;
  final int charsPerLine;
  final int width;

  @override
  String get id => 'escpos-raster-80';

  @override
  String get label => tr('طابعة حرارية ESC/POS (صورة)');

  @override
  bool get requiresBluetooth => true;

  @override
  Future<void> print(ReceiptData data) async {
    final text = formatText(data, width: charsPerLine);
    final raster = await renderReceiptRaster(text, width: width);
    final bytes = <int>[
      0x1B, 0x40, // تهيئة
      0x1B, 0x61, 0x01, // وسط
      ...encodeRasterCommand(raster),
      0x1B, 0x64, 0x03, // تغذية
      0x1D, 0x56, 0x00, // قطع
    ];
    await transport.write(Uint8List.fromList(bytes));
  }
}
