import 'api_client.dart';

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

String _str(dynamic v) => v == null ? '' : v.toString();

/// صف مرتب موظف في شهر.
class PayrollRow {
  const PayrollRow({
    required this.id,
    required this.userName,
    required this.baseSalary,
    required this.commission,
    required this.bonus,
    required this.deductions,
    required this.net,
    required this.status,
    this.absenceDeduction = 0,
    this.absenceKnown = false,
    this.userId,
    this.branchName = '',
    this.salesMonth = 0,
  });

  final int id;
  final String userName;
  final double baseSalary;
  final double commission;
  final double bonus;
  final double deductions;
  final double net;
  final String status; // draft | paid
  final int? userId;
  final String branchName;
  final double salesMonth;

  bool get paid => status == 'paid';

  /// خصم الغياب زي ما السيرفر رجّعه (لو رجّعه).
  final double absenceDeduction;

  /// هل السيرفر رجّع خصم الغياب صريح؟ لو لأ بنعرض «غير متاح» مش رقم محسوب.
  final bool absenceKnown;

  factory PayrollRow.fromJson(Map<String, dynamic> j) => PayrollRow(
        id: _num(j['id']).toInt(),
        userName: _str(j['user_name'] ?? j['name']),
        baseSalary: _num(j['base_salary']),
        commission: _num(j['commission']),
        bonus: _num(j['bonus']),
        deductions: _num(j['deductions']),
        net: _num(j['net']),
        status: _str(j['status']).isEmpty ? 'draft' : _str(j['status']),
        absenceDeduction: _num(j['absence_deduction']),
        absenceKnown: j.containsKey('absence_deduction') && j['absence_deduction'] != null,
        userId: j['user_id'] == null ? null : _num(j['user_id']).toInt(),
        branchName: _str(j['branch_name']),
        salesMonth: _num(j['sales_month']),
      );
}

/// موظف بأساسي وعمولة ومبيعات الشهر.
class HrEmployee {
  const HrEmployee({
    required this.id,
    required this.name,
    required this.role,
    required this.salary,
    required this.commissionPercent,
    this.branchName = '',
    this.salesMonth = 0,
    this.jobTitle = '',
  });

  final int id;
  final String name;
  final String role;
  final double salary;
  final double commissionPercent;
  final String branchName;
  final double salesMonth;
  final String jobTitle;

  factory HrEmployee.fromJson(Map<String, dynamic> j) => HrEmployee(
        id: _num(j['id']).toInt(),
        name: _str(j['name']),
        role: _str(j['role']),
        salary: _num(j['salary']),
        commissionPercent: _num(j['commission_percent']),
        branchName: _str(j['branch_name']),
        salesMonth: _num(j['sales_month']),
        jobTitle: _str(j['job_title']),
      );
}

/// كشف مرتب موظف زي ما السيرفر بيرجّعه.
class PayrollSlip {
  const PayrollSlip({
    required this.id,
    required this.period,
    required this.employeeName,
    this.jobTitle = '',
    this.branchName = '',
    this.baseSalary = 0,
    this.commissionPercent = 0,
    this.commission = 0,
    this.bonus = 0,
    this.deductions = 0,
    this.absenceDeduction = 0,
    this.absenceDays = 0,
    this.absencePerDay = 0,
    this.absenceKnown = false,
    this.net = 0,
    this.status = 'draft',
    this.paidAt = '',
    this.salesTotal = 0,
    this.salesCount = 0,
    this.pharmacyName = '',
    this.pharmacyPhone = '',
    this.pharmacyAddress = '',
  });

  final int id;
  final String period;
  final String employeeName;
  final String jobTitle;
  final String branchName;
  final double baseSalary;
  final double commissionPercent;
  final double commission;
  final double bonus;
  final double deductions;
  final double absenceDeduction;

  /// أيام الغياب غير المدفوع وخصم اليوم — من السيرفر.
  final double absenceDays;
  final double absencePerDay;

  /// هل خصم الغياب رجع من السيرفر صريح؟ لو لأ بنعرض «غير متاح».
  final bool absenceKnown;
  final double net;
  final String status;
  final String paidAt;
  final double salesTotal;
  final int salesCount;
  final String pharmacyName;
  final String pharmacyPhone;
  final String pharmacyAddress;

  bool get paid => status == 'paid';

  /// إجمالي الخصم = خصومات + خصم الغياب.
  double get totalDeductions => deductions + absenceDeduction;

  factory PayrollSlip.fromJson(Map<String, dynamic> j) {
    final employee = j['employee'] is Map ? Map<String, dynamic>.from(j['employee'] as Map) : const <String, dynamic>{};
    final branch = j['branch'] is Map ? Map<String, dynamic>.from(j['branch'] as Map) : const <String, dynamic>{};
    final pharmacy = j['pharmacy'] is Map ? Map<String, dynamic>.from(j['pharmacy'] as Map) : const <String, dynamic>{};
    final base = _num(j['base_salary']);
    final commission = _num(j['commission']);
    final bonus = _num(j['bonus']);
    final deductions = _num(j['deductions']);
    final net = _num(j['net']);
    final explicitAbsence = _num(j['absence_deduction']);
    final absenceKnown = j.containsKey('absence_deduction') && j['absence_deduction'] != null;
    return PayrollSlip(
      id: _num(j['id']).toInt(),
      period: _str(j['period']),
      employeeName: _str(employee['name']),
      jobTitle: _str(employee['job_title']),
      branchName: _str(branch['name']),
      baseSalary: base,
      commissionPercent: _num(j['commission_percent']),
      commission: commission,
      bonus: bonus,
      deductions: deductions,
      absenceDeduction: explicitAbsence,
      absenceDays: _num(j['absence_days']),
      absencePerDay: _num(j['absence_deduction_per_day']),
      absenceKnown: absenceKnown,
      net: net,
      status: _str(j['status']).isEmpty ? 'draft' : _str(j['status']),
      paidAt: _str(j['paid_at']),
      salesTotal: _num(j['sales_total']),
      salesCount: _num(j['sales_count']).toInt(),
      pharmacyName: _str(pharmacy['name']),
      pharmacyPhone: _str(pharmacy['phone']),
      pharmacyAddress: _str(pharmacy['address']),
    );
  }

  static String _numText(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// نص الكشف للمشاركة/الطباعة.
  String toText() {
    String money(double v) => '${v.toStringAsFixed(2)} ج.م';
    final lines = <String>[
      if (pharmacyName.isNotEmpty) pharmacyName,
      'كشف مرتب — $period',
      'الموظف: $employeeName${jobTitle.isEmpty ? '' : ' ($jobTitle)'}',
      if (branchName.isNotEmpty) 'الفرع: $branchName',
      'الأساسي: ${money(baseSalary)}',
      'العمولة (${commissionPercent.toStringAsFixed(0)}%): ${money(commission)}',
      if (salesTotal > 0) 'مبيعاته: ${money(salesTotal)} ($salesCount فاتورة)',
      'مكافأة: ${money(bonus)}',
      'خصومات: ${money(deductions)}',
      if (absenceKnown)
        'غياب: ${_numText(absenceDays)} يوم × ${money(absencePerDay)} = ${money(absenceDeduction)}'
      else
        'خصم غياب: غير متاح',
      'الصافي: ${money(net)}',
      'الحالة: ${paid ? 'مدفوع${paidAt.isEmpty ? '' : ' ($paidAt)'}' : 'مسودة'}',
      if (pharmacyPhone.isNotEmpty) 'هاتف: $pharmacyPhone',
    ];
    return lines.join('\n');
  }
}

/// الرواتب: التوليد والتعديل والصرف على السيرفر (مفيش حساب محلي).
class PayrollRepository {
  PayrollRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  static String monthOf(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}';

  /// بيرجّع (الموظفين، الرواتب) للشهر من /api/hr.
  Future<({List<HrEmployee> employees, List<PayrollRow> payrolls})> month(String period) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/hr?period=$period');
    final employees = ((res['employees'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => HrEmployee.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final payrolls = ((res['payrolls'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => PayrollRow.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return (employees: employees, payrolls: payrolls);
  }

  Future<void> generate(String period) async {
    final client = await _client();
    await client.raw('POST', '/api/payroll/generate', body: {'period': period});
  }

  /// تعديل مكافأة/خصم لصف مرتب (المبالغ النهائية مش الفروق).
  Future<void> adjust(int id, {double? bonus, double? deductions}) async {
    final client = await _client();
    await client.raw('PUT', '/api/payroll/$id', body: {
      if (bonus != null) 'bonus': bonus,
      if (deductions != null) 'deductions': deductions,
    });
  }

  /// كشف مرتب واحد من السيرفر.
  Future<PayrollSlip> slip(int id) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/payroll/$id/slip');
    final payload = res['slip'] is Map ? Map<String, dynamic>.from(res['slip'] as Map) : res;
    return PayrollSlip.fromJson(payload);
  }

  /// صرف المرتب (status=paid) — السيرفر بيسجل paid_at وقيد محاسبي.
  Future<void> pay(int id) async {
    final client = await _client();
    await client.raw('PUT', '/api/payroll/$id', body: {'status': 'paid'});
  }
}
