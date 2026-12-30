import '../app/i18n.dart';

/// قواعد التحقق المحلية لحقول التفعيل والدخول.
///
/// الهدف: الحقل يرفض القيمة الغلط **قبل** ما تتحفظ أو تتبعت للسيرفر، برسالة
/// تقول السبب — بدل ما العنوان الغلط يتحفظ وبعدين يطلع خطأ عام من الشبكة.
class InputRules {
  InputRules._();

  /// عنوان الخادم: لازم http أو https وله مضيف صالح. مفيش مسافات، ومفيش
  /// مخططات تانية (ftp:// مثلًا) ومفيش نص حر زي «not a url».
  static String? serverUrlError(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return tr('أدخل عنوان الخادم');
    if (text.contains(' ')) return tr('عنوان الخادم مينفعش يكون فيه مسافات');
    final uri = Uri.tryParse(text);
    if (uri == null) return tr('عنوان الخادم مش صالح');
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return tr('عنوان الخادم لازم يبدأ بـ https:// أو http://');
    }
    if (uri.host.isEmpty) return tr('عنوان الخادم ناقص اسم الموقع');
    // localhost مسموح (سيرفر تطوير محلي)، وغير كده لازم نقطة في المضيف.
    if (uri.host != 'localhost' && !uri.host.contains('.')) {
      return tr('اسم الموقع في عنوان الخادم مش صالح');
    }
    return null;
  }

  /// بريد محلي: شكل name@host.tld من غير مسافات. التحقق النهائي على السيرفر.
  static String? emailError(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return tr('أدخل البريد');
    if (text.contains(' ')) return tr('البريد مينفعش يكون فيه مسافات');
    final at = text.indexOf('@');
    if (at <= 0 || at != text.lastIndexOf('@')) return tr('البريد مش صالح');
    final host = text.substring(at + 1);
    if (host.isEmpty || !host.contains('.') || host.startsWith('.') || host.endsWith('.')) {
      return tr('البريد مش صالح');
    }
    if (text.contains('..')) return tr('البريد مش صالح');
    return null;
  }

  /// الـPIN: ٤ لـ٨ أرقام بس.
  static String? pinError(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return tr('أدخل الـPIN');
    if (!RegExp(r'^[0-9]+$').hasMatch(text)) return tr('الـPIN أرقام بس');
    if (text.length < 4) return tr('الـPIN من ٤ لـ٨ أرقام');
    if (text.length > 8) return tr('الـPIN من ٤ لـ٨ أرقام');
    return null;
  }

  /// تنضيف الـPIN أثناء الكتابة: أرقام بس وبحد أقصى ٨.
  static String sanitizePin(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length <= 8 ? digits : digits.substring(0, 8);
  }

  /// اسم الجهاز/المكان: مطلوب وبحد أقصى ٦٠ حرف.
  static const int deviceNameMax = 60;

  /// كود الصيدلية (slug) وبحث الصيدلية — نفس الحدود على كل المنصات.
  static const int slugMax = 48;
  static const int searchMax = 60;

  /// البريد الإلكتروني: أقصى طول نظري للعنوان (RFC 5321) — كان ويندوز
  /// بيقبل ٣٠٠ حرف في الخانة ويكتبهم على السيرفر.
  static const int emailMax = 254;

  /// عنوان الطرف (عميل/مورد) — حد عملي يمنع اللصق الغلط مش نص طويل.
  static const int addressMax = 200;
  static String? deviceNameError(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return tr('أدخل اسم الجهاز/المكان');
    if (text.length > deviceNameMax) {
      return trf('اسم الجهاز أطول من {n} حرف', {'n': '$deviceNameMax'});
    }
    return null;
  }
}
