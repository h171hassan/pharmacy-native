import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'cash_math.dart';
import 'local_db.dart';

import 'api_client.dart';
import 'auto_sync.dart';
import '../app/i18n.dart';

/// وردية (شيفت) في الخزنة.
class Shift {
  const Shift({
    this.id,
    this.serverId,
    this.clientUuid = '',
    this.branchId,
    this.userName = '',
    this.openingCash = 0,
    this.countedCash,
    this.expectedCash,
    this.difference,
    this.status = 'open',
    this.openedAt = '',
    this.closedAt = '',
  });

  final int? id;
  final int? serverId;
  final String clientUuid;
  final int? branchId;
  final String userName;
  final double openingCash;
  final double? countedCash;
  final double? expectedCash;
  final double? difference;
  final String status;
  final String openedAt;
  final String closedAt;

  bool get isOpen => status == 'open';

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'client_uuid': clientUuid,
        'branch_id': branchId,
        'user_name': userName,
        'opening_cash': openingCash,
        'counted_cash': countedCash,
        'expected_cash': expectedCash,
        'difference': difference,
        'status': status,
        'opened_at': openedAt,
        'closed_at': closedAt,
      };

  factory Shift.fromDb(Map<String, Object?> m) => Shift(
        id: m['id'] as int?,
        serverId: (m['server_id'] as num?)?.toInt(),
        clientUuid: (m['client_uuid'] ?? '').toString(),
        branchId: (m['branch_id'] as num?)?.toInt(),
        userName: (m['user_name'] ?? '').toString(),
        openingCash: (m['opening_cash'] as num?)?.toDouble() ?? 0,
        countedCash: (m['counted_cash'] as num?)?.toDouble(),
        expectedCash: (m['expected_cash'] as num?)?.toDouble(),
        difference: (m['difference'] as num?)?.toDouble(),
        status: (m['status'] ?? 'open').toString(),
        openedAt: (m['opened_at'] ?? '').toString(),
        closedAt: (m['closed_at'] ?? '').toString(),
      );
}

/// مصروف.
class Expense {
  const Expense({
    this.id,
    this.serverId,
    required this.category,
    required this.amount,
    this.method = 'cash',
    this.note = '',
    this.createdAt = '',
  });

  final int? id;
  final int? serverId;
  final String category;
  final double amount;
  final String method;
  final String note;
  final String createdAt;

  String get methodLabel {
    switch (method) {
      case 'cash':
        return tr('كاش');
      case 'card':
        return tr('كارت');
      case 'wallet':
        return tr('محفظة');
      default:
        return method;
    }
  }

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'category': category,
        'amount': amount,
        'method': method,
        'note': note,
        'created_at': createdAt,
      };

  factory Expense.fromDb(Map<String, Object?> m) => Expense(
        id: m['id'] as int?,
        serverId: (m['server_id'] as num?)?.toInt(),
        category: (m['category'] ?? '').toString(),
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        method: (m['method'] ?? 'cash').toString(),
        note: (m['note'] ?? '').toString(),
        createdAt: (m['created_at'] ?? '').toString(),
      );
}

/// مستودع الورديات والخزنة والمصروفات — أوفلاين-فرست.
class ShiftRepository {
  ShiftRepository({Database? db, this.api}) : _injected = db;

  final Database? _injected;

  /// عميل الـAPI — بيستخدم لقراءة سجل الورديات من السيرفر (`GET /api/shifts`).
  ApiClient? api;

  /// ورديات كل الأجهزة/الكاشيرين من السيرفر. أي فشل بيرجع exception —
  /// الشاشة بتعرضه كخطأ مع زر إعادة محاولة، مش بتسيبه صامت.
  Future<List<Shift>> remoteHistory({int limit = 50}) async {
    final client = api ?? await ApiClient.fromSettings();
    final res = await client.raw('GET', '/api/shifts');
    final rows = (res['rows'] as List?) ?? const [];
    return rows.whereType<Map>().map((e) {
      final m = e.cast<String, dynamic>();
      double? num_(Object? v) => v == null ? null : (v is num ? v.toDouble() : double.tryParse(v.toString()));
      return Shift(
        userName: (m['user_name'] ?? '').toString(),
        openedAt: (m['opened_at'] ?? '').toString(),
        closedAt: (m['closed_at'] ?? '').toString(),
        expectedCash: num_(m['expected_cash']),
        countedCash: num_(m['counted_cash']),
        difference: num_(m['difference']),
        status: (m['closed_at'] ?? '').toString().isEmpty ? 'open' : 'closed',
        openingCash: num_(m['opening_cash']) ?? 0,
      );
    }).take(limit).toList(growable: false);
  }

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  Future<Shift?> currentShift() async {
    final db = await _db;
    if (db == null) return null;
    final rows = await db.query('shifts', where: "status = 'open'", orderBy: 'opened_at DESC', limit: 1);
    return rows.isEmpty ? null : Shift.fromDb(rows.first);
  }

  Future<List<Shift>> history({int limit = 30}) async {
    final db = await _db;
    if (db == null) return const [];
    final rows = await db.query('shifts', orderBy: 'opened_at DESC', limit: limit);
    return rows.map(Shift.fromDb).toList();
  }

  /// فتح وردية: محليًا + طابور (السيرفر بيقبل opening_cash/branch/client_uuid).
  Future<Shift> openShift({
    required double openingCash,
    int? branchId,
    String userName = '',
  }) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    final existing = await currentShift();
    if (existing != null) throw StateError(tr('فيه وردية مفتوحة بالفعل'));

    final uuid = _uuid();
    final now = DateTime.now().toIso8601String();
    final shift = Shift(
      clientUuid: uuid,
      branchId: branchId,
      userName: userName,
      openingCash: openingCash,
      status: 'open',
      openedAt: now,
    );

    final id = await db.transaction((txn) async {
      final newId = await txn.insert('shifts', shift.toDb());
      await txn.insert('outbox', {
        'entity': 'shift_open',
        'op': 'create',
        'local_id': newId,
        'payload': jsonEncode({
          'opening_cash': openingCash,
          'branch_id': branchId,
          'offline_cashier_email': userName,
          'client_uuid': uuid,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': now,
      });
      return newId;
    });

    final opened = Shift(
      id: id,
      clientUuid: uuid,
      branchId: branchId,
      userName: userName,
      openingCash: openingCash,
      status: 'open',
      openedAt: now,
    );
    AutoSync.instance.kick();
    return opened;
  }

  /// إغلاق وردية بالعد الفعلي — بيحسب المتوقع من مبيعات الكاش ومصروفات الكاش.
  Future<Shift> closeShift({required double countedCash, String userName = ''}) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    final error = CashMath.validateCounted(countedCash);
    if (error != null) throw StateError(error);

    final open = await currentShift();
    if (open == null) throw StateError(tr('مفيش وردية مفتوحة'));

    final cashSales = await cashSalesSince(open.openedAt);
    final cashRefunds = await cashRefundsSince(open.openedAt);
    final cashExpenses = await cashExpensesSince(open.openedAt);
    final expected = CashMath.expectedCash(
      openingCash: open.openingCash,
      cashSales: cashSales,
      cashRefunds: cashRefunds,
      cashExpenses: cashExpenses,
    );
    final difference = CashMath.difference(counted: countedCash, expected: expected);
    final now = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.update(
        'shifts',
        {
          'status': 'closed',
          'counted_cash': countedCash,
          'expected_cash': expected,
          'difference': difference,
          'closed_at': now,
        },
        where: 'id = ?',
        whereArgs: [open.id],
      );
      await txn.insert('outbox', {
        'entity': 'shift_close',
        'op': 'create',
        'local_id': open.id,
        'payload': jsonEncode({
          'counted_cash': countedCash,
          'offline_cashier_email': userName,
          'client_uuid': open.clientUuid,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': now,
      });
    });

    final closed = Shift(
      id: open.id,
      serverId: open.serverId,
      clientUuid: open.clientUuid,
      branchId: open.branchId,
      userName: open.userName,
      openingCash: open.openingCash,
      countedCash: countedCash,
      expectedCash: expected,
      difference: difference,
      status: 'closed',
      openedAt: open.openedAt,
      closedAt: now,
    );
    AutoSync.instance.kick();
    return closed;
  }

  /// مبيعات الكاش من بداية الوردية (من الفواتير المحلية).
  /// مبيعات الكاش من بداية الوردية: الجزء الكاش من كل فاتورة، سواء كانت
  /// كاش بالكامل أو دفع مقسّم — الكارت والمحفظة مش بيخصموا من الدرج.
  Future<double> cashSalesSince(String since) async {
    final db = await _db;
    if (db == null) return 0;
    try {
      final rows = await db.rawQuery(
        'SELECT COALESCE(SUM('
        '  CASE WHEN COALESCE(paid_cash, 0) > 0 THEN paid_cash '
        "       WHEN payment_method = 'cash' THEN total ELSE 0 END), 0) AS s "
        "FROM sales WHERE status = 'completed' AND created_at >= ?",
        [since],
      );
      return (rows.first['s'] as num?)?.toDouble() ?? 0;
    } catch (_) {
      // قاعدة قديمة من غير أعمدة التوزيع — نرجع للطريقة القديمة.
      final rows = await db.rawQuery(
        "SELECT COALESCE(SUM(total),0) AS s FROM sales "
        "WHERE status = 'completed' AND payment_method = 'cash' AND created_at >= ?",
        [since],
      );
      return (rows.first['s'] as num?)?.toDouble() ?? 0;
    }
  }

  /// مرتجعات كاش من بداية الوردية (بتتخصم من الدرج).
  Future<double> cashRefundsSince(String since) async {
    final db = await _db;
    if (db == null) return 0;
    try {
      // الدرج بيتأثر بالمرتجعات الكاش بس — الكارت/المحفظة/الآجل مش بيخرجوا نقدية.
      final rows = await db.rawQuery(
        "SELECT COALESCE(SUM(total),0) AS s FROM returns "
        "WHERE created_at >= ? AND COALESCE(refund_method, 'cash') = 'cash'",
        [since],
      );
      return (rows.first['s'] as num?)?.toDouble() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<double> cashExpensesSince(String since) async {
    final db = await _db;
    if (db == null) return 0;
    final rows = await db.rawQuery(
      "SELECT COALESCE(SUM(amount),0) AS s FROM expenses WHERE method = 'cash' AND created_at >= ?",
      [since],
    );
    return (rows.first['s'] as num?)?.toDouble() ?? 0;
  }

  Future<int> addExpense(Expense expense, {String userName = ''}) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    final error = CashMath.validateExpense(expense.amount);
    if (error != null) throw StateError(error);

    final now = DateTime.now().toIso8601String();
    return db.transaction((txn) async {
      final id = await txn.insert('expenses', {
        ...expense.toDb(),
        'user_name': userName,
        'created_at': now,
      });
      await txn.insert('outbox', {
        'entity': 'expense',
        'op': 'create',
        'local_id': id,
        'payload': jsonEncode({
          'category': expense.category,
          'amount': expense.amount,
          'method': expense.method,
          'note': expense.note,
        }),
        'status': 'pending',
        'attempts': 0,
        'created_at': now,
      });      AutoSync.instance.kick();
      return id;
    });

  }

  Future<List<Expense>> expenses({int limit = 100}) async {
    final db = await _db;
    if (db == null) return const [];
    final rows = await db.query('expenses', orderBy: 'created_at DESC', limit: limit);
    return rows.map(Expense.fromDb).toList();
  }

  Future<double> expensesToday() async {
    final db = await _db;
    if (db == null) return 0;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).toIso8601String();
    final rows = await db.rawQuery(
        'SELECT COALESCE(SUM(amount),0) AS s FROM expenses WHERE created_at >= ?', [start]);
    return (rows.first['s'] as num?)?.toDouble() ?? 0;
  }

  static String _uuid() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}
