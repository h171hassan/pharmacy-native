import 'dart:convert';
import '../app/i18n.dart';

/// فحص مفتاح الترخيص محليًا قبل إرساله للسيرفر.
///
/// الصيغة الرسمية: `PHARM2.<payload>.<signature>` — JWT موقّع بطول ~334 حرف.
/// `LIC-XXXXXXXX` معرّف الترخيص فقط، ومش مفتاح تفعيل.
class LicenseKeyInfo {
  const LicenseKeyInfo({
    required this.raw,
    required this.normalized,
    required this.format,
    this.uid,
    this.clientName,
    this.plan,
  });

  /// النص زي ما المستخدم كتبه.
  final String raw;

  /// النص بعد شيل المسافات والأسطر (المفاتيح بتتنسخ غالبًا بأكثر من سطر).
  final String normalized;

  /// 'PHARM2' أو 'LEGACY-UID' أو 'UNKNOWN'
  final String format;

  /// معرّف الترخيص لو موجود جوه المفتاح (LIC-XXXXXXXX).
  final String? uid;

  /// اسم العميل لو الـpayload مقروء (للعرض فقط — السيرفر هو المرجع).
  final String? clientName;

  final String? plan;

  bool get isOfficial => format == 'PHARM2';
  bool get isLegacyUid => format == 'LEGACY-UID';

  String get shortLabel => uid ?? (normalized.length > 12 ? '${normalized.substring(0, 12)}…' : normalized);
}

class LicenseKeyParser {
  static final RegExp _uidPattern = RegExp(r'LIC-[0-9A-Fa-f]{6,}');
  static final RegExp _allowed = RegExp(r'^[A-Za-z0-9._\-+/=]+$');

  /// بيرجع رسالة خطأ عربي، أو null لو الشكل سليم مبدئيًا.
  static String? validate(String? raw) {
    final n = normalize(raw ?? '');
    if (n.isEmpty) return tr('أدخل مفتاح الترخيص');
    if (!_allowed.hasMatch(n)) return tr('المفتاح فيه رموز غير مسموحة — انسخه زي ما هو من غير تعديل');
    if (n.startsWith('PHARM2')) {
      if (!n.contains('.') || n.split('.').length < 3) {
        return tr('المفتاح ناقص — انسخه كامل من تبويب «التراخيص»');
      }
      return null;
    }
    if (n.length < 12) return tr('المفتاح قصير جدًا — انسخ المفتاح كامل');
    return null;
  }

  static LicenseKeyInfo parse(String? raw) {
    final n = normalize(raw ?? '');
    final uidMatch = _uidPattern.firstMatch(n);
    final parts = n.split('.');
    String format = 'UNKNOWN';
    if (parts.isNotEmpty && parts.first == 'PHARM2') {
      format = 'PHARM2';
    } else if (uidMatch != null && n.toUpperCase().startsWith('LIC-')) {
      format = 'LEGACY-UID';
    }

    String? client;
    String? plan;
    String? payloadUid;
    if (format == 'PHARM2' && parts.length >= 2) {
      final payload = _decodePayload(parts[1]);
      if (payload != null) {
        client = payload['client'] as String?;
        plan = payload['plan'] as String?;
        payloadUid = payload['uid'] as String?;
      }
    }

    return LicenseKeyInfo(
      raw: raw ?? '',
      normalized: n,
      format: format,
      uid: (uidMatch?.group(0) ?? payloadUid)?.toUpperCase(),
      clientName: client,
      plan: plan,
    );
  }

  /// شيل كل المسافات والأسطر — المفاتيح بتتنسخ من الإيميل/الشات بأكثر من سطر.
  static String normalize(String raw) => raw.replaceAll(RegExp(r'\s+'), '').trim();

  static Map<String, dynamic>? _decodePayload(String segment) {
    try {
      var s = segment.replaceAll('-', '+').replaceAll('_', '/');
      while (s.length % 4 != 0) {
        s += '=';
      }
      // فك الـbase64 كـUTF-8 — من غير كده الأسماء العربية بتطلع مشفّرة.
      final decoded = utf8.decode(_b64Decode(s), allowMalformed: true);
      return _asMap(decoded);
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _asMap(String json) {
    try {
      // payload بيبدأ بـ { وينتهي بـ }
      final start = json.indexOf('{');
      final end = json.lastIndexOf('}');
      if (start < 0 || end <= start) return null;
      final body = json.substring(start, end + 1);
      final result = <String, dynamic>{};
      final reg = RegExp(r'"([A-Za-z0-9_]+)"\s*:\s*("(?:[^"\\]|\\.)*"|[0-9]+|true|false|null)');
      for (final m in reg.allMatches(body)) {
        final key = m.group(1)!;
        var value = m.group(2)!;
        if (value.startsWith('"')) {
          value = value.substring(1, value.length - 1);
        }
        result[key] = value;
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  static List<int> _b64Decode(String s) => _B64.decode(s);
}

// تنفيذ base64 محلي بدون استيراد dart:convert في الواجهة (بسيط ومباشر).
class _B64 {
  static const String _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  static List<int> decode(String input) {
    final clean = input.replaceAll('=', '');
    final out = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final ch in clean.split('')) {
      final v = _alphabet.indexOf(ch);
      if (v < 0) throw const FormatException('bad base64');
      buffer = (buffer << 6) | v;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out.add((buffer >> bits) & 0xFF);
      }
    }
    return out;
  }
}
