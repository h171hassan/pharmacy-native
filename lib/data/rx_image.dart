import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../app/i18n.dart';

/// صورة الروشتة: بتتصغّر لعرض 1000 بكسل (زي الموقع) وتتحول JPEG data-URI.
class RxImage {
  RxImage._();

  static const int maxWidth = 1000;
  static const int maxSourceBytes = 8 * 1024 * 1024;

  /// أكبر حجم نقبله للـdata-URI — السيرفر بيستقبل صورة الروشتة كنص.
  static const int maxDataUriCharacters = 700000;

  static String toDataUri(List<int> bytes) {
    if (bytes.isEmpty || bytes.length > maxSourceBytes) {
      throw FormatException(tr('الصورة كبيرة جدًا أو غير صالحة.'));
    }
    final decoded = img.decodeImage(Uint8List.fromList(bytes));
    if (decoded == null) throw FormatException(tr('الصورة غير مدعومة.'));
    var resized = decoded;
    if (decoded.width > maxWidth) {
      resized = img.copyResize(decoded, width: maxWidth);
    }
    for (final quality in const [80, 70, 60, 50, 40, 30]) {
      final compressed = img.encodeJpg(resized, quality: quality);
      final uri = 'data:image/jpeg;base64,${base64Encode(compressed)}';
      if (uri.length <= maxDataUriCharacters) return uri;
    }
    throw FormatException(tr('تعذر ضغط الصورة للحجم المسموح.'));
  }
}
