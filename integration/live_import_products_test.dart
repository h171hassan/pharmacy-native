// استيراد أصناف: ملف فيه صفوف صالحة وغلط → معاينة بالتحقق → رفع → السيرفر.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/import_service.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('استيراد أصناف (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('ملف فيه صالح ومرفوض: بيتحقق صح ويرفع الصالح بس',
      timeout: const Timeout(Duration(minutes: 4)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final service = ImportService(api: api);

    final stamp = DateTime.now().millisecondsSinceEpoch % 100000;
    final csv = StringBuffer()
      ..writeln(ImportService.columns.join(','))
      // صالح
      ..writeln('صنف استيراد $stamp,,مادة اختبار,مسكن,أقراص,,55.00,5.00,11,4,0,0')
      // بدون اسم
      ..writeln(',,مادة,مسكن,أقراص,,10.00,1.00,10,2,0,0')
      // سعر صفر
      ..writeln('صنف من غير سعر $stamp,,,مسكن,أقراص,,0,0,10,2,0,0')
      // باركود مكرر جوه الملف
      ..writeln('صنف باركود أول $stamp,2999$stamp,,مسكن,أقراص,,20.00,2.00,10,2,0,0')
      ..writeln('صنف باركود تاني $stamp,2999$stamp,,مسكن,أقراص,,25.00,2.50,10,2,0,0');

    final rows = await service.parse(utf8.encode(csv.toString()), 'test.csv');
    // ignore: avoid_print
    print('ROWS: ${rows.length} valid=${rows.where((r) => r.valid).length}');
    for (final row in rows) {
      // ignore: avoid_print
      print('  L${row.line} ${row.name.isEmpty ? "(بدون اسم)" : row.name} -> ${row.valid ? "صالح" : row.error}');
    }
    expect(rows.length, 5);
    expect(rows.where((r) => r.valid).length, 2, reason: 'صفين صالحين بس');
    expect(rows[1].error, contains('الاسم فاضي'));
    expect(rows[2].error, contains('السعر'));
    expect(rows[4].error, contains('باركود مكرر'));

    final result = await service.upload(rows);
    // ignore: avoid_print
    print('UPLOAD: created=${result.created} updated=${result.updated} failed=${result.failed} errors=${result.errors}');
    expect(result.created + result.updated, greaterThanOrEqualTo(2));

    // التأكد إنهم على السيرفر
    final res = await api.raw('GET', '/api/products');
    final found = ((res['rows'] as List?) ?? const [])
        .whereType<Map>()
        .where((r) => '${r['name']}'.contains('$stamp'))
        .toList();
    // ignore: avoid_print
    print('SERVER FOUND: ${found.length}');
    expect(found.where((r) => '${r['name']}'.contains('$stamp')).isNotEmpty, isTrue);

    // القالب
    final template = ImportService.template();
    expect(template.split('\n').first, ImportService.columns.join(','));
  });
}
