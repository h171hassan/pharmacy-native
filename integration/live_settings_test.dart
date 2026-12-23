// تكامل حقيقي للمرحلة ١٠: الإعدادات والفريق على test-pharmacy.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('تكامل الإعدادات (متخطى)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  sqfliteFfiInit();
  late ApiClient api;
  late Database db;

  setUpAll(() async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
  });

  tearDownAll(() async => db.close());

  test('1) الإعدادات بتيجي كاملة وبتتحفظ نسخة محلية', () async {
    final repo = SettingsRepository(db: db, api: api);
    final bundle = await repo.fetch();
    // ignore: avoid_print
    print('SETTINGS: keys=${bundle.settings.length} users=${bundle.users.length} '
        'branches=${bundle.branches.length} warehouses=${bundle.warehouses.length} '
        'pharmacy=${bundle.text('pharmacy_name')}');
    expect(bundle.settings.length, greaterThan(50));
    expect(bundle.users, isNotEmpty);
    expect(bundle.branches.length, greaterThanOrEqualTo(2));

    final cached = await repo.cached();
    expect(cached, isNotNull);
    expect(cached!.text('pharmacy_name'), bundle.text('pharmacy_name'));
  });

  test('2) تعديل إعداد حقيقي: تغيير تذييل الإيصال ورجوعه', () async {
    final repo = SettingsRepository(db: db, api: api);
    final before = await repo.fetch();
    final original = before.text('receipt_footer');
    final marker = 'اختبار التطبيق ${DateTime.now().millisecondsSinceEpoch % 100000}';

    final changed = await repo.save({'receipt_footer': marker});
    final after = await repo.fetch();
    // ignore: avoid_print
    print('SETTINGS SAVE: changed=$changed original="$original" now="${after.text('receipt_footer')}"');
    expect(changed, 1);
    expect(after.text('receipt_footer'), marker);

    // رجّع القيمة الأصلية
    final restored = await repo.save({'receipt_footer': original});
    final finalBundle = await repo.fetch();
    // ignore: avoid_print
    print('SETTINGS RESTORE: changed=$restored value="${finalBundle.text('receipt_footer')}"');
    expect(finalBundle.text('receipt_footer'), original);
  });

  test('3) عضو فريق جديد: إضافة → ظهور → إيقاف', () async {
    final repo = SettingsRepository(db: db, api: api);
    final before = await repo.users();
    final email = 'app-test-${DateTime.now().millisecondsSinceEpoch % 100000}@test-pharmacy.com';

    await repo.createUser({
      'name': 'اختبار التطبيق',
      'email': email,
      'role': 'cashier',
      'phone': '01000000000',
      'branch_id': before.first.branchId,
      'job_title': 'اختبار',
      'salary': 0,
      'commission_percent': 0,
      'password': 'Test-${DateTime.now().microsecondsSinceEpoch}',
      'pin': '4321',
    });

    final after = await repo.users();
    final created = after.where((u) => u.email == email).toList();
    // ignore: avoid_print
    print('TEAM: before=${before.length} after=${after.length} created=${created.length} '
        'role=${created.isEmpty ? "-" : created.first.role} pin=${created.isEmpty ? "-" : created.first.hasPin}');
    expect(created.length, 1);
    expect(created.first.role, 'cashier');
    expect(created.first.hasPin, isTrue);

    // السيرفر بيرفض أي تعديل من غير تحديد الدور (نفس اللي الشاشة بتبعته دايمًا)
    await repo.updateUser(created.first.id, {
      'name': created.first.name,
      'email': created.first.email,
      'role': created.first.role,
      'active': 0,
    });
    final stopped = (await repo.users()).firstWhere((u) => u.email == email);
    // ignore: avoid_print
    print('TEAM STOP: active=${stopped.active}');
    expect(stopped.active, isFalse);
  });
}
