import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

ApiClient _client(MockClient mock) => ApiClient(
      baseUrl: 'https://example.test',
      deviceId: 'test-desk-1',
      tenantSlug: 'test-pharmacy',
      httpClient: mock,
    )..sessionCookie = 'x';

const _bundleJson = {
  'ok': true,
  'settings': {
    'pharmacy_name': 'Test: صيدلية اختبار',
    'tax_rate': '0',
    'tax_included': 0,
    'cashier_pin_enabled': 1,
    'receipt_footer': 'شكرًا لزيارتكم',
    'max_discount_percent_cashier': '5',
  },
  'users': [
    {
      'id': 1006,
      'name': 'Test',
      'email': 'test@gmail.com',
      'role': 'owner',
      'active': 1,
      'has_pin': 0,
      'branch_id': 1003,
      'branch_name': 'الفرع الرئيسي',
      'salary': '0',
      'commission_percent': '0',
    },
    {
      'id': 1007,
      'name': 'مستخدم تطوير',
      'email': 'dev@test-pharmacy.com',
      'role': 'manager',
      'active': 1,
      'has_pin': 1,
    },
  ],
  'branches': [
    {'id': 1003, 'name': 'الفرع الرئيسي'},
    {'id': 1004, 'name': 'فرع اختبار التطبيق'},
  ],
  'warehouses': [
    {'id': 1, 'name': 'المخزن الرئيسي', 'branch_name': 'الفرع الرئيسي', 'active': 1},
  ],
};

void main() {
  group('قراءة الإعدادات', () {
    test('القيم النصية والرقمية والبولية بتتقري صح', () {
      final b = SettingsBundle.fromJson(Map<String, dynamic>.from(_bundleJson));
      expect(b.text('pharmacy_name'), 'Test: صيدلية اختبار');
      expect(b.number('max_discount_percent_cashier'), 5);
      expect(b.flag('cashier_pin_enabled'), isTrue);
      expect(b.flag('tax_included'), isFalse);
      expect(b.users.length, 2);
      expect(b.users[1].role, 'manager');
      expect(b.users[1].hasPin, isTrue);
      expect(b.branches.last.name, 'فرع اختبار التطبيق');
      expect(b.warehouses.single.name, 'المخزن الرئيسي');
    });

    test('صلاحيات الأدوار', () {
      expect(canManageSettings('owner'), isTrue);
      expect(canManageSettings('manager'), isTrue);
      expect(canManageSettings('pharmacist'), isFalse);
      expect(canManageSettings('cashier'), isFalse);
      expect(roleLabel('pharmacist'), 'صيدلي');
      expect(roleLabel('weird'), 'weird');
    });
  });

  group('مستودع الإعدادات', () {
    sqfliteFfiInit();
    late Database db;
    setUp(() async {
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
    });
    tearDown(() async => db.close());

    test('بيحفظ نسخة محلية وبيرجّعها لما النت يقطع', () async {
      final repo = SettingsRepository(db: db, api: _client(MockClient((req) async {
        expect(req.url.path, '/api/settings');
        return http.Response(jsonEncode(_bundleJson), 200, headers: {'content-type': 'application/json'});
      })));
      final fresh = await repo.fetch();
      expect(fresh.text('receipt_footer'), 'شكرًا لزيارتكم');

      final cached = await repo.cached();
      expect(cached, isNotNull);
      expect(cached!.users.length, 2);
      expect(cached.text('pharmacy_name'), 'Test: صيدلية اختبار');
    });

    test('الحفظ بيبعت التغييرات بس', () async {
      Map<String, dynamic>? sent;
      final repo = SettingsRepository(db: db, api: _client(MockClient((req) async {
        if (req.method == 'POST' && req.url.path == '/api/settings') {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'ok': true, 'changed': sent!.length}), 200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode(_bundleJson), 200, headers: {'content-type': 'application/json'});
      })));
      final changed = await repo.save({'receipt_footer': 'تذييل جديد', 'tax_rate': '14'});
      expect(changed, 2);
      expect(sent, {'receipt_footer': 'تذييل جديد', 'tax_rate': '14'});
      expect(await repo.save(const {}), 0);
    });

    test('إضافة وتعديل عضو فريق بيبعتوا للمسارات الصح', () async {
      final calls = <String>[];
      final repo = SettingsRepository(db: db, api: _client(MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (req.method == 'GET' && req.url.path == '/api/users') {
          return http.Response(jsonEncode({'ok': true, 'rows': _bundleJson['users']}), 200,
              headers: {'content-type': 'application/json'});
        }
        return http.Response(jsonEncode({'ok': true}), 200, headers: {'content-type': 'application/json'});
      })));
      final users = await repo.users();
      expect(users.length, 2);
      await repo.createUser({'name': 'كاشير جديد', 'email': 'c@test.com', 'role': 'cashier', 'password': '1234567890'});
      await repo.updateUser(1007, {'name': 'مستخدم تطوير', 'active': 0});
      expect(calls, contains('POST /api/users'));
      expect(calls, contains('PUT /api/users/1007'));
    });
  });
}
