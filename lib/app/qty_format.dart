/// عرض الكميات بالوحدات الكبيرة مع الكسر: «٣ علبة + ١ شريط» أو «٢ علبة + ٣ أقراص».
///
/// التطبيق بيخزّن كل حاجة بالشرائط داخليًا، والعرض بس بيتحوّل.
library;

import 'i18n.dart';

String _num(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  final text = v.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// [strips] إجمالي الشرائط، [stripsPerBox] شريط في العلبة،
/// [unitsPerStrip] قرص/كبسولة في الشريط، و[unitLabel] اسم الوحدة الصغيرة
/// («قرص» مثلًا). بيرجّع نص جاهز للعرض.
String formatPacks(
  double strips, {
  double stripsPerBox = 0,
  double unitsPerStrip = 0,
  String? unitLabel,
  String? boxLabel,
  String? stripLabel,
  bool zeroLabel = true,
}) {
  // الأسماء الافتراضية بتتترجم مع لغة الواجهة.
  final unit = unitLabel ?? tr('قرص');
  final box = boxLabel ?? tr('علبة');
  final strip = stripLabel ?? tr('شريط');
  if (strips <= 0) return zeroLabel ? '0 $strip' : '';
  final spb = stripsPerBox > 0 ? stripsPerBox : 0;
  final ups = unitsPerStrip > 0 ? unitsPerStrip : 0;

  // علبة = 1 شريط معناها مفيش علب فعليًا — بنعرض شرائط.
  if (spb <= 1) {
    if (ups > 0 && strips < 1) {
      final units = strips * ups;
      if (units >= 0.99) return '${_num(units)} $unit';
      return '${_num(strips)} $strip';
    }
    return '${_num(strips)} $strip';
  }

  final boxes = (strips / spb).floor();
  final restStrips = strips - boxes * spb;
  final wholeStrips = restStrips.floor();
  final frac = restStrips - wholeStrips;
  final units = ups > 0 ? (frac * ups).round() : 0;

  final parts = <String>[];
  if (boxes > 0) parts.add('$boxes $box');
  if (wholeStrips > 0) parts.add('$wholeStrips $strip');
  if (units > 0) parts.add('$units $unit');
  if (parts.isEmpty) {
    // كسر شريط صغير جدًا.
    return '${_num(strips)} $strip';
  }
  return parts.join(' + ');
}
