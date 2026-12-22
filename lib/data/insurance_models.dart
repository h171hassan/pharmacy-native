import '../app/i18n.dart';

/// شركة تأمين.
class InsuranceCompany {
  const InsuranceCompany({
    this.id,
    this.serverId,
    required this.name,
    this.phone = '',
    this.coveragePercent = 0,
  });

  final int? id;
  final int? serverId;
  final String name;
  final String phone;
  final double coveragePercent;

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'name': name,
        'phone': phone,
        'coverage_percent': coveragePercent,
      };

  factory InsuranceCompany.fromDb(Map<String, Object?> m) => InsuranceCompany(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        name: (m['name'] ?? '').toString(),
        phone: (m['phone'] ?? '').toString(),
        coveragePercent: _num(m['coverage_percent']),
      );

  factory InsuranceCompany.fromApi(Map<String, dynamic> j) => InsuranceCompany(
        serverId: (j['id'] as num?)?.toInt(),
        name: (j['name'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        coveragePercent: _num(j['coverage_percent']),
      );
}

/// مطالبة تأمين على فاتورة.
class Claim {
  const Claim({
    this.id,
    this.serverId,
    this.saleId,
    this.saleCode = '',
    this.companyName = '',
    this.amount = 0,
    this.status = 'pending',
    this.createdAt = '',
  });

  final int? id;
  final int? serverId;
  final int? saleId;
  final String saleCode;
  final String companyName;
  final double amount;
  final String status;
  final String createdAt;

  String get statusLabel {
    switch (status) {
      case 'pending':
        return tr('معلقة');
      case 'settled':
        return tr('تمت التسوية');
      case 'rejected':
        return tr('مرفوضة');
      default:
        return status;
    }
  }

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'sale_id': saleId,
        'sale_code': saleCode,
        'company_name': companyName,
        'amount': amount,
        'status': status,
        'created_at': createdAt,
      };

  factory Claim.fromDb(Map<String, Object?> m) => Claim(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        saleId: (m['sale_id'] as num?)?.toInt(),
        saleCode: (m['sale_code'] ?? '').toString(),
        companyName: (m['company_name'] ?? '').toString(),
        amount: _num(m['amount']),
        status: (m['status'] ?? 'pending').toString(),
        createdAt: (m['created_at'] ?? '').toString(),
      );

  factory Claim.fromApi(Map<String, dynamic> j) => Claim(
        serverId: (j['id'] as num?)?.toInt(),
        saleId: (j['sale_id'] as num?)?.toInt(),
        saleCode: (j['sale_code'] ?? '').toString(),
        companyName: (j['company_name'] ?? '').toString(),
        amount: _num(j['amount']),
        status: (j['status'] ?? 'pending').toString(),
        createdAt: (j['created_at'] ?? '').toString(),
      );
}

/// دواء مزمن مرتبط بعميل بموعد صرف.
class ChronicMed {
  const ChronicMed({
    this.id,
    this.serverId,
    this.customerName = '',
    this.productName = '',
    this.dose = '',
    this.refillDays = 30,
    this.nextRefill = '',
    this.isActive = true,
  });

  final int? id;
  final int? serverId;
  final String customerName;
  final String productName;
  final String dose;
  final int refillDays;
  final String nextRefill;
  final bool isActive;

  DateTime? get nextRefillDate =>
      nextRefill.isEmpty ? null : DateTime.tryParse(nextRefill.length > 10 ? nextRefill.substring(0, 10) : nextRefill);

  bool isDue({DateTime? today}) {
    final date = nextRefillDate;
    if (date == null) return false;
    final now = today ?? DateTime.now();
    return !date.isAfter(DateTime(now.year, now.month, now.day));
  }

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'customer_name': customerName,
        'product_name': productName,
        'dose': dose,
        'refill_days': refillDays,
        'next_refill': nextRefill,
        'active': isActive ? 1 : 0,
      };

  factory ChronicMed.fromDb(Map<String, Object?> m) => ChronicMed(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        customerName: (m['customer_name'] ?? '').toString(),
        productName: (m['product_name'] ?? '').toString(),
        dose: (m['dose'] ?? '').toString(),
        refillDays: (m['refill_days'] as num?)?.toInt() ?? 30,
        nextRefill: (m['next_refill'] ?? '').toString(),
        isActive: (m['active'] as num?)?.toInt() != 0,
      );

  factory ChronicMed.fromApi(Map<String, dynamic> j) => ChronicMed(
        serverId: (j['id'] as num?)?.toInt(),
        customerName: (j['customer_name'] ?? '').toString(),
        productName: (j['product_name'] ?? '').toString(),
        dose: (j['dose'] ?? '').toString(),
        refillDays: (j['refill_days'] as num?)?.toInt() ?? 30,
        nextRefill: (j['next_refill'] ?? '').toString(),
        isActive: (j['active'] as num?)?.toInt() != 0,
      );
}

/// قيد في سجل الأدوية المراقبة.
class ControlledEntry {
  const ControlledEntry({
    this.id,
    this.serverId,
    required this.productName,
    this.type = 'dispense',
    this.qtyStrips = 0,
    this.balanceAfter = 0,
    this.note = '',
    this.createdAt = '',
  });

  final int? id;
  final int? serverId;
  final String productName;
  final String type;
  final int qtyStrips;
  final int balanceAfter;
  final String note;
  final String createdAt;

  String get typeLabel {
    switch (type) {
      case 'dispense':
        return tr('صرف');
      case 'receive':
        return tr('استلام');
      case 'adjust':
        return tr('تسوية');
      case 'destroy':
        return tr('إتلاف');
      default:
        return type;
    }
  }

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'product_name': productName,
        'type': type,
        'qty_strips': qtyStrips,
        'balance_after': balanceAfter,
        'note': note,
        'created_at': createdAt,
      };

  factory ControlledEntry.fromDb(Map<String, Object?> m) => ControlledEntry(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        productName: (m['product_name'] ?? '').toString(),
        type: (m['type'] ?? 'dispense').toString(),
        qtyStrips: (m['qty_strips'] as num?)?.toInt() ?? 0,
        balanceAfter: (m['balance_after'] as num?)?.toInt() ?? 0,
        note: (m['note'] ?? '').toString(),
        createdAt: (m['created_at'] ?? '').toString(),
      );

  factory ControlledEntry.fromApi(Map<String, dynamic> j) => ControlledEntry(
        serverId: (j['id'] as num?)?.toInt(),
        productName: (j['product_name'] ?? '').toString(),
        type: (j['type'] ?? 'dispense').toString(),
        qtyStrips: (j['qty_strips'] as num?)?.toInt() ?? 0,
        balanceAfter: (j['balance_after'] as num?)?.toInt() ?? 0,
        note: (j['note'] ?? '').toString(),
        createdAt: (j['created_at'] ?? '').toString(),
      );
}

double _num(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}
