// الرواتب على السيرفر: توليد، تعديل مكافأة/خصم، صرف، والتأكد من الحالة.
import 'package:flutter_test/flutter_test.dart';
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
    test('رواتب (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('الرواتب: توليد + تعديل + صرف', timeout: const Timeout(Duration(minutes: 3)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = PayrollRepository(api: api);
    final period = PayrollRepository.monthOf(DateTime.now());

    await repo.generate(period);
    var data = await repo.month(period);
    // ignore: avoid_print
    print('PAYROLL $period: employees=${data.employees.length} rows=${data.payrolls.length}');
    for (final r in data.payrolls) {
      // ignore: avoid_print
      print('  ${r.userName}: base=${r.baseSalary} comm=${r.commission} net=${r.net} status=${r.status}');
    }
    expect(data.payrolls, isNotEmpty, reason: 'التوليد لازم يعمل صفوف');

    final draft = data.payrolls.where((r) => !r.paid).toList();
    expect(draft, isNotEmpty, reason: 'لازم يكون فيه صف مسودة');
    final row = draft.first;
    await repo.adjust(row.id, bonus: 50, deductions: 10);
    data = await repo.month(period);
    final adjusted = data.payrolls.firstWhere((r) => r.id == row.id);
    // ignore: avoid_print
    print('ADJUSTED: ${adjusted.userName} bonus=${adjusted.bonus} ded=${adjusted.deductions} net=${adjusted.net}');
    expect(adjusted.bonus, closeTo(50, 0.01));
    expect(adjusted.deductions, closeTo(10, 0.01));
    expect(adjusted.net, closeTo(row.baseSalary + row.commission + 50 - 10, 0.01),
        reason: 'الصافي = أساسي + عمولة + مكافأة − خصم');

    await repo.pay(adjusted.id);
    data = await repo.month(period);
    final paid = data.payrolls.firstWhere((r) => r.id == row.id);
    // ignore: avoid_print
    print('PAID: ${paid.userName} status=${paid.status} net=${paid.net}');
    expect(paid.paid, isTrue);
  });
}
