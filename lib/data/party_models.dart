import '../app/i18n.dart';

/// عميل — بنفس حقول النظام الحالي (حد الائتمان + الرصيد + نقاط الولاء).
class Customer {
  const Customer({
    this.id,
    this.serverId,
    required this.name,
    this.phone = '',
    this.address = '',
    this.creditLimit = 0,
    this.balance = 0,
    this.notes = '',
    this.loyaltyPoints = 0,
    this.isActive = true,
  });

  final int? id;
  final int? serverId;
  final String name;
  final String phone;
  final String address;
  final double creditLimit;
  final double balance;
  final String notes;
  final int loyaltyPoints;
  final bool isActive;

  Customer copyWith({
    int? id,
    int? serverId,
    String? name,
    String? phone,
    String? address,
    double? creditLimit,
    double? balance,
    String? notes,
    int? loyaltyPoints,
    bool? isActive,
  }) =>
      Customer(
        id: id ?? this.id,
        serverId: serverId ?? this.serverId,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        creditLimit: creditLimit ?? this.creditLimit,
        balance: balance ?? this.balance,
        notes: notes ?? this.notes,
        loyaltyPoints: loyaltyPoints ?? this.loyaltyPoints,
        isActive: isActive ?? this.isActive,
      );

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'name': name,
        'phone': phone,
        'address': address,
        'credit_limit': creditLimit,
        'balance': balance,
        'notes': notes,
        'loyalty_points': loyaltyPoints,
        'active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      };

  factory Customer.fromDb(Map<String, Object?> m) => Customer(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        name: (m['name'] ?? '').toString(),
        phone: (m['phone'] ?? '').toString(),
        address: (m['address'] ?? '').toString(),
        creditLimit: (m['credit_limit'] as num?)?.toDouble() ?? 0,
        balance: (m['balance'] as num?)?.toDouble() ?? 0,
        notes: (m['notes'] ?? '').toString(),
        loyaltyPoints: (m['loyalty_points'] as num?)?.toInt() ?? 0,
        isActive: (m['active'] as num?)?.toInt() != 0,
      );

  Map<String, Object?> toApi() => {
        if (serverId != null) 'id': serverId,
        'name': name,
        'phone': phone,
        'address': address,
        'credit_limit': creditLimit,
        'balance': balance,
        'notes': notes,
        'active': isActive ? 1 : 0,
      };

  factory Customer.fromApi(Map<String, dynamic> j) => Customer(
        serverId: (j['id'] as num?)?.toInt(),
        name: (j['name'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        address: (j['address'] ?? '').toString(),
        creditLimit: _num(j['credit_limit']),
        balance: _num(j['balance']),
        notes: (j['notes'] ?? '').toString(),
        loyaltyPoints: _int(j['loyalty_points']) ?? 0,
        isActive: _int(j['active']) != 0,
      );
}

/// مورد — الرصيد هنا «علينا له».
class Supplier {
  const Supplier({
    this.id,
    this.serverId,
    required this.name,
    this.phone = '',
    this.email = '',
    this.address = '',
    this.balance = 0,
    this.bonusTerms = '',
    this.isActive = true,
  });

  final int? id;
  final int? serverId;
  final String name;
  final String phone;
  final String email;
  final String address;
  final double balance;
  final String bonusTerms;
  final bool isActive;

  Supplier copyWith({
    int? id,
    int? serverId,
    String? name,
    String? phone,
    String? email,
    String? address,
    double? balance,
    String? bonusTerms,
    bool? isActive,
  }) =>
      Supplier(
        id: id ?? this.id,
        serverId: serverId ?? this.serverId,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        email: email ?? this.email,
        address: address ?? this.address,
        balance: balance ?? this.balance,
        bonusTerms: bonusTerms ?? this.bonusTerms,
        isActive: isActive ?? this.isActive,
      );

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'balance': balance,
        'bonus_terms': bonusTerms,
        'active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      };

  factory Supplier.fromDb(Map<String, Object?> m) => Supplier(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        name: (m['name'] ?? '').toString(),
        phone: (m['phone'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        address: (m['address'] ?? '').toString(),
        balance: (m['balance'] as num?)?.toDouble() ?? 0,
        bonusTerms: (m['bonus_terms'] ?? '').toString(),
        isActive: (m['active'] as num?)?.toInt() != 0,
      );

  Map<String, Object?> toApi() => {
        if (serverId != null) 'id': serverId,
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'balance': balance,
        'bonus_terms': bonusTerms,
        'active': isActive ? 1 : 0,
      };

  factory Supplier.fromApi(Map<String, dynamic> j) => Supplier(
        serverId: (j['id'] as num?)?.toInt(),
        name: (j['name'] ?? '').toString(),
        phone: (j['phone'] ?? '').toString(),
        email: (j['email'] ?? '').toString(),
        address: (j['address'] ?? '').toString(),
        balance: _num(j['balance']),
        bonusTerms: (j['bonus_terms'] ?? '').toString(),
        isActive: _int(j['active']) != 0,
      );
}

int? _int(Object? v) {
  if (v == null || v == '') return null;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim());
}

double _num(Object? v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

/// قواعد الآجل — دوال خالصة.
class CreditMath {
  /// المتاح للعميل على الحساب.
  static double availableCredit(Customer c) {
    final available = c.creditLimit - c.balance;
    return available < 0 ? 0 : _round2(available);
  }

  /// هل يقدر ياخد آجل بالمبلغ ده؟
  static bool canCharge(Customer c, double amount) => amount <= availableCredit(c) + 0.009;

  /// رصيد العميل بعد التحصيل (مش بيقل عن صفر — الزيادة تبقى رصيد له).
  static double balanceAfterPayment(double balance, double paid) => _round2(balance - paid);

  /// رصيد المورد بعد السداد.
  static double supplierAfterPayment(double balance, double paid) => _round2(balance - paid);

  /// تحقق من مبلغ السداد.
  static String? validatePayment(double amount) {
    if (amount <= 0) return tr('المبلغ لازم يكون أكبر من صفر');
    if (amount.isNaN) return tr('مبلغ غير صحيح');
    return null;
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100;
}
