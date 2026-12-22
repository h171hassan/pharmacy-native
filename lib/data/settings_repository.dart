import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Batch;

import 'api_client.dart';
import 'local_db.dart';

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
const Map<String, String> kRoles = {
  'owner': 'مالك',
  'manager': 'مدير',
  'pharmacist': 'صيدلي',
  'cashier': 'كاشير',
};

String roleLabel(String role) => kRoles[role] ?? role;

/// صلاحيات الأدوار: من يفتح الإعدادات والفريق، ورتبة كل دور.
const Map<String, int> kRoleRank = {'cashier': 1, 'pharmacist': 2, 'manager': 3, 'owner': 4};

bool canManageSettings(String role) => (kRoleRank[role] ?? 1) >= 3;

class SettingsRepository {
  SettingsRepository({Database? db, ApiClient? api}) : _db = db, _api = api;

  Database? _db;
  ApiClient? _api;

  Future<Database> _database() async {
    final db = _db ?? await LocalDb.instance();
    if (db == null) throw StateError('قاعدة البيانات المحلية مش متاحة');
    _db = db;
    return db;
  }

  Future<ApiClient> _client() async {
    final api = _api ?? await ApiClient.fromSettings();
    _api = api;
    return api;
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
  Future<int> save(Map<String, dynamic> changes) async {
    if (changes.isEmpty) return 0;
    final api = await _client();
    final res = await api.raw('POST', '/api/settings', body: changes);
    return _num(res['changed']).toInt();
  }

  Future<List<TeamMember>> users() async {
    final api = await _client();
    final res = await api.raw('GET', '/api/users');
    return ((res['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((u) => TeamMember.fromJson(Map<String, dynamic>.from(u)))
        .toList();
  }

  Future<void> createUser(Map<String, dynamic> body) async {
    final api = await _client();
    await api.raw('POST', '/api/users', body: body);
  }

  Future<void> updateUser(int id, Map<String, dynamic> body) async {
    final api = await _client();
    await api.raw('PUT', '/api/users/$id', body: body);
  }

  /// تقرير اليوم النصي من السيرفر (زرار «تقرير اليوم»).
  Future<String> dailyReport() async {
    final api = await _client();
    final res = await api.raw('POST', '/api/settings/report', body: const {});
    return _str(res['text']);
  }
}
