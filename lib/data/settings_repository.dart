import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'auto_sync.dart';
import 'local_db.dart';
import '../app/i18n.dart';

String _str(dynamic v) => v == null ? '' : v.toString();
double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

/// عضو فريق (مستخدم على النظام).
class TeamMember {
  const TeamMember({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.phone = '',
    this.branchId,
    this.branchName = '',
    this.jobTitle = '',
    this.salary = 0,
    this.commissionPercent = 0,
    this.hireDate = '',
    this.active = true,
    this.hasPin = false,
  });

  final int id;
  final String name;
  final String email;
  final String role;
  final String phone;
  final int? branchId;
  final String branchName;
  final String jobTitle;
  final double salary;
  final double commissionPercent;
  final String hireDate;
  final bool active;
  final bool hasPin;

  factory TeamMember.fromJson(Map<String, dynamic> j) => TeamMember(
        id: _num(j['id']).toInt(),
        name: _str(j['name']),
        email: _str(j['email']),
        role: _str(j['role']).isEmpty ? 'cashier' : _str(j['role']),
        phone: _str(j['phone']),
        branchId: j['branch_id'] == null ? null : _num(j['branch_id']).toInt(),
        branchName: _str(j['branch_name']),
        jobTitle: _str(j['job_title']),
        salary: _num(j['salary']),
        commissionPercent: _num(j['commission_percent']),
        hireDate: _str(j['hire_date']),
        active: _num(j['active']) != 0,
        hasPin: _num(j['has_pin']) != 0,
      );
}

class BranchRef {
  const BranchRef({required this.id, required this.name});
  final int id;
  final String name;
}

/// كل إعدادات الصيدلية + الفريق + الفروع والمخازن.
class SettingsBundle {
  const SettingsBundle({
    required this.settings,
    required this.users,
    required this.branches,
    required this.warehouses,
    this.fetchedAt,
  });

  final Map<String, dynamic> settings;
  final List<TeamMember> users;
  final List<BranchRef> branches;
  final List<({int id, String name, String branchName, bool active})> warehouses;
  final DateTime? fetchedAt;

  String text(String key) => _str(settings[key]);
  double number(String key) => _num(settings[key]);
  bool flag(String key) => _num(settings[key]) != 0;

  factory SettingsBundle.fromJson(Map<String, dynamic> j, {DateTime? fetchedAt}) {
    final rawSettings = j['settings'];
    final settings = <String, dynamic>{};
    if (rawSettings is Map) {
      rawSettings.forEach((k, v) => settings[k.toString()] = v);
    }
    final users = ((j['users'] as List?) ?? const [])
        .whereType<Map>()
        .map((u) => TeamMember.fromJson(Map<String, dynamic>.from(u)))
        .toList();
    final branches = ((j['branches'] as List?) ?? const [])
        .whereType<Map>()
        .map((b) => BranchRef(id: _num(b['id']).toInt(), name: _str(b['name'])))
        .toList();
    final warehouses = ((j['warehouses'] as List?) ?? const [])
        .whereType<Map>()
        .map((w) => (
              id: _num(w['id']).toInt(),
              name: _str(w['name']),
              branchName: _str(w['branch_name']),
              active: _num(w['active']) != 0,
            ))
        .toList();
    return SettingsBundle(
      settings: settings,
      users: users,
      branches: branches,
      warehouses: warehouses,
      fetchedAt: fetchedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'settings': settings,
        'users': [
          for (final u in users)
            {
              'id': u.id,
              'name': u.name,
              'email': u.email,
              'role': u.role,
              'phone': u.phone,
              'branch_id': u.branchId,
              'branch_name': u.branchName,
              'job_title': u.jobTitle,
              'salary': u.salary,
              'commission_percent': u.commissionPercent,
              'hire_date': u.hireDate,
              'active': u.active ? 1 : 0,
              'has_pin': u.hasPin ? 1 : 0,
            },
        ],
        'branches': [
          for (final b in branches) {'id': b.id, 'name': b.name},
        ],
        'warehouses': [
          for (final w in warehouses)
            {'id': w.id, 'name': w.name, 'branch_name': w.branchName, 'active': w.active ? 1 : 0},
        ],
      };
}

/// أدوار النظام زي ما السيرفر بيعرّفها.
Map<String, String> get kRoles => {
      'owner': tr('مالك'),
      'manager': tr('مدير'),
      'pharmacist': tr('صيدلي'),
      'cashier': tr('كاشير'),
    };

String roleLabel(String role) => kRoles[role] ?? role;

/// صلاحيات الأدوار: من يفتح الإعدادات والفريق، ورتبة كل دور.
const Map<String, int> kRoleRank = {'cashier': 1, 'pharmacist': 2, 'manager': 3, 'owner': 4};

bool canManageSettings(String role) => (kRoleRank[role] ?? 1) >= 3;

/// هل الدور ده بيساوي أو يعدّي الدور المطلوب؟ (افتراضي: مفيش قيد)
bool roleAtLeast(String role, String minRole) {
  final need = kRoleRank[minRole];
  if (need == null) return true;
  return (kRoleRank[role] ?? 1) >= need;
}

class SettingsRepository {
  SettingsRepository({this.db, this.api});

  Database? db;
  ApiClient? api;

  Future<Database> _database() async {
    final existing = db ?? await LocalDb.instance();
    if (existing == null) throw StateError(tr('قاعدة البيانات المحلية مش متاحة'));
    db = existing;
    return existing;
  }

  /// قاعدة البيانات لو متاحة — الشاشات بتشتغل من غيرها في الاختبارات.
  Future<Database?> _databaseOrNull() async {
    try {
      return await _database();
    } catch (_) {
      return null;
    }
  }

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  Future<SettingsBundle> fetch() async {
    final api = await _client();
    final res = await api.raw('GET', '/api/settings');
    final now = DateTime.now();
    final bundle = SettingsBundle.fromJson(res, fetchedAt: now);
    final db = await _database();
    await db.insert(
      'app_meta',
      {'key': 'settings_cache', 'value': jsonEncode(bundle.toJson()), 'updated_at': now.toIso8601String()},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return bundle;
  }

  Future<SettingsBundle?> cached() async {
    final db = await _database();
    final rows = await db.query('app_meta', where: 'key = ?', whereArgs: ['settings_cache'], limit: 1);
    if (rows.isEmpty) return null;
    try {
      final payload = jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;
      return SettingsBundle.fromJson(payload, fetchedAt: DateTime.tryParse(_str(rows.first['updated_at'])));
    } catch (_) {
      return null;
    }
  }

  /// بيحفظ التغييرات بس، وبيرجّع عدد الحقول اللي اتغيرت فعلًا على السيرفر.
  ///
  /// أوفلاين: التغيير بيتطبق على الكاش المحلي وبيتحفظ في الطابور، ولما النت
  /// يرجع بيتبعت للسيرفر.
  Future<int> save(Map<String, dynamic> changes) async {
    if (changes.isEmpty) return 0;
    final api = await _client();
    final db = await _databaseOrNull();
    try {
      final res = await api.raw('POST', '/api/settings', body: changes);
      return _num(res['changed']).toInt();
    } on ApiException catch (e) {
      if (!e.isNetwork || db == null) rethrow;
      try {
      await db.insert('outbox', {
        'entity': 'settings_save',
        'op': 'update',
        'local_id': null,
        'payload': jsonEncode(changes),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      // نحدّث الكاش عشان الشاشة تعرض القيم الجديدة على طول.
      final cached = await this.cached();
      if (cached != null) {
        final merged = {...cached.toJson(), ...changes};
        await db.insert(
          'app_meta',
          {
            'key': 'settings_cache',
            'value': jsonEncode(merged),
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      } catch (_) {
        // قاعدة بيانات قديمة/ناقصة — بنرجّع خطأ الشبكة الأصلي.
        throw e;
      }
      AutoSync.instance.kick();
      return changes.length;
    }
  }

  Future<List<TeamMember>> users() async {
    final api = await _client();
    final db = await _databaseOrNull();
    try {
      final res = await api.raw('GET', '/api/users');
      final list = ((res['rows'] as List?) ?? const [])
          .whereType<Map>()
          .map((u) => TeamMember.fromJson(Map<String, dynamic>.from(u)))
          .toList();
      if (db != null) {
        try {
          await _cacheUsers(db, list);
        } catch (_) {
          // الكاش المحلي مش متاح (قاعدة قديمة) — القراءة نفسها نجحت.
        }
      }
      return list;
    } on ApiException catch (e) {
      if (!e.isNetwork || db == null) rethrow;
      final List<Map<String, Object?>> rows;
      try {
        rows = await db.query('app_users', where: "status <> 'deleted'", orderBy: 'name');
      } catch (_) {
        throw e;
      }
      if (rows.isEmpty) rethrow;
      return rows
          .map((r) => TeamMember.fromJson({
                'id': (r['server_id'] as num?)?.toInt() ?? 0,
                'name': r['name'],
                'email': r['email'],
                'role': r['role'],
                'salary': r['salary'],
                'commission_percent': r['commission'],
                'branch_id': r['branch_id'],
                'active': r['active'],
              }))
          .toList();
    }
  }

  Future<void> _cacheUsers(Database db, List<TeamMember> list) async {
    await db.transaction((txn) async {
      for (final m in list) {
        final json = <String, dynamic>{
          'id': m.id,
          'name': m.name,
          'email': m.email,
          'role': m.role,
          'salary': m.salary,
          'commission_percent': m.commissionPercent,
          'branch_id': m.branchId,
          'active': m.active ? 1 : 0,
        };
        final id = _num(json['id']).toInt();
        if (id == 0) continue;
        final existing = await txn.query('app_users', where: 'server_id = ?', whereArgs: [id], limit: 1);
        final values = <String, Object?>{
          'server_id': id,
          'name': _str(json['name']),
          'email': _str(json['email']),
          'role': _str(json['role']),
          'salary': _num(json['salary']),
          'commission': _num(json['commission_percent']),
          'branch_id': json['branch_id'] == null || '${json['branch_id']}'.isEmpty
              ? null
              : _num(json['branch_id']).toInt(),
          'active': _num(json['active']).toInt() == 0 ? 0 : 1,
          'updated_at': DateTime.now().toIso8601String(),
        };
        if (existing.isEmpty) {
          await txn.insert('app_users', {...values, 'status': 'synced'});
        } else if ((existing.first['status'] ?? 'synced') == 'synced') {
          await txn.update('app_users', values, where: 'id = ?', whereArgs: [existing.first['id']]);
        }
      }
    });
  }

  Future<void> createUser(Map<String, dynamic> body) async {
    final api = await _client();
    final db = await _databaseOrNull();
    try {
      await api.raw('POST', '/api/users', body: body);
    } on ApiException catch (e) {
      if (!e.isNetwork || db == null) rethrow;
      final int localId;
      try {
        localId = await db.insert('app_users', {
        'name': _str(body['name']),
        'email': _str(body['email']),
        'role': _str(body['role']),
        'salary': _num(body['salary']),
        'commission': _num(body['commission_percent']),
        'branch_id': body['branch_id'] == null ? null : _num(body['branch_id']).toInt(),
        'active': 1,
        'status': 'pending',
        'updated_at': DateTime.now().toIso8601String(),
      });
        await db.insert('outbox', {
        'entity': 'user_create',
        'op': 'create',
        'local_id': localId,
        'payload': jsonEncode(body),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      } catch (_) {
        throw e;
      }
      AutoSync.instance.kick();
    }
  }

  /// تعديل عضو فريق.
  ///
  /// السيرفر بيعتبر أي حقل مش مبعوت = صفر، فلو بعتنا شاشة ناقصة (زي
  /// تعديل من غير راتب) الراتب بيتصفّر. عشان كده بنقرا صف المستخدم من
  /// السيرفر ونبني الطلب من الحقول الحالية + التغييرات بس.
  Future<void> updateUser(int id, Map<String, dynamic> body) async {
    final api = await _client();
    Map<String, dynamic> current = const {};
    try {
      final res = await api.raw('GET', '/api/users');
      final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
      final row = rows.firstWhere((r) => _num(r['id']).toInt() == id, orElse: () => const {});
      if (row.isNotEmpty) current = Map<String, dynamic>.from(row);
    } catch (_) {
      // لو القراءة فشلت بنبعت اللي معانا بس، والسيرفر هو اللي بيقرر.
    }
    final merged = <String, dynamic>{
      if (current.isNotEmpty) ...{
        'name': _str(current['name']),
        'email': _str(current['email']),
        'role': _str(current['role']),
        'phone': _str(current['phone']),
        'job_title': _str(current['job_title']),
        'salary': _num(current['salary']),
        'commission_percent': _num(current['commission_percent']),
        'branch_id': current['branch_id'] == null || '${current['branch_id']}'.isEmpty
            ? null
            : _num(current['branch_id']).toInt(),
        'active': _num(current['active']).toInt(),
      },
      // التغييرات من الشاشة بتغلب القيم الحالية.
      for (final entry in body.entries)
        if (entry.value != null) entry.key: entry.value,
    };
    try {
      await api.raw('PUT', '/api/users/$id', body: merged);
    } on ApiException catch (e) {
      if (!e.isNetwork) rethrow;
      final db = await _databaseOrNull();
      if (db == null) rethrow;
      try {
      final rows = await db.query('app_users', where: 'server_id = ?', whereArgs: [id], limit: 1);
      if (rows.isNotEmpty) {
        await db.update(
          'app_users',
          {
            if (merged['name'] != null) 'name': _str(merged['name']),
            if (merged['role'] != null) 'role': _str(merged['role']),
            if (merged['salary'] != null) 'salary': _num(merged['salary']),
            if (merged['commission_percent'] != null) 'commission': _num(merged['commission_percent']),
            if (merged['branch_id'] != null) 'branch_id': _num(merged['branch_id']).toInt(),
            if (merged['active'] != null) 'active': _num(merged['active']).toInt(),
            'status': 'pending',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [rows.first['id']],
        );
      }
      await db.insert('outbox', {
        'entity': 'user_update',
        'op': 'update',
        'local_id': rows.isEmpty ? null : (rows.first['id'] as num).toInt(),
        'payload': jsonEncode({...merged, 'server_id': id}),
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      } catch (_) {
        throw e;
      }
      AutoSync.instance.kick();
    }
  }

  /// حالة ربط تليجرام للمستخدم الحالي فقط.
  Future<TelegramLinkStatus> telegramLinkStatus() async {
    final api = await _client();
    final res = await api.raw('GET', '/api/settings/telegram/link');
    return TelegramLinkStatus.fromJson(res);
  }

  /// يولّد كودًا مؤقتًا من السيرفر، صالحًا لربط حساب واحد.
  Future<TelegramLinkCode> createTelegramLinkCode() async {
    final api = await _client();
    final res = await api.raw('POST', '/api/settings/telegram/link-code', body: const {});
    return TelegramLinkCode.fromJson(res);
  }

  /// يفصل ربط تليجرام عن حساب المستخدم الحالي.
  Future<void> unlinkTelegramAccount() async {
    final api = await _client();
    await api.raw('POST', '/api/settings/telegram/unlink', body: const {});
  }

  /// اختبار تنبيهات الفروع/تليجرام: بيرجع هل اتبعت ونص الرسالة نفسه كمعاينة.
  Future<({bool sent, String text, String note, String error})> alertsTest() async {
    final api = await _client();
    final res = await api.raw('POST', '/api/settings/alerts/test', body: const {});
    return (
      sent: res['sent'] == true || _num(res['sent']) == 1,
      text: _str(res['text']),
      note: _str(res['note']),
      error: _str(res['error']),
    );
  }

  /// تقرير اليوم النصي من السيرفر (زرار «تقرير اليوم»).
  Future<String> dailyReport() async {
    final api = await _client();
    final res = await api.raw('POST', '/api/settings/report', body: const {});
    return _str(res['text']);
  }
}


class TelegramLinkStatus {
  const TelegramLinkStatus({
    required this.linked,
    this.linkedAt = '',
    this.botUsername = '',
    this.botConfigured = false,
  });

  final bool linked;
  final String linkedAt;
  final String botUsername;
  final bool botConfigured;

  factory TelegramLinkStatus.fromJson(Map<String, dynamic> json) => TelegramLinkStatus(
        linked: json['linked'] == true || _num(json['linked']) == 1,
        linkedAt: _str(json['linked_at']),
        botUsername: _str(json['bot_username']),
        botConfigured: json['bot_configured'] == true || _num(json['bot_configured']) == 1,
      );
}

class TelegramLinkCode {
  const TelegramLinkCode({
    required this.code,
    required this.botUsername,
    required this.startUrl,
    this.expiresAt = '',
  });

  final String code;
  final String botUsername;
  final String startUrl;
  final String expiresAt;

  factory TelegramLinkCode.fromJson(Map<String, dynamic> json) => TelegramLinkCode(
        code: _str(json['code']),
        botUsername: _str(json['bot_username']),
        startUrl: _str(json['start_url']),
        expiresAt: _str(json['expires_at']),
      );
}
