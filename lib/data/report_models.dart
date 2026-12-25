
/// بيانات تقرير المبيعات والأرباح الجاية من السيرفر (`GET /api/reports`).
///
/// السيرفر بيرجّع أرقام كـnum أو نص، فكل القراءات متسامحة.
double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

/// زي [_num] بس بترجع null بدل صفر لما الرقم مش مفهوم — عشان مايظهرش
/// صفر مخترع بدل رقم السيرفر.
double? _numOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final text = v.toString().trim();
  if (text.isEmpty) return null;
  return double.tryParse(text);
}

String _str(dynamic v) => v == null ? '' : v.toString();

Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

List<Map<String, dynamic>> _list(dynamic v) =>
    v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];

class ReportSummary {
  const ReportSummary({
    required this.invoices,
    required this.total,
    required this.subtotal,
    required this.tax,
    required this.rounding,
    required this.offers,
    required this.discount,
    required this.cash,
    required this.card,
    required this.wallet,
    required this.credit,
    required this.insurance,
  });

  final int invoices;
  final double total;
  final double subtotal;
  final double tax;
  final double rounding;
  final double offers;
  final double discount;
  final double cash;
  final double card;
  final double wallet;
  final double credit;
  final double insurance;

  factory ReportSummary.fromJson(Map<String, dynamic> j) => ReportSummary(
        invoices: _num(j['n']).toInt(),
        total: _num(j['total']),
        subtotal: _num(j['subtotal']),
        tax: _num(j['tax']),
        rounding: _num(j['rounding']),
        offers: _num(j['offers']),
        discount: _num(j['discount']),
        cash: _num(j['cash']),
        card: _num(j['card']),
        wallet: _num(j['wallet']),
        credit: _num(j['credit']),
        insurance: _num(j['insurance']),
      );
}

class ProductRow {
  const ProductRow({
    required this.name,
    required this.qty,
    required this.revenue,
    required this.profit,
    this.batchNo = '',
    this.expiryDate = '',
    this.stock = 0,
    this.lastSale = '',
    this.cls = '',
  });

  final String name;
  final double qty;
  final double revenue;
  final double profit;
  final String batchNo;
  final String expiryDate;
  final double stock;
  final String lastSale;
  final String cls;

  ProductRow withClass(String value) => ProductRow(
        name: name,
        qty: qty,
        revenue: revenue,
        profit: profit,
        batchNo: batchNo,
        expiryDate: expiryDate,
        stock: stock,
        lastSale: lastSale,
        cls: value,
      );

  factory ProductRow.fromJson(Map<String, dynamic> j) => ProductRow(
        name: _str(j['name'] ?? j['product_name']),
        qty: _num(j['qty'] ?? j['qty_strips']),
        revenue: _num(j['revenue']),
        profit: _num(j['profit']),
        batchNo: _str(j['batch_no']),
        expiryDate: _str(j['expiry_date']),
        stock: _num(j['stock']),
        lastSale: _str(j['last_sale']),
      );
}

class MovementRow {
  const MovementRow({
    required this.productName,
    required this.type,
    required this.qty,
    required this.note,
    required this.createdAt,
  });

  final String productName;
  final String type;
  final double qty;
  final String note;
  final String createdAt;

  factory MovementRow.fromJson(Map<String, dynamic> j) => MovementRow(
        productName: _str(j['product_name']),
        type: _str(j['type']),
        qty: _num(j['qty_strips']),
        note: _str(j['note']),
        createdAt: _str(j['created_at']),
      );
}

class ReportData {
  const ReportData({
    required this.from,
    required this.to,
    required this.summary,
    required this.grossProfit,
    required this.cogs,
    required this.expenses,
    required this.top,
    required this.byBatch,
    required this.dead,
    required this.expiry,
    required this.movements,
    this.fetchedAt,
    this.profitLedger,
    this.expensesLedger,
    this.netLedger,
    this.ledgerNetProfit,
    this.expensesLedgerRows = 0,
  });

  final String from;
  final String to;
  final ReportSummary summary;
  final double grossProfit;
  final double cogs;
  final double expenses;
  final List<ProductRow> top;
  final List<ProductRow> byBatch;
  final List<ProductRow> dead;
  final List<ProductRow> expiry;
  final List<MovementRow> movements;
  final DateTime? fetchedAt;

  /// الربح والمصروفات من دفتر الأستاذ (لو السيرفر بيرجّعهم) — هي المصدر.
  /// السيرفر بيرجّع `profit_ledger` كـ**object** فيه `gross_profit`/`profit`،
  /// و`expenses_ledger` كـ**object** فيه `total` و`rows` — مش أرقام.
  final double? profitLedger;
  final double? expensesLedger;

  /// صافي الربح من دفتر الأستاذ لو السيرفر رجّعه جوه الـobject (`net_profit`).
  final double? netLedger;

  /// `profit_ledger.profit` — صافي الربح من دفتر الأستاذ مباشرة.
  /// السيرفر: gross_profit = إيراد − تكلفة، profit = إيراد − إجمالي المصروفات
  /// (وإجمالي المصروفات في الأستاذ **شامل** تكلفة البضاعة 5010) — فالطرح
  /// gross − expenses بيكرّر خصم التكلفة، وممنوع هنا.
  final double? ledgerNetProfit;

  /// عدد سطور المصروفات اللي رجعت في `expenses_ledger.rows`.
  final int expensesLedgerRows;

  /// الصافي: `net_profit` من الأستاذ، وإلا `profit_ledger.profit`.
  /// لو الاتنين مش موجودين بيرجع null (الشاشة بتعرض «—») — **ممنوع** أي
  /// حساب محلي زي gross_profit − expenses_ledger.total، لأنه بيخصم تكلفة
  /// البضاعة مرتين (إجمالي المصروفات في الأستاذ شامل 5010).
  double? get net => netLedger ?? ledgerNetProfit;

  factory ReportData.fromJson(Map<String, dynamic> j, {String from = '', String to = '', DateTime? fetchedAt}) {
    final summary = ReportSummary.fromJson(_map(j['summary']));
    final profit = _map(j['profit']);
    final expense = _map(j['expenses']);
    final topRaw = _list(j['top']);
    final top = <ProductRow>[];
    for (var i = 0; i < topRaw.length; i++) {
      top.add(ProductRow.fromJson(topRaw[i]).withClass(abcClass(i, topRaw.length)));
    }
    return ReportData(
      from: from,
      to: to,
      summary: summary,
      grossProfit: _num(profit['p']),
      cogs: _num(profit['cogs']),
      expenses: _num(expense['t']),
      top: top,
      byBatch: _list(j['byBatch']).map(ProductRow.fromJson).toList(),
      dead: _list(j['dead']).map(ProductRow.fromJson).toList(),
      expiry: _list(j['expiry']).map(ProductRow.fromJson).toList(),
      movements: _list(j['movements']).map(MovementRow.fromJson).toList(),
      fetchedAt: fetchedAt,
      // أرقام دفتر الأستاذ — المصدر الرسمي للربح والمصروفات.
      // ممكن ترجع object (الشكل الحالي للسيرفر) أو رقم (نسخ أقدم)، وأي شكل
      // تاني بيتقرا null — ممنوع صفر مخترع.
      profitLedger: _ledgerProfit(j['profit_ledger']),
      expensesLedger: _ledgerExpenses(j['expenses_ledger']),
      netLedger: _ledgerNet(j['profit_ledger']),
      // الكاش المحلي بيكتب الصافي كرقم في `ledger_net_profit` (الشكل القديم
      // كان object)، فبنقبل الاتنين.
      ledgerNetProfit: _ledgerNetProfit(j['profit_ledger']) ?? _numOrNull(j['ledger_net_profit']),
      expensesLedgerRows: _ledgerExpenseRows(j['expenses_ledger']),
    );
  }

  Map<String, dynamic> toJson() => {
        'summary': {
          'n': summary.invoices,
          'total': summary.total,
          'subtotal': summary.subtotal,
          'tax': summary.tax,
          'rounding': summary.rounding,
          'offers': summary.offers,
          'discount': summary.discount,
          'cash': summary.cash,
          'card': summary.card,
          'wallet': summary.wallet,
          'credit': summary.credit,
          'insurance': summary.insurance,
        },
        'profit': {'p': grossProfit, 'cogs': cogs},
        'expenses': {'t': expenses},
        if (profitLedger != null) 'profit_ledger': profitLedger,
        if (expensesLedger != null) 'expenses_ledger': expensesLedger,
        if (netLedger != null) 'net_ledger': netLedger,
        if (ledgerNetProfit != null) 'ledger_net_profit': ledgerNetProfit,
        'top': top.map((p) => {'name': p.name, 'qty': p.qty, 'revenue': p.revenue, 'profit': p.profit}).toList(),
        'byBatch': byBatch
            .map((p) => {'name': p.name, 'batch_no': p.batchNo, 'expiry_date': p.expiryDate, 'qty': p.qty, 'profit': p.profit})
            .toList(),
        'dead': dead.map((p) => {'name': p.name, 'stock': p.stock, 'last_sale': p.lastSale}).toList(),
        'expiry': expiry
            .map((p) => {'product_name': p.name, 'batch_no': p.batchNo, 'expiry_date': p.expiryDate, 'qty_strips': p.qty})
            .toList(),
        'movements': movements
            .map((m) => {
                  'product_name': m.productName,
                  'type': m.type,
                  'qty_strips': m.qty,
                  'note': m.note,
                  'created_at': m.createdAt,
                })
            .toList(),
      };
}

/// تصنيف ABC زي النظام الأصلي: أول ٢٠٪ من الأصناف A، لحد ٥٠٪ B، والباقي C.
String abcClass(int index, int total) {
  if (total <= 0 || index < 0 || index >= total) return 'C';
  if (index < (total * 0.2).ceil()) return 'A';
  if (index < (total * 0.5).ceil()) return 'B';
  return 'C';
}

/// تواريخ التقرير: افتراضيًا من أول الشهر لحد النهارده.
String reportDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class DateRangePreset {
  const DateRangePreset(this.label, this.from, this.to);
  final String label;
  final String from;
  final String to;
}

List<DateRangePreset> rangePresets(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return [
    DateRangePreset('اليوم', reportDate(today), reportDate(today)),
    DateRangePreset('آخر ٧ أيام', reportDate(today.subtract(const Duration(days: 6))), reportDate(today)),
    DateRangePreset('هذا الشهر', reportDate(DateTime(today.year, today.month, 1)), reportDate(today)),
  ];
}

/// ربح دفتر الأستاذ: object ({gross_profit|profit|gross}) أو رقم مباشر.
double? _ledgerProfit(dynamic raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return _numOrNull(raw);
  final m = _map(raw);
  if (m.isEmpty) return null;
  return _numOrNull(m['gross_profit']) ?? _numOrNull(m['gross']) ?? _numOrNull(m['p']);
}

/// `profit_ledger.profit` — الصافي المباشر من الأستاذ.
double? _ledgerNetProfit(dynamic raw) {
  if (raw is num || raw is String) return null;
  final m = _map(raw);
  if (m.isEmpty) return null;
  return _numOrNull(m['profit']);
}

/// صافي الربح لو راجع جوه object دفتر الأستاذ.
double? _ledgerNet(dynamic raw) {
  if (raw is num || raw is String) return null;
  final m = _map(raw);
  if (m.isEmpty) return null;
  return _numOrNull(m['net_profit']) ?? _numOrNull(m['net']);
}

/// مصروفات دفتر الأستاذ: object ({total}) أو رقم مباشر.
double? _ledgerExpenses(dynamic raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return _numOrNull(raw);
  final m = _map(raw);
  if (m.isEmpty) return null;
  return _numOrNull(m['total']) ?? _numOrNull(m['t']);
}

int _ledgerExpenseRows(dynamic raw) {
  final m = _map(raw);
  final rows = m['rows'];
  return rows is List ? rows.length : 0;
}
