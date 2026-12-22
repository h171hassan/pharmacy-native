// الغياب والإجازات: إضافة → ظهورها → خصمها في المرتب → إلغاؤها.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/absence_repository.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/payroll_repository.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('غياب (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('غياب غير مدفوع: بيتسجل، بيخصم في المرتب، وبيتشال لما يتلغي',
      timeout: const Timeout(Duration(minutes: 3)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = AbsenceRepository(api: api);
    final payroll = PayrollRepository(api: api);

    final users = await repo.users();
    final target = users.firstWhere((u) => u.name.contains('كاشير') || u.id == 1011,
        orElse: () => users.first);
    // ignore: avoid_print
    print('ABSENCE USER: ${target.id} ${target.name}');

    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day);
    String fmt(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final before = await repo.list(from: fmt(DateTime(day.year, day.month, 1)));
    // ignore: avoid_print
    print('ABSENCES BEFORE: ${before.length}');

    await repo.create(
      userId: target.id,
      fromDate: fmt(day),
      toDate: fmt(day),
      kind: AbsenceKind.absent,
      paid: false,
      note: 'اختبار التطبيق — غياب غير مدفوع',
    );
    final after = await repo.list(from: fmt(DateTime(day.year, day.month, 1)));
    final created = after.where((a) => a.userId == target.id && a.note.contains('اختبار التطبيق')).toList();
    // ignore: avoid_print
    print('ABSENCES AFTER: ${after.length} created=${created.length} '
        '${created.isEmpty ? '' : '${created.first.kindLabel} ${created.first.rangeLabel} paid=${created.first.paid}'}');
    expect(created, isNotEmpty, reason: 'الغياب لازم يظهر في القايمة');
    final id = created.first.id;

    // خصم الغياب لازم يظهر في كشف المرتب
    final period = PayrollRepository.monthOf(day);
    await payroll.generate(period);
    final month = await payroll.month(period);
    final row = month.payrolls.where((r) => r.userId == target.id).toList();
    if (row.isNotEmpty) {
      final slip = await payroll.slip(row.first.id);
      // ignore: avoid_print
      print('SLIP: ${slip.employeeName} base=${slip.baseSalary} ded=${slip.deductions} '
          'absence=${slip.absenceDeduction} net=${slip.net}');
      expect(slip.absenceDeduction, greaterThan(0), reason: 'خصم الغياب لازم يكون أكبر من صفر');
    }

    await repo.remove(id);
    final finalRows = await repo.list(from: fmt(DateTime(day.year, day.month, 1)));
    expect(finalRows.where((a) => a.id == id), isEmpty, reason: 'الغياب لازم يتلغي');
    // ignore: avoid_print
    print('ABSENCES AFTER DELETE: ${finalRows.length}');
  });
}
