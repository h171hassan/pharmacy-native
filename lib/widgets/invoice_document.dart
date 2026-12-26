import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../data/print_service.dart';
import '../data/receipt.dart';

/// مستند الفاتورة/المرتجع — شكل واحد بيتعرض في الكاشير بعد البيع، وفي صفحة
/// الفواتير لما تفتح فاتورة قديمة، وفي مستند المرتجع.
///
/// نفس `ReceiptData` ونفس `formatText` بتاعة الطباعة، فالشكل والأرقام
/// والإعدادات (اسم الصيدلية، التليفون، الفرع، التذييل، الضريبة) مايختلفوش
/// بين الشاشات التلاتة.
Future<void> showInvoiceDocument(
  BuildContext context, {
  required ReceiptData data,
  PrintService? printer,
  Widget? note,
  Widget Function(BuildContext dialogContext)? below,
}) {
  final accent = data.isReturn ? PharmColors.dangerOf(context) : PharmColors.primaryOf(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(data.isReturn ? Icons.assignment_return_rounded : Icons.receipt_long_rounded,
              color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(data.isReturn ? tr('فاتورة مرتجع') : tr('فاتورة'),
                style: TextStyle(color: accent, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: InvoiceDocumentBody(
            data: data,
            note: note,
            below: below == null ? null : below(ctx),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: formatText(data, width: 40)));
            Navigator.pop(ctx);
          },
          child: Text(tr('نسخ')),
        ),
        if (printer != null)
          TextButton(
            onPressed: () async {
              try {
                await printer.print(data);
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(
                      content: Text(
                          trf('اتبعتت للطباعة — {printer}', {'printer': printer.label}))));
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(trf('تعذرت الطباعة: {error}', {'error': '$e'}))));
                }
              }
            },
            child: Text(tr('طباعة')),
          ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('تمام'))),
      ],
    ),
  );
}

/// جسم المستند: ترويسة البيانات، البنود بخصم كل سطر، الإجماليات، ونسخة الإيصال
/// المطبوعة تحتهم (نفس اللي بتتبعت للطابعة بالحرف).
class InvoiceDocumentBody extends StatelessWidget {
  const InvoiceDocumentBody({super.key, required this.data, this.note, this.below});

  final ReceiptData data;

  /// سطر إضافي تحت المستند (زي «آجل متبقي» أو حالة المزامنة).
  final Widget? note;

  /// أزرار/أقسام إضافية تحت المستند (مرتجع، تم الدفع، قايمة المرتجعات).
  final Widget? below;





  @override
  Widget build(BuildContext context) {
    final muted = PharmColors.mutedOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // نسخة الطباعة بس — نفس النص اللي بيروح للطابعة بالحرف، من غير
        // تكرار بيانات الفاتورة فوقها أو تحتها (كان بيطلع مرتين).
        // نفس نسخة الإيصال اللي بتتبعت للطابعة — تذييل الإعدادات جواها.
        // (خط الواجهة مش monospace: العربي في الخطوط الأحادية بيطلع مربعات
        // على أجهزة كتير، والنص المطبوع نفسه مش بيتأثر.)
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: PharmColors.mintSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            formatText(data, width: 40),
            style: TextStyle(fontSize: 11.5, height: 1.5, color: muted),
          ),
        ),
        if (note != null) ...[const SizedBox(height: 8), note!],
        if (below != null) ...[const SizedBox(height: 10), below!],
      ],
    );
  }

}
