// مطابقة التقارير رقم برقم مع السيرفر + فحص الحساب + فلتر الفرع.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/api_client.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/report_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Batch;

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));
const _tenant = String.fromEnvironment('PHARM_TENANT');
const _device = String.fromEnvironment('PHARM_DEVICE');
const _email = String.fromEnvironment('PHARM_EMAIL');
const _password = String.fromEnvironment('PHARM_PASSWORD');
bool get _configured => _base.isNotEmpty && _tenant.isNotEmpty && _device.isNotEmpty;

const _from = '2026-01-01';
const _to = '2026-12-31';

double _r(double v) => (v * 100).roundToDouble() / 100;

void main() {
  if (!_configured) {
    test('مطابقة التقارير (متخطاة)', () {}, skip: 'مفيش بيانات صيدلية');
    return;
  }
  test('التقارير: التطبيق = السيرفر + الحساب سليم + فلتر الفرع', timeout: const Timeout(Duration(minutes: 4)), () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await LocalDb.createSchema(db);
    final api = ApiClient(baseUrl: _base, tenantSlug: _tenant, deviceId: _device);
    await api.loginPassword(email: _email, password: _password);
    final repo = ReportRepository(db: db, api: api);

    final all = await repo.fetch(from: _from, to: _to);
    final b3 = await repo.fetch(from: _from, to: _to, branchId: 1003);
    final b4 = await repo.fetch(from: _from, to: _to, branchId: 1004);
    final raw = await api.raw('GET', '/api/reports?from=$_from&to=$_to');
    final rawSummary = Map<String, dynamic>.from(raw['summary'] as Map);

    // ignore: avoid_print
    print('APP  all: n=${all.summary.invoices} total=${all.summary.total} sub=${all.summary.subtotal} '
        'disc=${all.summary.discount} tax=${all.summary.tax} round=${all.summary.rounding} '
        'offers=${all.summary.offers} cash=${all.summary.cash} card=${all.summary.card} '
        'wallet=${all.summary.wallet} credit=${all.summary.credit} ins=${all.summary.insurance} '
        'profit=${all.grossProfit} cogs=${all.cogs} exp=${all.expenses} net=${all.net}');
    // ignore: avoid_print
    print('SRV  all: $rawSummary profit=${raw['profit']} expenses=${raw['expenses']}');

    // ١) المطابقة مع السيرفر
    expect(all.summary.invoices, (rawSummary['n'] as num).toInt());
    for (final pair in {
      'total': all.summary.total,
      'subtotal': all.summary.subtotal,
      'discount': all.summary.discount,
      'tax': all.summary.tax,
      'rounding': all.summary.rounding,
      'offers': all.summary.offers,
      'cash': all.summary.cash,
      'card': all.summary.card,
      'wallet': all.summary.wallet,
      'credit': all.summary.credit,
      'insurance': all.summary.insurance,
    }.entries) {
      expect(_r(pair.value), _r((rawSummary[pair.key] as num?)?.toDouble() ?? 0), reason: 'فرق في ${pair.key}');
    }
    expect(_r(all.grossProfit), _r(((raw['profit'] as Map)['p'] as num).toDouble()));
    expect(_r(all.cogs), _r(((raw['profit'] as Map)['cogs'] as num).toDouble()));
    expect(_r(all.expenses), _r(((raw['expenses'] as Map)['t'] as num).toDouble()));

    // ٢) الحساب: طرق الدفع = الإجمالي، والصافي = الربح − المصروفات
    final methods = all.summary.cash + all.summary.card + all.summary.wallet + all.summary.credit + all.summary.insurance;
    expect(_r(methods), _r(all.summary.total), reason: 'مجموع طرق الدفع لازم يساوي الإجمالي');
    // الصافي بقى من أرقام دفتر الأستاذ لما السيرفر يرجّعها (profit_ledger /
    // expenses_ledger)، وإلا بيبقى null ومفيش مقارنة محلية.
    if (all.net != null) {
      expect(_r(all.net!), _r((all.profitLedger ?? all.grossProfit) - (all.expensesLedger ?? all.expenses)),
          reason: 'الصافي = ربح الأستاذ − مصروفات الأستاذ');
    }
    // الضريبة ممكن تكون داخل السعر (tax_included) — بنقارن حسب إعداد السيرفر.
    final settings = await api.raw('GET', '/api/settings');
    final settingsMap = Map<String, dynamic>.from(settings['settings'] as Map? ?? const {});
    final taxIncluded = '${settingsMap['tax_included']}' == '1' || settingsMap['tax_included'] == true;
    final expectedTotal = taxIncluded
        ? all.summary.subtotal - all.summary.discount + all.summary.rounding
        : all.summary.subtotal - all.summary.discount + all.summary.rounding + all.summary.tax;
    // ignore: avoid_print
    print('TAX: included=$taxIncluded rate=${settingsMap['tax_rate']} expectedTotal=${_r(expectedTotal)}');
    expect(_r(all.summary.total), _r(expectedTotal),
        reason: 'الإجمالي = قبل الخصم − الخصم + التقريب${taxIncluded ? '' : ' + الضريبة'}');

    // ٣) المصروفات: نفس مجموع حركات المصروفات في الفترة
    final exp = await api.raw('GET', '/api/expenses');
    final expRows = ((exp['rows'] as List?) ?? const []).whereType<Map>().toList();
    var expSum = 0.0;
    for (final e in expRows) {
      final date = '${e['expense_date'] ?? e['created_at'] ?? ''}'.split('T').first;
      if (date.compareTo(_from) < 0 || date.compareTo(_to) > 0) continue;
      expSum += ((e['amount'] as num?) ?? 0).toDouble();
    }
    // ignore: avoid_print
    print('EXPENSES: report=${all.expenses} rows_sum=$expSum rows=${expRows.length}');
    expect(_r(expSum), _r(all.expenses), reason: 'مجموع المصروفات لازم يطابق التقرير');

    // ٤) فلتر الفرع: 1003 + 1004 = الكل
    // ignore: avoid_print
    print('BRANCH 1003: n=${b3.summary.invoices} total=${b3.summary.total} profit=${b3.grossProfit} exp=${b3.expenses} net=${b3.net}');
    // ignore: avoid_print
    print('BRANCH 1004: n=${b4.summary.invoices} total=${b4.summary.total} profit=${b4.grossProfit} exp=${b4.expenses} net=${b4.net}');
    expect(b3.summary.invoices + b4.summary.invoices, all.summary.invoices, reason: 'عدد الفواتير');
    expect(_r(b3.summary.total + b4.summary.total), _r(all.summary.total), reason: 'إجمالي المبيعات');
    expect(_r(b3.grossProfit + b4.grossProfit), _r(all.grossProfit), reason: 'مجمل الربح');
    // المصروفات: السيرفر بيستثني المصروفات غير المسندة لفرع من فلتر الفرع،
    // فبنجمع صفوف كل فرع من /api/expenses ونقارن بيهم، والباقي غير مسند.
    var b3Exp = 0.0, b4Exp = 0.0, unassigned = 0.0;
    for (final e in expRows) {
      final date = '${e['expense_date'] ?? e['created_at'] ?? ''}'.split('T').first;
      if (date.compareTo(_from) < 0 || date.compareTo(_to) > 0) continue;
      final amount = ((e['amount'] as num?) ?? 0).toDouble();
      final branch = e['branch_id'];
      if (branch == null || branch.toString().isEmpty) {
        unassigned += amount;
      } else if (branch.toString() == '1003') {
        b3Exp += amount;
      } else if (branch.toString() == '1004') {
        b4Exp += amount;
      }
    }
    // ignore: avoid_print
    print('EXPENSES BY BRANCH: 1003=$b3Exp 1004=$b4Exp unassigned=$unassigned');
    expect(_r(b3.expenses), _r(b3Exp), reason: 'مصروفات الفرع 1003');
    expect(_r(b4.expenses), _r(b4Exp), reason: 'مصروفات الفرع 1004');
    expect(_r(b3.expenses + b4.expenses + unassigned), _r(all.expenses),
        reason: 'مصروفات الفروع + غير المسند = الإجمالي');

    // ٥) تصنيف ABC + الرواكد + الصلاحيات القريبة + الحركة
    final topRaw = ((raw['top'] as List?) ?? const []).whereType<Map>().toList();
    expect(all.top.length, topRaw.length, reason: 'عدد الأصناف في التقرير');
    expect(all.top.where((p) => p.cls == 'A').length, (topRaw.length * 0.2).ceil(), reason: 'عدد أصناف A');
    expect(all.dead.length, ((raw['dead'] as List?) ?? const []).length, reason: 'الرواكد');
    expect(all.expiry.length, ((raw['expiry'] as List?) ?? const []).length, reason: 'الصلاحيات القريبة');
    expect(all.movements.length, ((raw['movements'] as List?) ?? const []).length, reason: 'حركة المخزون');
    final deadRaw = ((raw['dead'] as List?) ?? const []).whereType<Map>().toList();
    for (var i = 0; i < all.dead.length && i < deadRaw.length; i++) {
      expect(_r(all.dead[i].stock), _r(((deadRaw[i]['stock'] as num?) ?? 0).toDouble()));
    }
    // ignore: avoid_print
    print('LISTS: top=${all.top.length} A=${all.top.where((p) => p.cls == 'A').length} '
        'dead=${all.dead.length} expiry=${all.expiry.length} movements=${all.movements.length}');

    // ٦) النسخة المحفوظة (أوفلاين) بتدي نفس الأرقام
    final cached = await repo.cached(from: _from, to: _to);
    expect(cached, isNotNull);
    expect(_r(cached!.summary.total), _r(all.summary.total));
    expect(_r(cached.grossProfit), _r(all.grossProfit));
    expect(jsonEncode(cached.toJson()).isNotEmpty, isTrue);

    await db.close();
  });
}
