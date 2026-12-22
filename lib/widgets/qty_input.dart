import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/i18n.dart';
import '../app/theme.dart';

/// إدخال كمية بوحدتين مع بعض: عدد العلب + عدد الشرائط.
///
/// المجموع بيتحسب بالشريط فورًا وبيتبعت برقم واحد ([onChanged]) — الحساب
/// الداخلي كله بالشريط، والعرض/الإدخال بالعلبة أولًا.
class BoxStripQtyInput extends StatefulWidget {
  const BoxStripQtyInput({
    super.key,
    required this.stripsPerBox,
    required this.onChanged,
    this.initialStrips = 0,
    this.maxStrips,
    this.compact = false,
    this.autofocus = false,
  });

  /// عدد الشرايط في العلبة (١ = مفيش علب فعلية → خانة واحدة بس).
  final int stripsPerBox;
  final ValueChanged<double> onChanged;
  final double initialStrips;
  final double? maxStrips;
  final bool compact;
  final bool autofocus;

  @override
  State<BoxStripQtyInput> createState() => BoxStripQtyInputState();
}

class BoxStripQtyInputState extends State<BoxStripQtyInput> {
  late final TextEditingController _boxes;
  late final TextEditingController _strips;

  int get _perBox => widget.stripsPerBox <= 1 ? 1 : widget.stripsPerBox;

  @override
  void initState() {
    super.initState();
    final boxes = widget.initialStrips <= 0 ? 0 : (widget.initialStrips / _perBox).floor();
    final rest = widget.initialStrips - boxes * _perBox;
    _boxes = TextEditingController(text: boxes <= 0 ? '' : '$boxes');
    _strips = TextEditingController(text: rest <= 0 ? '' : _fmt(rest));
  }

  @override
  void dispose() {
    _boxes.dispose();
    _strips.dispose();
    super.dispose();
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  double get boxesValue => double.tryParse(_boxes.text.trim()) ?? 0;
  double get stripsValue => double.tryParse(_strips.text.trim()) ?? 0;

  double get totalStrips => boxesValue * _perBox + stripsValue;

  void _emit() {
    final total = totalStrips;
    final capped = widget.maxStrips != null && total > widget.maxStrips! ? widget.maxStrips! : total;
    widget.onChanged(capped);
    setState(() {});
  }

  /// نص المجموع: «= ٣ علبة + ٢ شريط = ١١ شريط».
  String get summary {
    final total = totalStrips;
    final boxes = (total / _perBox).floor();
    final rest = total - boxes * _perBox;
    if (_perBox <= 1) return trf('= {strips} شريط', {'strips': _fmt(total)});
    final parts = <String>[];
    if (boxes > 0) parts.add(trf('{count} علبة', {'count': '$boxes'}));
    if (rest > 0) parts.add(trf('{count} شريط', {'count': _fmt(rest)}));
    if (parts.isEmpty) return trf('= {strips} شريط', {'strips': '0'});
    return trf('= {parts} = {strips} شريط', {'parts': parts.join(' + '), 'strips': _fmt(total)});
  }

  @override
  Widget build(BuildContext context) {
    final single = _perBox <= 1;

    Widget field(TextEditingController c, String label, {bool autofocus = false}) => TextField(
          controller: c,
          autofocus: autofocus,
          keyboardType: TextInputType.numberWithOptions(decimal: single),
          inputFormatters: [
            FilteringTextInputFormatter.allow(single ? RegExp(r'[0-9.]') : RegExp(r'[0-9]')),
          ],
          decoration: InputDecoration(labelText: label, isDense: true, hintText: '0'),
          onChanged: (_) => _emit(),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (single)
          field(_strips, tr('الكمية (شريط)'), autofocus: widget.autofocus)
        else
          Row(
            children: [
              Expanded(child: field(_boxes, tr('عدد العلب'), autofocus: widget.autofocus)),
              const SizedBox(width: 8),
              Expanded(child: field(_strips, tr('عدد الشرائط'))),
            ],
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(summary,
              style: TextStyle(fontSize: widget.compact ? 10.5 : 11.5, color: PharmColors.mutedOf(context))),
        ),
      ],
    );
  }
}
