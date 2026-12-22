/// عرض الكميات بالوحدات الكبيرة مع الكسر: «٣ علبة + ١ شريط» أو «٢ علبة + ٣ أقراص».
///
/// التطبيق بيخزّن كل حاجة بالشرائط داخليًا، والعرض بس بيتحوّل.
library;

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
  String unitLabel = 'قرص',
  String boxLabel = 'علبة',
  String stripLabel = 'شريط',
  bool zeroLabel = true,
}) {
  if (strips <= 0) return zeroLabel ? '0 $stripLabel' : '';
  final spb = stripsPerBox > 0 ? stripsPerBox : 0;
  final ups = unitsPerStrip > 0 ? unitsPerStrip : 0;

  if (spb <= 0) {
    // مفيش علبة معروفة — بنعرض شرائط (وأقراص لو الكسر مش شريط كامل).
    if (ups > 0 && strips < 1) {
      final units = strips * ups;
      if (units >= 0.99) return '${_num(units)} $unitLabel';
      return '${_num(strips)} $stripLabel';
    }
    return '${_num(strips)} $stripLabel';
  }

  final boxes = (strips / spb).floor();
  final restStrips = strips - boxes * spb;
  final wholeStrips = restStrips.floor();
  final frac = restStrips - wholeStrips;
  final units = ups > 0 ? (frac * ups).round() : 0;

  final parts = <String>[];
  if (boxes > 0) parts.add('$boxes $boxLabel');
  if (wholeStrips > 0) parts.add('$wholeStrips $stripLabel');
  if (units > 0) parts.add('$units $unitLabel');
  if (parts.isEmpty) {
    // كسر شريط صغير جدًا.
    return '${_num(strips)} $stripLabel';
  }
  return parts.join(' + ');
}
