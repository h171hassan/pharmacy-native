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

  static String _two(int v) => v.toString().padLeft(2, '0');

  String get _dateText => '${data.dateTime.year}-${_two(data.dateTime.month)}-'
      '${_two(data.dateTime.day)} ${_two(data.dateTime.hour)}:${_two(data.dateTime.minute)}';

  String _method(String method) => switch (method) {
        'cash' => tr('كاش'),
        'card' => tr('كارت'),
        'wallet' => tr('محفظة'),
        'credit' => tr('آجل'),
        'split' => tr('دفع مقسّم'),
        _ => method,
      };

  String _qtyText(ReceiptLine line) {
    final qty = line.qty == line.qty.roundToDouble()
        ? line.qty.toStringAsFixed(0)
        : line.qty.toStringAsFixed(2);
    return line.unitLabel.isEmpty ? qty : '$qty ${line.unitLabel}';
  }

  @override
  Widget build(BuildContext context) {
    final muted = PharmColors.mutedOf(context);
    final customer = data.customerName.trim().isEmpty ? tr('عميل نقدي') : data.customerName.trim();
    final due = data.total - data.paid;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ترويسة الصيدلية زي ما بتطبع في الإيصال.
        if (data.pharmacyName.trim().isNotEmpty)
          Text(data.pharmacyName.trim(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        if (data.pharmacyCode.trim().isNotEmpty || data.branchName.trim().isNotEmpty)
          Text(
            [
              if (data.pharmacyCode.trim().isNotEmpty) '${tr('كود')}: ${data.pharmacyCode.trim()}',
              if (data.branchName.trim().isNotEmpty) '${tr('فرع')}: ${data.branchName.trim()}',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: muted),
          ),
        if (data.phone.trim().isNotEmpty)
          Text(data.phone.trim(),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: muted)),
        const Divider(),
        if (data.isReturn) ...[
          _row(tr('رقم المرتجع'), data.returnNo.isEmpty ? data.invoiceNo : data.returnNo, muted),
          if (data.originalInvoiceNo.isNotEmpty)
            _row(tr('الفاتورة الأصلية'), data.originalInvoiceNo, muted),
          if (data.originalDate.isNotEmpty)
            _row(tr('تاريخ الفاتورة الأصلية'), data.originalDate, muted),
        ] else
          _row(tr('رقم الفاتورة'), data.invoiceNo, muted),
        _row(tr('التاريخ'), _dateText, muted),
        if (data.cashierName.trim().isNotEmpty) _row(tr('الكاشير'), data.cashierName.trim(), muted),
        _row(tr('العميل'), customer, muted),
        if (data.customerPhone.trim().isNotEmpty)
          _row(tr('تليفون العميل'), data.customerPhone.trim(), muted),
        if (data.customerAddress.trim().isNotEmpty)
          _row(tr('العنوان'), data.customerAddress.trim(), muted),
        if (data.isReturn && data.refundMethod.isNotEmpty)
          _row(tr('طريقة الاسترداد'), _method(data.refundMethod), muted)
        else if (data.paymentMethod.isNotEmpty)
          _row(tr('طريقة الدفع'), _method(data.paymentMethod), muted),
        const Divider(),
        for (final line in data.lines)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _row('${line.name} × ${_qtyText(line)}', line.total.toStringAsFixed(2), muted),
              if (line.unitPrice > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('${tr('سعر الوحدة')} ${line.unitPrice.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 11, color: muted)),
                ),
              if (line.discount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(line.discountLabel.isEmpty ? tr('خصم') : line.discountLabel,
                            style: TextStyle(fontSize: 11, color: PharmColors.dangerOf(context))),
                      ),
                      Text('−${line.discount.toStringAsFixed(2)}',
                          style: TextStyle(
                              fontSize: 11,
                              color: PharmColors.dangerOf(context),
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
            ],
          ),
        const Divider(),
        if (data.subtotal > 0 && data.discount > 0)
          _row(tr('المجموع قبل الخصم'), data.subtotal.toStringAsFixed(2), muted),
        if (data.discount > 0) _row(tr('الخصم'), data.discount.toStringAsFixed(2), muted),
        if (data.showTax && data.taxAmount > 0)
          _row(data.taxIncluded ? tr('الضريبة (داخل السعر)') : tr('الضريبة'),
              data.taxAmount.toStringAsFixed(2), muted),
        if (data.rounding != 0) _row(tr('التقريب'), data.rounding.toStringAsFixed(2), muted),
        _row(
            data.isReturn ? tr('الإجمالي المسترد') : tr('الإجمالي'),
            trf('{amount} ج.م', {'amount': data.total.toStringAsFixed(2)}),
            muted),
        if (!data.isReturn) ...[
          if (data.paidParts.isNotEmpty)
            for (final entry in data.paidParts.entries)
              if (entry.value > 0)
                _row('  ${_method(entry.key)}', entry.value.toStringAsFixed(2), muted),
          _row(tr('المدفوع'), trf('{amount} ج.م', {'amount': data.paid.toStringAsFixed(2)}), muted),
          if (due > 0.005)
            _row(tr('متبقي'), trf('{amount} ج.م', {'amount': due.toStringAsFixed(2)}), muted)
          else
            _row(
                tr('الباقي'),
                trf('{amount} ج.م',
                    {'amount': data.change.clamp(0, double.infinity).toStringAsFixed(2)}),
                muted),
        ],
        const Divider(),
        // نفس نسخة الإيصال اللي بتتبعت للطابعة — تذييل الإعدادات جواها.
        // (خط الواجهة مش monospace: العربي في الخطوط الأحادية بيطلع مربعات
        // على أجهزة كتير، والنص المطبوع نفسه مش بيتأثر.)
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: PharmColors.mintSoft,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            formatText(data, width: 40),
            style: TextStyle(fontSize: 11, height: 1.4, color: muted),
          ),
        ),
        if (note != null) ...[const SizedBox(height: 8), note!],
        if (below != null) ...[const SizedBox(height: 10), below!],
      ],
    );
  }

  Widget _row(String label, String value, Color muted) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 12.5, color: muted))),
            Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
