import 'api_client.dart';
import 'settings_repository.dart' show kRoleRank;

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

int _int(dynamic v) => _num(v).toInt();
String _str(dynamic v) => v == null ? '' : v.toString();

/// الفروع: إدارة الفروع وربط المستخدمين بيها. للمالك فقط.
bool canManageBranches(String role) => (kRoleRank[role] ?? 1) >= 4;

class BranchInfo {
  const BranchInfo({
    required this.id,
    required this.name,
    this.code = '',
    this.address = '',
    this.phone = '',
    this.managerId,
    this.managerName = '',
    this.openingHours = '',
    this.notes = '',
    this.active = true,
    this.users = 0,
    this.products = 0,
    this.stock = 0,
  });

  final int id;
  final String name;
  final String code;
  final String address;
  final String phone;
  final int? managerId;
  final String managerName;
  final String openingHours;
  final String notes;
  final bool active;

  /// عدد المستخدمين المرتبطين بالفرع.
  final int users;

  /// عدد الأصناف اللي ليها مخزون في الفرع.
  final int products;

  /// إجمالي المخزون (شرائط) في الفرع.
  final double stock;

  BranchInfo copyWith({int? users, int? products, double? stock}) => BranchInfo(
        id: id,
        name: name,
        code: code,
        address: address,
        phone: phone,
        managerId: managerId,
        managerName: managerName,
        openingHours: openingHours,
        notes: notes,
        active: active,
        users: users ?? this.users,
        products: products ?? this.products,
        stock: stock ?? this.stock,
      );

  factory BranchInfo.fromJson(Map<String, dynamic> j) => BranchInfo(
        id: _int(j['id']),
        name: _str(j['name']),
        code: _str(j['code']),
        address: _str(j['address']),
        phone: _str(j['phone']),
        managerId: j['manager_id'] == null || '${j['manager_id']}'.isEmpty ? null : _int(j['manager_id']),
        managerName: _str(j['manager_name']),
        openingHours: _str(j['opening_hours']),
        notes: _str(j['notes']),
        active: j['active'] == null ? true : _num(j['active']) != 0,
      );
}

/// مستخدم مع فرعه — للربط والفصل.
class BranchUser {
  const BranchUser({
    required this.id,
    required this.name,
    required this.role,
    this.email = '',
    this.branchId,
    this.branchName = '',
  });

  final int id;
  final String name;
  final String role;
  final String email;
  final int? branchId;
  final String branchName;

  factory BranchUser.fromJson(Map<String, dynamic> j) => BranchUser(
        id: _int(j['id']),
        name: _str(j['name']),
        role: _str(j['role']),
        email: _str(j['email']),
        branchId: j['branch_id'] == null || '${j['branch_id']}'.isEmpty ? null : _int(j['branch_id']),
        branchName: _str(j['branch_name']),
      );
}

class BranchAdminRepository {
  BranchAdminRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final client = api ?? await ApiClient.fromSettings();
    api = client;
    return client;
  }

  /// الفروع + عدد الأصناف والمخزون لكل فرع + عدد المستخدمين.
  Future<List<BranchInfo>> branches() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/branches');
    final rows = ((res['rows'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final users = await this.users();
    final stock = await _stockByBranch();
    final userCount = <int, int>{};
    for (final u in users) {
      if (u.branchId == null) continue;
      userCount[u.branchId!] = (userCount[u.branchId!] ?? 0) + 1;
    }
    return rows.map((row) {
      final info = BranchInfo.fromJson(row);
      final s = stock[info.id];
      return info.copyWith(
        users: userCount[info.id] ?? 0,
        products: s?.products,
        stock: s?.stock,
      );
    }).toList();
  }

  /// مخزون كل فرع مجمّع بالاسم (السيرفر بيرجّع أسماء بس من غير معرّفات).
  Future<Map<int, ({int products, double stock})>> _stockByBranch() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/branches-stock');
    final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
    final branches = await client.raw('GET', '/api/branches');
    final byName = <String, int>{};
    for (final b in ((branches['rows'] as List?) ?? const []).whereType<Map>()) {
      byName[_str(b['name'])] = _int(b['id']);
    }
    final out = <int, ({int products, double stock})>{};
    for (final row in rows) {
      final name = _str(row['branch_name']);
      final id = byName[name];
      if (id == null) continue;
      final current = out[id] ?? (products: 0, stock: 0);
      final qty = _num(row['stock']);
      out[id] = (products: current.products + (qty > 0 ? 1 : 0), stock: current.stock + qty);
    }
    return out;
  }

  Future<List<BranchUser>> users() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/users');
    return ((res['rows'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => BranchUser.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> createBranch(Map<String, dynamic> body) async {
    final client = await _client();
    await client.raw('POST', '/api/branches', body: body);
  }

  Future<void> updateBranch(int id, Map<String, dynamic> body) async {
    final client = await _client();
    await client.raw('PUT', '/api/branches', body: {...body, 'id': id});
  }

  Future<void> deactivateBranch(int id) async {
    final client = await _client();
    await client.raw('POST', '/api/branches/$id/deactivate', body: const {});
  }

  /// ربط مستخدم بفرع (أو فصله بـ null).
  ///
  /// مهم: بنقرا صف المستخدم من السيرفر وبنبعت كل حقوله زي ما هي مع تغيير
  /// الفرع بس. أي حقل ناقص (زي الراتب أو العمولة) السيرفر بيعتبره صفر
  /// ويمسحه — وده كان بيصفّر رواتب الموظفين عند أي تعديل.
  Future<void> setUserBranch(BranchUser user, int? branchId) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/users');
    final rows = ((res['rows'] as List?) ?? const []).whereType<Map>();
    final row = rows.firstWhere((r) => _num(r['id']).toInt() == user.id, orElse: () => const {});
    final body = <String, dynamic>{
      'name': _str(row['name']).isEmpty ? user.name : _str(row['name']),
      'email': _str(row['email']),
      'role': _str(row['role']).isEmpty ? user.role : _str(row['role']),
      'phone': _str(row['phone']),
      'branch_id': branchId,
      'job_title': _str(row['job_title']),
      // بنبعت الأرقام الحالية بالظبط، مش قيم افتراضية.
      'salary': _num(row['salary']),
      'commission_percent': _num(row['commission_percent']),
    };
    if (row['active'] != null) body['active'] = _num(row['active']).toInt();
    await client.raw('PUT', '/api/users/${user.id}', body: body);
  }
}
