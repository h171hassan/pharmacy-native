// أداة تشخيص: بتسجّل الدخول وتنزّل ردود تقارير الحسابات العامة زي ما هي
// (من غير أي تفسير)، عشان نطابق أسماء المفاتيح مع اللي الشاشات بتقراه.
//
// التشغيل:
//   flutter test integration/capture_accounting_test.dart \
//     --dart-define=SERVER_URL=... --dart-define=PHARM_TENANT=... \
//     --dart-define=PHARM_DEVICE=... --dart-define=PHARM_EMAIL=... \
//     --dart-define=PHARM_PASSWORD=...
//
// كل رد بيتطبع بين سطرين `=== <path>` و`=== END` وبيتحفظ كملف في
// `/tmp/accounting-payloads/`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';

const _base = String.fromEnvironment('SERVER_URL',
    defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

void main() {
  if (!_configured) {
    test('تنزيل ردود تقارير الحسابات (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }

  test('تنزيل ردود تقارير الحسابات', timeout: const Timeout(Duration(minutes: 3)), () async {
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);

    final from = Platform.environment['PHARM_FROM'] ?? '2026-01-01';
    final to = Platform.environment['PHARM_TO'] ?? DateTime.now().toIso8601String().substring(0, 10);
    final dir = Directory('/tmp/accounting-payloads')..createSync(recursive: true);

    // نفس المسارات اللي الشاشات بتستخدمها بالحرف.
    final paths = <String>[
      '/api/accounting',
      '/api/accounting/aging',
      '/api/accounting/check',
      '/api/accounting/pnl?from=$from&to=$to',
      '/api/accounting/balance-sheet?as_of=$to',
      '/api/accounting/cashbook?from=$from&to=$to',
    ];

    for (final path in paths) {
      final res = await api.raw('GET', path);
      final name = path.split('?').first.replaceAll('/', '_');
      File('${dir.path}/$name.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
      // ignore: avoid_print
      print('=== $path\n${const JsonEncoder.withIndent('  ').convert(res)}\n=== END');
    }

    // دفتر الأستاذ محتاج كود حساب: بناخده من دليل الحسابات.
    final ledger = await api.raw('GET', '/api/accounting');
    final accounts = (ledger['accounts'] as List?) ?? const [];
    final firstCode = accounts.whereType<Map>().isEmpty
        ? ''
        : '${(accounts.whereType<Map>().first)['code'] ?? ''}';
    if (firstCode.isNotEmpty) {
      final path = '/api/accounting/ledger?account_code=$firstCode&from=$from&to=$to';
      final res = await api.raw('GET', path);
      File('${dir.path}/_api_accounting_ledger.json')
          .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(res));
      // ignore: avoid_print
      print('=== $path\n${const JsonEncoder.withIndent('  ').convert(res)}\n=== END');
    }

    // ignore: avoid_print
    print('PAYLOADS_SAVED ${dir.path}');
  });
}
