import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'api_client.dart';
import 'auto_sync.dart';
import 'local_db.dart';
import '../app/i18n.dart';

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
    this.paidAt = '',
    this.paymentMethod = '',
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

  /// تاريخ الصرف (من السيرفر) وطريقته — بيظهروا في الكارت بعد الصرف.
  final String paidAt;
  final String paymentMethod;

  /// نسخة «مدفوعة» — بتستخدم للصرف اللي لسه ما اتزامنش.
  PayrollRow copyWithPaid() => PayrollRow(
        id: id,
        userName: userName,
        baseSalary: baseSalary,
        commission: commission,
        bonus: bonus,
        deductions: deductions,
        net: net,
        status: 'paid',
        absenceDeduction: absenceDeduction,
        absenceKnown: absenceKnown,
        userId: userId,
        branchName: branchName,
        salesMonth: salesMonth,
        paidAt: paidAt,
        paymentMethod: paymentMethod,
      );

  /// خصم الغياب زي ما السيرفر رجّعه (لو رجّعه).
  final double absenceDeduction;

  /// هل السيرفر رجّع خصم الغياب صريح؟ لو لأ بنعرض «غير متاح» مش رقم محسوب.
  final bool absenceKnown;

  factory PayrollRow.fromJson(Map<String, dynamic> j) => PayrollRow(
        // /api/payroll بيرجّع payroll_id (بيقى null لو الشهر ماتولّدش)،
        // و/api/hr بيرجّع id.
        id: _num(j['payroll_id'] ?? j['id']).toInt(),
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
        paidAt: _str(j['paid_at']),
        paymentMethod: _str(j['payment_method']),
      );
}

/// بند في المرتب: جزاء، مكافأة، عمولة، سلفة، أو خصم.
class SalaryItem {
  const SalaryItem({
    required this.id,
    required this.userId,
    required this.period,
    required this.kind,
    required this.label,
    required this.amount,
    this.note = '',
    this.createdAt = '',
    this.pending = false,
  });

  final int id; // معرّف السيرفر (0 لو لسه ما اتزامنش)
  final int userId;
  final String period;
  final String kind;
  final String label;
  final double amount;
  final String note;
  final String createdAt;
  final bool pending;

  bool get isAddition => amount > 0;

  String get kindLabel => switch (kind) {
        'penalty' => tr('جزاء'),
        'bonus' => tr('مكافأة'),
        'commission' => tr('عمولة'),
        'advance' => tr('سلفة'),
        'deduction' => tr('خصم'),
        _ => kind,
      };

  factory SalaryItem.fromJson(Map<String, dynamic> j) => SalaryItem(
        id: _num(j['id']).toInt(),
        userId: _num(j['user_id']).toInt(),
        period: _str(j['period']),
        kind: _str(j['kind']),
        label: _str(j['label']),
        amount: _num(j['amount']),
        note: _str(j['note']),
        createdAt: _str(j['created_at']),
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
    this.items = const [],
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

  /// بنود المرتب (جزاء/مكافأة/عمولة/سلفة) زي ما السيرفر رجّعها في الكشف.
  final List<SalaryItem> items;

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
      items: ((j['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => SalaryItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      pharmacyName: _str(pharmacy['name']),
      pharmacyPhone: _str(pharmacy['phone']),
      pharmacyAddress: _str(pharmacy['address']),
    );
  }

  static String _numText(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// نص الكشف للمشاركة/الطباعة.
  String toText() {
    String money(double v) => trf('{amount} ج.م', {'amount': v.toStringAsFixed(2)});
    final lines = <String>[
      if (pharmacyName.isNotEmpty) pharmacyName,
      trf('كشف مرتب · {period}', {'period': period}),
      trf('الموظف: {name}{title}', {
        'name': employeeName,
        'title': jobTitle.isEmpty ? '' : ' ($jobTitle)',
      }),
      if (branchName.isNotEmpty) trf('الفرع: {branch}', {'branch': branchName}),
      trf('الأساسي: {amount}', {'amount': money(baseSalary)}),
      trf('العمولة ({percent}%): {amount}', {
        'percent': commissionPercent.toStringAsFixed(0),
        'amount': money(commission),
      }),
      if (salesTotal > 0)
        trf('مبيعاته: {amount} ({count} فاتورة)',
            {'amount': money(salesTotal), 'count': salesCount}),
      trf('مكافأة: {amount}', {'amount': money(bonus)}),
      trf('خصومات: {amount}', {'amount': money(deductions)}),
      if (absenceKnown)
        trf('غياب: {days} يوم × {perDay} = {total}', {
          'days': _numText(absenceDays),
          'perDay': money(absencePerDay),
          'total': money(absenceDeduction),
        })
      else
        tr('خصم غياب: غير متاح'),
      trf('الصافي: {amount}', {'amount': money(net)}),
      trf('الحالة: {state}', {
        'state': paid
            ? trf('مدفوع{at}', {'at': paidAt.isEmpty ? '' : ' ($paidAt)'})
            : tr('مسودة'),
      }),
      if (pharmacyPhone.isNotEmpty) trf('هاتف: {phone}', {'phone': pharmacyPhone}),
    ];
    return lines.join('\n');
  }
}

/// الرواتب: التوليد والتعديل والصرف على السيرفر (مفيش حساب محلي).
class PayrollRepository {
  PayrollRepository({this.api, this.db});

  ApiClient? api;

  /// قاعدة بيانات محلية جاهزة (في الاختبارات).
  Database? db;

  Future<Database?> _database() async => db ?? await LocalDb.instance();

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
    try {
      final res = await client.raw('GET', '/api/hr?period=$period');
      final employees = ((res['employees'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => HrEmployee.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final payrolls = ((res['payrolls'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => PayrollRow.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      await _cachePayrolls(period, payrolls);
      return (employees: employees, payrolls: payrolls);
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      // أوفلاين: بنعرض آخر مرتبات معروفة للشهر ده.
      final cached = await _cachedPayrolls(period);
      if (cached.isEmpty) rethrow;
      return (employees: const <HrEmployee>[], payrolls: cached);
    }
  }

  Future<void> _cachePayrolls(String period, List<PayrollRow> rows) async {
    final db = await _database();
    if (db == null) return;
    await db.transaction((txn) async {
      for (final r in rows) {
        final existing = await txn.query('payroll_rows',
            where: 'server_id = ?', whereArgs: [r.id], limit: 1);
        final values = <String, Object?>{
          'server_id': r.id,
          'user_id': r.userId,
          'user_name': r.userName,
          'period': period,
          'base': r.baseSalary,
          'commission': r.commission,
          'bonus': r.bonus,
          'deduction': r.deductions,
          'absence_deduction': r.absenceDeduction,
          'net': r.net,
          'paid': r.paid ? 1 : 0,
          'paid_at': r.paidAt,
          'payment_method': r.paymentMethod,
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (existing.isEmpty) {
          await txn.insert('payroll_rows', {...values, 'status': 'synced'});
        } else if ((existing.first['status'] ?? 'synced') == 'synced') {
          await txn.update('payroll_rows', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        }
      }
    });
  }

  Future<List<PayrollRow>> _cachedPayrolls(String period) async {
    final db = await _database();
    if (db == null) return const [];
    final rows = await db.query('payroll_rows', where: 'period = ?', whereArgs: [period], orderBy: 'user_name');
    return rows
        .map((r) => PayrollRow(
              id: ((r['server_id'] as num?)?.toInt()) ?? 0,
              userName: (r['user_name'] ?? '').toString(),
              baseSalary: _num(r['base']),
              commission: _num(r['commission']),
              bonus: _num(r['bonus']),
              deductions: _num(r['deduction']),
              net: _num(r['net']),
              status: ((r['paid'] as num?)?.toInt() ?? 0) == 1 ? 'paid' : 'draft',
              absenceDeduction: _num(r['absence_deduction']),
              absenceKnown: true,
              userId: (r['user_id'] as num?)?.toInt(),
              paidAt: (r['paid_at'] ?? '').toString(),
              paymentMethod: (r['payment_method'] ?? '').toString(),
            ))
        .toList();
  }

  /// توليد مرتبات الشهر — ده حساب على السيرفر، فمحتاج نت.
  Future<void> generate(String period) async {
    final client = await _client();
    await client.raw('POST', '/api/payroll/generate', body: {'period': period});
  }

  /// مرتبات الشهر من /api/payroll (كل الموظفين المفعّلين، ولو الشهر ماتولّدش
  /// بيرجع صف لكل موظف بـ payroll_id = null).
  Future<List<PayrollRow>> payrolls(String period) async {
    final client = await _client();
    try {
      final res = await client.raw('GET', '/api/payroll?period=$period');
      final rows = ((res['rows'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      var parsed = rows.map(PayrollRow.fromJson).toList();
      // صرف لسه ما اتزامنش (أوفلاين): بنعرضه مدفوع بدل ما يرجع مسودة.
      final db = await _database();
      if (db != null) {
        final pending = await db.query('payroll_rows',
            where: "period = ? AND paid = 1 AND status = 'pending'", whereArgs: [period]);
        if (pending.isNotEmpty) {
          final byId = {
            for (final r in pending) ((r['server_id'] as num?)?.toInt() ?? 0): r,
          };
          parsed = [
            for (final row in parsed)
              if (byId.containsKey(row.id) && !row.paid)
                row.copyWithPaid()
              else
                row,
          ];
        }
      }
      await _cachePayrolls(period, parsed.where((r) => r.id > 0).toList());
      return parsed;
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      return _cachedPayrolls(period);
    }
  }

  /// بنود المرتب: محليًا دايمًا، وبتتحدّث من السيرفر لو الشبكة موجودة.
  Future<List<SalaryItem>> items(int userId, String period, {bool refresh = true}) async {
    final database = await _database();
    if (refresh && database != null) {
      try {
        final client = await _client();
        final res = await client.raw('GET', '/api/salary-items?user_id=$userId&period=$period');
        final rows = ((res['rows'] as List?) ?? const []).whereType<Map>().toList();
        await database.transaction((txn) async {
          for (final raw in rows) {
            final json = Map<String, dynamic>.from(raw);
            final serverId = _num(json['id']).toInt();
            if (serverId == 0) continue;
            final existing = await txn.query('salary_items',
                where: 'server_id = ?', whereArgs: [serverId], limit: 1);
            final values = <String, Object?>{
              'server_id': serverId,
              'user_id': _num(json['user_id']).toInt(),
              'period': _str(json['period']),
              'kind': _str(json['kind']),
              'label': _str(json['label']),
              'amount': _num(json['amount']),
              'note': _str(json['note']),
              'created_at': _str(json['created_at']),
              'sync_status': 'synced',
            };
            if (existing.isEmpty) {
              await txn.insert('salary_items', values);
            } else if (_str(existing.first['sync_status']) != 'pending') {
              await txn.update('salary_items', values, where: 'id = ?', whereArgs: [existing.first['id']]);
            }
          }
        });
      } catch (_) {
        // أوفلاين: بنعرض اللي محفوظ.
      }
    }
    if (database == null) return const [];
    final rows = await database.query('salary_items',
        where: 'user_id = ? AND period = ? AND sync_status <> ?',
        whereArgs: [userId, period, 'deleted'],
        orderBy: 'created_at DESC');
    return rows
        .map((r) => SalaryItem(
              id: (r['server_id'] as num?)?.toInt() ?? 0,
              userId: (r['user_id'] as num?)?.toInt() ?? 0,
              period: _str(r['period']),
              kind: _str(r['kind']),
              label: _str(r['label']),
              amount: _num(r['amount']),
              note: _str(r['note']),
              createdAt: _str(r['created_at']),
              pending: _str(r['sync_status']) == 'pending',
            ))
        .toList();
  }

  /// إضافة بند: بيتسجل محليًا وبيتبعت في الطابور.
  Future<void> addItem({
    required int userId,
    required String period,
    required String kind,
    required String label,
    required double amount,
    String note = '',
    String userName = '',
  }) async {
    final database = await _database();
    final signed = (kind == 'penalty' || kind == 'deduction' || kind == 'advance') ? -amount.abs() : amount.abs();
    final payload = {
      'user_id': userId,
      'period': period,
      'kind': kind,
      'label': label,
      'amount': amount.abs(),
      'note': note,
    };
    if (database == null) {
      final client = await _client();
      await client.raw('POST', '/api/salary-items', body: payload);
      return;
    }
    final localId = await database.insert('salary_items', {
      'user_id': userId,
      'user_name': userName,
      'period': period,
      'kind': kind,
      'label': label,
      'amount': signed,
      'note': note,
      'created_at': DateTime.now().toIso8601String(),
      'sync_status': 'pending',
    });
    await database.insert('outbox', {
      'entity': 'salary_item_create',
      'op': 'create',
      'local_id': localId,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    AutoSync.instance.kick();
  }

  /// مسح بند — محليًا وفي الطابور.
  Future<void> removeItem(int serverId, {int localId = 0}) async {
    final database = await _database();
    if (database == null) {
      final client = await _client();
      await client.raw('DELETE', '/api/salary-items/$serverId');
      return;
    }
    var target = localId;
    if (target == 0 && serverId > 0) {
      final rows = await database.query('salary_items', where: 'server_id = ?', whereArgs: [serverId], limit: 1);
      target = rows.isEmpty ? 0 : (rows.first['id'] as num).toInt();
    }
    if (target == 0) {
      // مفيش صف محلي مطابق — بنسجل حجر tombstone عشان المسح يتم في الطابور.
      target = await database.insert('salary_items', {
        'server_id': serverId,
        'period': '',
        'kind': '',
        'label': '',
        'amount': 0,
        'created_at': DateTime.now().toIso8601String(),
        'sync_status': 'deleted',
      });
    }
    await database.update('salary_items', {'sync_status': 'deleted'}, where: 'id = ?', whereArgs: [target]);
    await database.insert('outbox', {
      'entity': 'salary_item_delete',
      'op': 'delete',
      'local_id': target,
      'payload': jsonEncode({'server_id': serverId}),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
    AutoSync.instance.kick();
  }

  /// تعديل مكافأة/خصم لصف مرتب (المبالغ النهائية مش الفروق).
  Future<void> adjust(int id, {double? bonus, double? deductions}) async {
    final payload = <String, Object?>{
      if (bonus != null) 'bonus': bonus,
      if (deductions != null) 'deductions': deductions,
      'server_id': id,
    };
    final db = await LocalDb.instance();
    final rows = db == null
        ? const <Map<String, Object?>>[]
        : await db.query('payroll_rows', where: 'server_id = ?', whereArgs: [id], limit: 1);
    if (db == null || rows.isEmpty) {
      final client = await _client();
      await client.raw('PUT', '/api/payroll/$id', body: payload..remove('server_id'));
      return;
    }
    final row = rows.first;
    final newBonus = bonus ?? _num(row['bonus']);
    final newDed = deductions ?? _num(row['deduction']);
    final net = _num(row['base']) +
        _num(row['commission']) +
        newBonus -
        newDed -
        _num(row['absence_deduction']);
    await db.update(
      'payroll_rows',
      {
        'bonus': newBonus,
        'deduction': newDed,
        'net': net,
        'status': 'pending',
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    await _enqueue(db, 'payroll_adjust', (row['id'] as num).toInt(), payload);
    AutoSync.instance.kick();
  }

  /// كشف مرتب واحد من السيرفر.
  Future<PayrollSlip> slip(int id) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/payroll/$id/slip');
    final payload = res['slip'] is Map ? Map<String, dynamic>.from(res['slip'] as Map) : res;
    return PayrollSlip.fromJson(payload);
  }

  /// صرف المرتب (status=paid) — السيرفر بيسجل paid_at وقيد محاسبي.
  ///
  /// بيرفع للسيرفر فورًا (مش بيسيب الحالة محلية)، وبعد الرد بيثبت
  /// `paid=1` + `paid_at` + طريقة الدفع محليًا. لو النت قطع بيسجل العملية
  /// في الطابور عشان تترفع لما يرجع، والحالة تفضل «مدفوع (مستني مزامنة)».
  Future<bool> pay(int id, {String method = 'cash'}) async {
    final db = await _database();
    Map<String, dynamic>? response;
    var pushed = false;
    try {
      final client = await _client();
      // العقد: POST /api/payroll/:id/pay {payment_method: cash|bank|wallet}
      response = await client.raw('POST', '/api/payroll/$id/pay',
          body: {'payment_method': _payMethod(method)});
      pushed = true;
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
    }
    // الرد فيه `payroll` بالحالة الجديدة، أو حقول مباشرة، أو already_paid.
    final payroll = (response?['payroll'] as Map?)?.cast<String, dynamic>();
    final paidAt = (payroll?['paid_at'] ?? response?['paid_at'] ?? '').toString();
    final serverMethod = (payroll?['payment_method'] ?? response?['payment_method'] ?? '').toString();
    final stamp = paidAt.isNotEmpty ? paidAt : DateTime.now().toIso8601String();
    if (db != null) {
      final rows = await db.query('payroll_rows', where: 'server_id = ?', whereArgs: [id], limit: 1);
      if (rows.isNotEmpty) {
        await db.update(
          'payroll_rows',
          {
            'paid': 1,
            'status': pushed ? 'synced' : 'pending',
            'paid_at': stamp,
            'payment_method': serverMethod.isNotEmpty ? serverMethod : method,
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [rows.first['id']],
        );
      }
      if (!pushed) {
        await _enqueue(db, 'payroll_pay', rows.isEmpty ? id : (rows.first['id'] as num).toInt(),
            {'server_id': id, 'status': 'paid', 'payment_method': method});
        AutoSync.instance.kick();
      }
    }
    return pushed;
  }

  /// طرق الدفع على السيرفر: cash|bank|wallet.
  static String _payMethod(String method) => switch (method) {
        'transfer' || 'bank' => 'bank',
        'wallet' => 'wallet',
        _ => 'cash',
      };

  static Future<void> _enqueue(
      DatabaseExecutor txn, String entity, int localId, Map<String, Object?> payload) async {
    await txn.insert('outbox', {
      'entity': entity,
      'op': 'update',
      'local_id': localId,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }
}
