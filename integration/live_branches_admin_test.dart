// إدارة الفروع على السيرفر الحقيقي: إنشاء/تعديل/تعطيل، وربط مستخدم، وصلاحيات.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/branch_admin_repository.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
const _cashierEmail = String.fromEnvironment('PHARM_CASHIER_EMAIL');
const _cashierPassword = String.fromEnvironment('PHARM_CASHIER_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('فروع (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('الفروع: إضافة/تعديل/تعطيل + ربط مستخدم + منع الكاشير', timeout: const Timeout(Duration(minutes: 3)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = BranchAdminRepository(api: api);

    final before = await repo.branches();
    // ignore: avoid_print
    print('BRANCHES: count=${before.length} ${before.map((b) => "${b.id}:${b.name}(users=${b.users},products=${b.products},stock=${b.stock.toStringAsFixed(0)})").join(" | ")}');
    expect(before, isNotEmpty);

    // الترخيص محدود بعدد فروع (٢)، فبنختبر التعديل والربط على الفرع التجريبي 1004.
    final targetBranch = before.firstWhere((b) => b.id == 1004, orElse: () => before.last);
    var limitHit = false;
    try {
      await repo.createBranch({'name': 'فرع زيادة', 'active': 1});
    } on ApiException catch (e) {
      limitHit = true;
      // ignore: avoid_print
      print('CREATE LIMIT: status=${e.status} message=${e.message}');
    }
    expect(limitHit, isTrue, reason: 'الترخيص بيرفض فرع زيادة برسالة واضحة');

    final originalAddress = targetBranch.address;
    await repo.updateBranch(targetBranch.id, {
      'name': targetBranch.name,
      'code': targetBranch.code,
      'address': 'عنوان اختبار ${DateTime.now().second}',
      'phone': targetBranch.phone,
      'opening_hours': targetBranch.openingHours,
      'notes': targetBranch.notes,
      'active': targetBranch.active ? 1 : 0,
    });
    var list = await repo.branches();
    final updated = list.firstWhere((b) => b.id == targetBranch.id);
    expect(updated.address, isNot(originalAddress));
    // ignore: avoid_print
    print('UPDATED: id=${updated.id} address=${updated.address}');
    await repo.updateBranch(targetBranch.id, {
      'name': targetBranch.name,
      'code': targetBranch.code,
      'address': originalAddress,
      'phone': targetBranch.phone,
      'opening_hours': targetBranch.openingHours,
      'notes': targetBranch.notes,
      'active': targetBranch.active ? 1 : 0,
    });
    expect((await repo.branches()).firstWhere((b) => b.id == targetBranch.id).address, originalAddress);

    final users = await repo.users();
    // السيرفر بيمنع المدير من تعديل المالك/المدير، فبنختار كاشير أو صيدلي مش أنا.
    final editable = users.where((u) => u.role == 'cashier' || u.role == 'pharmacist').toList();
    // ignore: avoid_print
    print('USERS: ${users.map((u) => "${u.id}:${u.name}/${u.role}/branch=${u.branchId}").join(" | ")}');
    expect(editable, isNotEmpty, reason: 'لازم يكون فيه كاشير أو صيدلي');
    final target = editable.first;
    final originalBranch = target.branchId;
    await repo.setUserBranch(target, targetBranch.id);
    final linked = (await repo.users()).firstWhere((u) => u.id == target.id);
    // ignore: avoid_print
    print('LINK USER: ${linked.name} branch=${linked.branchId} (كان $originalBranch)');
    expect(linked.branchId, targetBranch.id);
    await repo.setUserBranch(target, originalBranch);
    expect((await repo.users()).firstWhere((u) => u.id == target.id).branchId, originalBranch);
    // ignore: avoid_print
    print('LINK RESTORED: ${target.name} branch=$originalBranch');

    // الصلاحيات: الكاشير ممنوع يضيف فرع أو يغيّر ربط مستخدم
    final cashier = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await cashier.loginPassword(email: _cashierEmail, password: _cashierPassword);
    final cashierRepo = BranchAdminRepository(api: cashier);
    var createBlocked = false;
    try {
      await cashierRepo.createBranch({'name': 'فرع ممنوع', 'active': 1});
    } on ApiException catch (e) {
      createBlocked = true;
      // ignore: avoid_print
      print('CASHIER CREATE BLOCKED: status=${e.status} message=${e.message}');
    }
    expect(createBlocked, isTrue, reason: 'الكاشير مايصحّحش يضيف فرع');
    var linkBlocked = false;
    try {
      await cashierRepo.setUserBranch(target, targetBranch.id);
    } on ApiException catch (e) {
      linkBlocked = true;
      // ignore: avoid_print
      print('CASHIER LINK BLOCKED: status=${e.status} message=${e.message}');
    }
    expect(linkBlocked, isTrue, reason: 'الكاشير مايصحّحش يربط مستخدم');
  });
}
