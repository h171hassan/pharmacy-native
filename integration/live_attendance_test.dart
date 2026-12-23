// الحضور والانصراف على السيرفر الحقيقي: تسجيل ببيانات الموظف نفسه.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/attendance_repository.dart';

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
    test('حضور (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('الحضور: تسجيل ببيانات الموظف وبيظهر في قايمة اليوم', timeout: const Timeout(Duration(minutes: 2)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = AttendanceRepository(api: api);

    // البيانات الغلط بتترفض من السيرفر (مش من الجهاز)
    var rejected = false;
    try {
      await repo.clock(email: 'cashier2@test-pharmacy.com', secret: 'غلط', usePin: false, branchId: 1004);
    } on ApiException catch (e) {
      rejected = true;
      // ignore: avoid_print
      print('BAD CREDS REJECTED: status=${e.status} message=${e.message}');
    }
    expect(rejected, isTrue, reason: 'بيانات غلط لازم تترفض');

    // السيرفر بيسمح بحضور وانصراف واحد في اليوم، فلو خلصوا بيقولها بوضوح.
    var alreadyDone = false;
    String firstAction = '';
    try {
      final first = await repo.clock(
          email: _cashierEmail, secret: _cashierPassword, usePin: false, branchId: 1004);
      firstAction = first.action;
      // ignore: avoid_print
      print('CLOCK 1: action=${first.action} time=${first.time}');
    } on ApiException catch (e) {
      alreadyDone = e.message.contains('بالفعل');
      // ignore: avoid_print
      print('CLOCK 1 NOTE: ${e.message}');
      expect(alreadyDone, isTrue, reason: 'أي رفض غير «سجلت بالفعل» يبقى مشكلة');
    }

    final rows = await repo.attendance();
    final mine = rows.where((r) => r.userName.contains('كاشير') || r.branchName.contains('اختبار')).toList();
    // ignore: avoid_print
    print('ATTENDANCE ROWS: ${rows.length} | ${mine.map((r) => "${r.userName}:${r.clockIn}/${r.clockOut}@${r.workDate}").join(" | ")}');
    expect(rows, isNotEmpty, reason: 'قايمة الحضور لازم ترجع من السيرفر');
    expect(mine.any((r) => r.clockIn.isNotEmpty), isTrue, reason: 'الحضور المسجل لازم يظهر');

    if (!alreadyDone) {
      final second = await repo.clock(
          email: _cashierEmail, secret: _cashierPassword, usePin: false, branchId: 1004);
      // ignore: avoid_print
      print('CLOCK 2: action=${second.action} time=${second.time}');
      expect(second.action, anyOf('in', 'out'));
      expect(firstAction, isNotEmpty);
    }

    // الجلسة الأساسية لسه شغالة بعد تسجيل الموظف (العميل المؤقت ما لمسهاش)
    final check = await api.raw('GET', '/api/branches');
    expect(((check['rows'] as List?) ?? const []).isNotEmpty, isTrue, reason: 'جلسة الجهاز ما اتأثرتش');
  });
}
