import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'local_db.dart';
import 'party_models.dart';

import 'auto_sync.dart';
import '../app/i18n.dart';

/// مستودع الموردين والعملاء — كل كتابة محلية + سطر في طابور المزامنة.
class PartyRepository {
  PartyRepository({Database? db}) : _injected = db;

  final Database? _injected;

  Future<Database?> get _db async => _injected ?? await LocalDb.instance();

  Future<List<Customer>> customers({String query = ''}) async {
    final db = await _db;
    if (db == null) return const [];
    final where = <String>['active = 1'];
    final args = <Object?>[];
    if (query.trim().isNotEmpty) {
      where.add('(name LIKE ? OR phone LIKE ?)');
      args.addAll(['%${query.trim()}%', '%${query.trim()}%']);
    }
    final rows = await db.query('customers', where: where.join(' AND '), whereArgs: args, orderBy: 'name COLLATE NOCASE');
    return rows.map(Customer.fromDb).toList();
  }

  /// عميل واحد بمعرّفه المحلي (بعد الإضافة مثلًا).
  Future<Customer?> customerById(int id) async {
    final db = await _db;
    if (db == null) return null;
    final rows = await db.query('customers', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Customer.fromDb(rows.first);
  }

  Future<List<Supplier>> suppliers({String query = ''}) async {
    final db = await _db;
    if (db == null) return const [];
    final where = <String>['active = 1'];
    final args = <Object?>[];
    if (query.trim().isNotEmpty) {
      where.add('(name LIKE ? OR phone LIKE ?)');
      args.addAll(['%${query.trim()}%', '%${query.trim()}%']);
    }
    final rows = await db.query('suppliers', where: where.join(' AND '), whereArgs: args, orderBy: 'name COLLATE NOCASE');
    return rows.map(Supplier.fromDb).toList();
  }

  Future<int> saveCustomer(Customer customer) async {
    final db = await _db;
    if (db == null) return -1;
    return db.transaction((txn) async {
      final isNew = customer.id == null;
      final id = isNew
          ? await txn.insert('customers', customer.toDb())
          : customer.id!;
      if (!isNew) {
        await txn.update('customers', customer.toDb(), where: 'id = ?', whereArgs: [id]);
      }
      await _enqueue(txn, 'customer', isNew ? 'create' : 'update', id,
          {...customer.copyWith(id: id).toApi(), 'local_id': id});      AutoSync.instance.kick();
      return id;
    });

  }

  Future<int> saveSupplier(Supplier supplier) async {
    final db = await _db;
    if (db == null) return -1;
    return db.transaction((txn) async {
      final isNew = supplier.id == null;
      final id = isNew
          ? await txn.insert('suppliers', supplier.toDb())
          : supplier.id!;
      if (!isNew) {
        await txn.update('suppliers', supplier.toDb(), where: 'id = ?', whereArgs: [id]);
      }
      await _enqueue(txn, 'supplier', isNew ? 'create' : 'update', id,
          {...supplier.copyWith(id: id).toApi(), 'local_id': id});      AutoSync.instance.kick();
      return id;
    });

  }

  /// تحصيل من عميل: بيقلل الرصيد محليًا + سطر مزامنة.
  Future<double> payCustomer(int customerId, double amount) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    final error = CreditMath.validatePayment(amount);
    if (error != null) throw StateError(error);

    return db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [customerId], limit: 1);
      if (rows.isEmpty) throw StateError(tr('العميل مش موجود'));
      final customer = Customer.fromDb(rows.first);
      final newBalance = CreditMath.balanceAfterPayment(customer.balance, amount);
      await txn.update('customers', {'balance': newBalance}, where: 'id = ?', whereArgs: [customerId]);
      await _enqueue(txn, 'customer_payment', 'create', customerId, {
        'customer_id': customer.serverId,
        'amount': amount,
        'local_customer_id': customerId,
      });
      return newBalance;
    });
  }

  /// سداد لمورد.
  Future<double> paySupplier(int supplierId, double amount) async {
    final db = await _db;
    if (db == null) throw StateError(tr('قاعدة البيانات مش متاحة'));
    final error = CreditMath.validatePayment(amount);
    if (error != null) throw StateError(error);

    return db.transaction((txn) async {
      final rows = await txn.query('suppliers', where: 'id = ?', whereArgs: [supplierId], limit: 1);
      if (rows.isEmpty) throw StateError(tr('المورد مش موجود'));
      final supplier = Supplier.fromDb(rows.first);
      final newBalance = CreditMath.supplierAfterPayment(supplier.balance, amount);
      await txn.update('suppliers', {'balance': newBalance}, where: 'id = ?', whereArgs: [supplierId]);
      await _enqueue(txn, 'supplier_payment', 'create', supplierId, {
        'supplier_id': supplier.serverId,
        'amount': amount,
        'local_supplier_id': supplierId,
      });
      return newBalance;
    });
  }

  /// إجمالي الآجل (اللي على العملاء) والمستحق للموردين.
  Future<({double receivable, double payable})> totals() async {
    final db = await _db;
    if (db == null) return (receivable: 0.0, payable: 0.0);
    final c = await db.rawQuery('SELECT COALESCE(SUM(balance),0) AS s FROM customers WHERE active = 1');
    final s = await db.rawQuery('SELECT COALESCE(SUM(balance),0) AS s FROM suppliers WHERE active = 1');
    return (
      receivable: (c.first['s'] as num?)?.toDouble() ?? 0,
      payable: (s.first['s'] as num?)?.toDouble() ?? 0,
    );
  }

  static Future<void> _enqueue(
    DatabaseExecutor txn,
    String entity,
    String op,
    int localId,
    Map<String, Object?> payload,
  ) async {
    await txn.insert('outbox', {
      'entity': entity,
      'op': op,
      'local_id': localId,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'attempts': 0,
      'created_at': DateTime.now().toIso8601String(),
    });
  }
}
