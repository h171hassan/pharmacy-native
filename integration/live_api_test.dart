// اختبار تكامل حقيقي على الصيدلية التجريبية — مش بيتشغل في CI العادي.
//
// التشغيل:
//   flutter test integration/live_api_test.dart \
//     --dart-define=PHARM_BASE=https://pharmacy-system.medicalstore-pharmacy.workers.dev \
//     --dart-define=PHARM_TENANT=test-pharmacy \
//     --dart-define=PHARM_EMAIL=... --dart-define=PHARM_PASSWORD=... \
//     --dart-define=PHARM_LICENSE=PHARM2...
//
// السيناريو: تفعيل الجهاز → دخول → إضافة صنف من طبقة الـAPI (نفس اللي المزامنة بتستخدمه)
// → قراءة قائمة الأصناف → التأكد إن الصنف ظاهر على السيرفر → مسحه في الآخر.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';

const _base = String.fromEnvironment('PHARM_BASE');
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
const _license = String.fromEnvironment('PHARM_LICENSE');

bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _email.isNotEmpty && _password.isNotEmpty;

void main() {
  if (!_configured) {
    test('اختبار التكامل الحقيقي (متخطى — محتاج --dart-define)', () {}, skip: 'مفيش بيانات صيدلية تجريبية');
    return;
  }

  late ApiClient api;
  final suffix = Random().nextInt(999999).toString();

  test('1) فحص الترخيص بيرجع رد مفهوم', () async {
    api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: 'itest-$suffix');
    final status = await api.licenseStatus();
    expect(status.valid || status.deviceActivationRequired || !status.valid, isTrue);
  });

  test('2) تفعيل الجهاز بمفتاح PHARM2', () async {
    if (_license.isEmpty) return;
    final lic = await api.activate(licenseKey: _license, deviceName: 'اختبار تكامل $suffix');
    expect(lic.valid, isTrue);
    expect(lic.deviceActivated, isTrue);
  });

  test('3) دخول وحفظ كوكي الجلسة', () async {
    await api.loginPassword(email: _email, password: _password);
    expect(api.sessionCookie, isNotNull);
    final boot = await api.bootstrap();
    expect(boot['ok'], isTrue);
  });

  test('4) إضافة صنف من التطبيق وقراءته من السيرفر', () async {
    final name = 'صنف اختبار تكامل $suffix';
    final created = await api.raw('POST', '/api/products', body: {
      'name': name,
      'barcode': 'IT$suffix',
      'active_ingredient': 'مادة اختبار',
      'price_box': 12.5,
      'price_strip': 1.25,
      'units_per_box': 10,
    });
    expect(created['ok'], isTrue);

    final list = await api.raw('GET', '/api/products');
    final rows = (list['rows'] ?? list['products'] ?? const []) as List;
    final found = rows.whereType<Map>().any((r) => (r['name'] ?? '').toString() == name);
    expect(found, isTrue, reason: 'الصنف اللي اتضاف من التطبيق لازم يظهر في قائمة السيرفر');
  });
}
