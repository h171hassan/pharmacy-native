import '../app/i18n.dart';

/// قراءة الأرقام الجاية من السيرفر في شاشات المحاسبة.
///
/// الفرق عن `double.tryParse(v) ?? 0`: أي قيمة ناقصة أو مش رقم بتتسجل في
/// [missing] بدل ما تتحول 0.00 في صمت — والشاشة بتعرض تحذير بالحقول دي.
/// الرقم اللي مش مقروء بيتعرض «—» مش صفر، عشان مايتلخبطش مع رصيد حقيقي.
class AmountReader {
  final List<String> missing = [];

  /// بيرجّع الرقم، أو null لو القيمة ناقصة/مش رقم.
  double? read(Object? value, String label) {
    if (value == null) {
      _note(label);
      return null;
    }
    if (value is num) {
      final v = value.toDouble();
      if (v.isNaN || v.isInfinite) {
        _note(label);
        return null;
      }
      return v;
    }
    final text = value.toString().trim();
    if (text.isEmpty) {
      _note(label);
      return null;
    }
    final parsed = double.tryParse(text.replaceAll(',', ''));
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      _note(label);
      return null;
    }
    return parsed;
  }

  /// نفس القراءة لكن بصفر للحساب الجماعي (الإجماليات) — مع تسجيل النقص.
  double orZero(Object? value, String label) => read(value, label) ?? 0;

  /// نص العرض: الرقم لقرشين، أو «—» لو مش مقروء.
  String text(Object? value, String label) {
    final v = read(value, label);
    return v == null ? '—' : v.toStringAsFixed(2);
  }

  /// نص العرض برقم جاهز (بعد حساب محلي).
  static String format(double? value) => value == null ? '—' : value.toStringAsFixed(2);

  bool get hasMissing => missing.isNotEmpty;

  String get missingLabel => missing.toSet().join(' · ');

  /// تحذير العرض لو فيه حقول ناقصة.
  String? get warning => hasMissing
      ? trf('حقول ناقصة أو غير مفهومة من السيرفر: {fields}', {'fields': missingLabel})
      : null;

  void _note(String label) {
    if (!missing.contains(label)) missing.add(label);
  }
}
