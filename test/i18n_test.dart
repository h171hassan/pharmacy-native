import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/i18n.dart';

void main() {
  tearDown(() => I18n.language = AppLanguage.ar);

  test('الترجمة بترجّع الإنجليزي للنصوص المعروفة والعربي لغيرها', () {
    I18n.language = AppLanguage.en;
    expect(tr('الفروع'), 'Branches');
    expect(tr('تسجيل الدخول'), 'Sign in');
    expect(tr('نص مش في القاموس'), 'نص مش في القاموس');
  });

  test('في العربي كل حاجة تفضل زي ما هي', () {
    I18n.language = AppLanguage.ar;
    expect(tr('الفروع'), 'الفروع');
    expect(tr('تسجيل الدخول'), 'تسجيل الدخول');
  });

  test('الاتجاه بيتغير مع اللغة', () {
    I18n.language = AppLanguage.en;
    expect(I18n.direction, TextDirection.ltr);
    I18n.language = AppLanguage.ar;
    expect(I18n.direction, TextDirection.rtl);
  });

  test('الأرقام: إنجليزي بفواصل لاتينية، عربي بأرقام عربية-هندية', () {
    I18n.language = AppLanguage.en;
    expect(formatNumber(1234567.5, decimals: 2), '1,234,567.50');
    I18n.language = AppLanguage.ar;
    expect(formatNumber(1234), '١,٢٣٤');
  });

  test('التاريخ حسب اللغة', () {
    final d = DateTime(2026, 12, 22, 15, 30);
    I18n.language = AppLanguage.en;
    expect(formatDate(d), '22/12/2026');
    expect(formatDateTime(d), '22/12/2026 15:30');
    I18n.language = AppLanguage.ar;
    expect(formatDate(d), '٢٢/١٢/٢٠٢٦');
    expect(formatDateTime(d), '٢٢/١٢/٢٠٢٦ ١٥:٣٠');
  });

  test('أسماء الشهور بالعربي والإنجليزي', () {
    final d = DateTime(2026, 12, 1);
    I18n.language = AppLanguage.en;
    expect(formatMonth(d), 'December');
    I18n.language = AppLanguage.ar;
    expect(formatMonth(d), 'ديسمبر');
  });
}
