import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/payroll_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// صرف المرتب لازم يغيّر الحالة لمدفوع في نفس الشاشة (من السيرفر).
void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    await db.insert('payroll_rows', {
      'server_id': 5,
      'user_id': 9,
      'user_name': 'مستخدم تطوير',
      'period': '2026-12',
      'base': 8000,
      'net': 7600,
      'paid': 0,
      'status': 'synced',
    });
  });

  tearDown(() async => db.close());

  ApiClient client(MockClient mock) =>
      ApiClient(baseUrl: 'https://example.test', deviceId: 'dev', httpClient: mock);

  test('صرف ناجح → PUT للسيرفر والحالة مدفوع مع تاريخ الصرف', () async {
    final calls = <String>[];
    final mock = MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      if (req.method == 'POST' && req.url.path == '/api/payroll/5/pay') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['payment_method'], 'cash');
        return http.Response(
            jsonEncode({
              'ok': true,
              'status': 'paid',
              'payroll': {
                'id': 5,
                'status': 'paid',
                'paid_at': '2026-12-23T01:50:00Z',
                'payment_method': 'cash',
              },
            }),
            200,
            headers: {'content-type': 'application/json'});
      }
      return http.Response(
          jsonEncode({
            'ok': true,
            'rows': [
              {
                'payroll_id': 5,
                'user_name': 'مستخدم تطوير',
                'base': 8000,
                'net': 7600,
                'status': 'paid',
                'paid_at': '2026-12-23T01:50:00Z',
                'payment_method': 'cash',
              }
            ],
          }),
          200,
          headers: {'content-type': 'application/json'});
    });
    final repo = PayrollRepository(db: db, api: client(mock));

    final pushed = await repo.pay(5);
    expect(pushed, isTrue);
    expect(calls.first, 'POST /api/payroll/5/pay');

    final rows = await repo.payrolls('2026-12');
    expect(rows.first.paid, isTrue);
    expect(rows.first.status, 'paid');
    expect(rows.first.paidAt.isNotEmpty, isTrue);

    // والسجل المحلي كمان اتحدّث (عشان الشاشة تفتح مدفوعة بعد كده).
    final local = (await db.query('payroll_rows', where: 'server_id = ?', whereArgs: [5])).first;
    expect(local['paid'], 1);
    expect(local['status'], 'synced');
  });

  test('أوفلاين: الحالة مدفوعة محليًا والصف في الطابور', () async {
    final mock = MockClient((req) async => throw http.ClientException('offline'));
    final repo = PayrollRepository(db: db, api: client(mock));

    final pushed = await repo.pay(5, method: 'transfer');
    // طرق السيرفر: cash|bank|wallet — «تحويل» = bank.
    expect(pushed, isFalse);

    final local = (await db.query('payroll_rows', where: 'server_id = ?', whereArgs: [5])).first;
    expect(local['paid'], 1);
    expect(local['status'], 'pending');
    expect(local['payment_method'], 'transfer');
    final outbox = await db.query('outbox', where: "entity = 'payroll_pay'");
    expect(outbox.length, 1);
  });

  test('السيرفر لسه بيقول مسودة لكن الصرف متسجل محليًا → بيتعرض مدفوع', () async {
    await db.update('payroll_rows', {'paid': 1, 'status': 'pending'},
        where: 'server_id = ?', whereArgs: [5]);
    final mock = MockClient((req) async => http.Response(
        jsonEncode({
          'ok': true,
          'rows': [
            {'payroll_id': 5, 'user_name': 'مستخدم تطوير', 'base': 8000, 'net': 7600, 'status': 'draft'}
          ],
        }),
        200,
        headers: {'content-type': 'application/json'}));
    final rows = await PayrollRepository(db: db, api: client(mock)).payrolls('2026-12');
    expect(rows.first.paid, isTrue, reason: 'الصرف المحلي مش بيتلغي بعرض السيرفر القديم');
  });
}
