import '../app/i18n.dart';
import 'receipt.dart';

/// إعدادات الإيصال المشتركة — اسم الصيدلية وكودها والفرع والتليفون والتذييل
/// وإظهار سطر الضريبة.
///
/// الكاشير وصفحة الفواتير ومستند المرتجع كلهم بيقروا من هنا، فأي تعديل في
/// الشكل أو الإعدادات بيظهر في التلاتة مع بعض (مفيش نسخة بتفوت على التانية).
class ReceiptProfile {
  const ReceiptProfile({
    this.pharmacyName = '',
    this.phone = '',
    this.pharmacyCode = '',
    this.branchName = '',
    this.footer = '',
    this.showTax = true,
  });

  final String pharmacyName;
  final String phone;
  final String pharmacyCode;
  final String branchName;
  final String footer;
  final bool showTax;

  /// اسم الصيدلية المعروض — الافتراضي بتاع التطبيق لو الإعدادات فاضية.
  String get displayName =>
      pharmacyName.trim().isEmpty ? tr('نظام الصيدلية') : pharmacyName.trim();

  /// تذييل الإيصال — الافتراضي لو الإعدادات فاضية.
  String get displayFooter =>
      footer.trim().isEmpty ? tr('شكرًا لتعاملكم معنا') : footer.trim();

  /// من إعدادات الإيصال (`invoice_settings` من السيرفر أو الكاش المحلي).
  factory ReceiptProfile.fromSettings(
    Map<String, dynamic> settings, {
    String pharmacyCode = '',
    String branchName = '',
    String fallbackName = '',
  }) {
    String pick(String key) => (settings[key] ?? '').toString().trim();
    final name = pick('pharmacy_name');
    final taxRaw = pick('receipt_show_tax').toLowerCase();
    return ReceiptProfile(
      pharmacyName: name.isNotEmpty ? name : fallbackName,
      phone: pick('phone'),
      pharmacyCode: pharmacyCode,
      branchName: branchName,
      footer: pick('receipt_footer'),
      showTax: taxRaw.isEmpty ? true : (taxRaw == '1' || taxRaw == 'true' || taxRaw == 'yes'),
    );
  }
}

/// اسم الوحدة المباعة زي ما بيتطبع في الإيصال.
String receiptUnitLabel(String unit) => switch (unit) {
      'box' => tr('علبة'),
      'unit' => tr('وحدة'),
      _ => tr('شريط'),
    };

double _num(Object? value, {double fallback = 0}) =>
    (value is num) ? value.toDouble() : double.tryParse('$value') ?? fallback;

String _text(Object? value, {String fallback = ''}) {
  final text = (value ?? '').toString().trim();
  return text.isEmpty ? fallback : text;
}

DateTime _dateTime(Object? value) {
  final text = (value ?? '').toString();
  return DateTime.tryParse(text) ?? DateTime.now();
}

String _dateOnly(Object? value) {
  final text = (value ?? '').toString();
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return text;
  return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-'
      '${parsed.day.toString().padLeft(2, '0')}';
}

/// سطر الإيصال من سطر فاتورة محفوظ (`sale_items`).
///
/// الكمية بالوحدة اللي اتباعت فعلًا (علبة/شريط/قرص) زي ما الكاشير بيعرضها،
/// وسعر الوحدة = سعر الشريط × معامل الوحدة.
ReceiptLine receiptLineFromSaleItem(Map<String, Object?> item) {
  final strips = _num(item['qty_strips']);
  final unit = (item['unit'] ?? '').toString();
  final factor = _num(item['unit_factor'], fallback: 1);
  final soldQty = _num(item['qty'], fallback: strips);
  final unitPrice = _num(item['price']) * (factor <= 0 ? 1 : factor);
  return ReceiptLine(
    name: _text(item['product_name']),
    qty: soldQty > 0 ? soldQty : strips,
    unitPrice: double.parse(unitPrice.toStringAsFixed(2)),
    total: _num(item['total']),
    discount: _num(item['discount']),
    unitLabel: unit.isEmpty ? '' : receiptUnitLabel(unit),
  );
}

/// فاتورة محفوظة (صف `sales` + سطور `sale_items`) → بيانات الإيصال الكامل.
///
/// [sale] ممكن يكون صف القايمة اللي فيه بيانات العميل (`customer_name`،
/// `customer_phone`، `customer_address`) زي ما `ReturnRepository.invoices`
/// بترجّعه.
ReceiptData receiptDataFromSale({
  required Map<String, Object?> sale,
  required List<Map<String, Object?>> items,
  required ReceiptProfile profile,
  String fallbackCashier = '',
}) {
  final parts = <String, double>{
    if (_num(sale['paid_cash']) > 0) 'cash': _num(sale['paid_cash']),
    if (_num(sale['paid_card']) > 0) 'card': _num(sale['paid_card']),
    if (_num(sale['paid_wallet']) > 0) 'wallet': _num(sale['paid_wallet']),
    if (_num(sale['paid_credit']) > 0) 'credit': _num(sale['paid_credit']),
  };
  return ReceiptData(
    pharmacyName: profile.displayName,
    phone: profile.phone,
    pharmacyCode: profile.pharmacyCode,
    branchName: profile.branchName,
    invoiceNo: _text(sale['invoice_no']),
    dateTime: _dateTime(sale['created_at']),
    cashierName: _text(sale['user_name'], fallback: fallbackCashier),
    customerName: _text(sale['customer_name']),
    customerPhone: _text(sale['customer_phone']),
    customerAddress: _text(sale['customer_address']),
    footer: profile.displayFooter,
    showTax: profile.showTax,
    paymentMethod: _text(sale['payment_method']),
    lines: [for (final item in items) receiptLineFromSaleItem(item)],
    subtotal: _num(sale['subtotal']),
    discount: _num(sale['discount']),
    taxAmount: _num(sale['tax_amount']),
    rounding: _num(sale['rounding_amount']),
    total: _num(sale['total']),
    paid: _num(sale['paid']),
    change: _num(sale['change_due']),
    paidParts: parts,
  );
}

/// رقم المرتجع المعروض: رقم السيرفر لو اتعرف، وإلا رقم محلي مؤقت.
///
/// `returns.invoice_no` بيتكتب فوقه رقم المرتجع بعد المزامنة، فبنعتبره رقم
/// مرتجع إلا لو لسه فيه رقم الفاتورة الأصلية.
String returnDocNumber({required Map<String, Object?> sale, required Map<String, Object?> ret}) {
  final retId = (ret['id'] as num?)?.toInt() ?? 0;
  final originalNo = _text(sale['invoice_no']);
  final stored = _text(ret['invoice_no']);
  return stored.isEmpty || stored == originalNo
      ? 'RT-${retId.toString().padLeft(6, '0')}'
      : stored;
}

/// مرتجع محفوظ (صف `returns` + `return_items`) → مستند مرتجع كامل.
///
/// الفاتورة الأصلية بتيجي من [sale] لأن `returns.invoice_no` بيتكتب فوقه رقم
/// المرتجع بعد المزامنة.
ReceiptData receiptDataFromReturn({
  required Map<String, Object?> sale,
  required Map<String, Object?> ret,
  required List<Map<String, Object?>> items,
  required ReceiptProfile profile,
  String fallbackCashier = '',
}) {
  final originalNo = _text(sale['invoice_no']);
  final returnNo = returnDocNumber(sale: sale, ret: ret);
  return ReceiptData(
    pharmacyName: profile.displayName,
    phone: profile.phone,
    pharmacyCode: profile.pharmacyCode,
    branchName: profile.branchName,
    invoiceNo: originalNo,
    returnNo: returnNo,
    originalInvoiceNo: originalNo,
    originalDate: _dateOnly(sale['created_at']),
    dateTime: _dateTime(ret['created_at']),
    cashierName: _text(ret['user_name'], fallback: fallbackCashier),
    customerName: _text(sale['customer_name']),
    customerPhone: _text(sale['customer_phone']),
    customerAddress: _text(sale['customer_address']),
    footer: profile.displayFooter,
    showTax: profile.showTax,
    isReturn: true,
    refundMethod: _text(ret['refund_method'], fallback: 'cash'),
    lines: [
      for (final item in items)
        ReceiptLine(
          name: _text(item['product_name']),
          qty: _num(item['qty_strips']),
          unitPrice: _num(item['price']),
          total: _num(item['total']),
          unitLabel: tr('شريط'),
        ),
    ],
    total: _num(ret['total']),
  );
}
