import 'package:flutter/widgets.dart';

import 'strings_en.dart';

/// لغة التطبيق الحالية — بتتغير من الإعدادات وبتتحفظ في AppPrefs.
enum AppLanguage { ar, en }

/// الترجمة: بتشتغل من غير context عشان تقدر تستخدمها في أي مكان.
///
/// [tr] بياخد النص العربي (اللي هو مفتاح القاموس) ويرجّع الإنجليزي لو اللغة
/// إنجليزي والترجمة موجودة؛ غير كده بيرجّع العربي زي ما هو.
class I18n {
  I18n._();

  static AppLanguage language = AppLanguage.ar;

  static bool get isEnglish => language == AppLanguage.en;
  static Locale get locale => isEnglish ? const Locale('en') : const Locale('ar');
  static TextDirection get direction => isEnglish ? TextDirection.ltr : TextDirection.rtl;

  static void setLanguage(AppLanguage value) {
    language = value;
  }

  static void setFromCode(String code) {
    language = code.toLowerCase().startsWith('en') ? AppLanguage.en : AppLanguage.ar;
  }
}

/// ترجمة نص عربي. لو مفيش ترجمة بيرجّع العربي (مش بيرمي ولا بيسيب فراغ).
String tr(String arabic) {
  if (!I18n.isEnglish) return arabic;
  final value = kEnglishStrings[arabic];
  if (value != null && value.isNotEmpty) return value;
  return arabic;
}

/// ترجمة جملة فيها متغيرات: القاموس فيه `{name}` و`{count}` …
/// وبنستبدلها بالقيم بعد الترجمة، فالترتيب والصياغة بيختلفوا حسب اللغة.
String trf(String template, Map<String, Object?> values) {
  var out = tr(template);
  values.forEach((key, value) {
    out = out.replaceAll('{$key}', value == null ? '' : '$value');
  });
  return out;
}

/// نسخة آمنة للـnull.
String? trOrNull(String? arabic) => arabic == null ? null : tr(arabic);

/// أرقام وتواريخ حسب اللغة: إنجليزي = أرقام لاتينية وتاريخ يوم/شهر/سنة،
/// عربي = أرقام عربية-هندية (٠١٢٣) زي ما النظام بيطبع.
String formatNumber(num value, {int decimals = 0}) {
  final text = value.toStringAsFixed(decimals);
  if (I18n.isEnglish) return _groupThousands(text);
  return toArabicDigits(_groupThousands(text));
}

String _groupThousands(String text) {
  final negative = text.startsWith('-');
  final body = negative ? text.substring(1) : text;
  final parts = body.split('.');
  final whole = parts.first;
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) buffer.write(',');
    buffer.write(whole[i]);
  }
  final grouped = parts.length > 1 ? '$buffer.${parts[1]}' : buffer.toString();
  return negative ? '-$grouped' : grouped;
}

const _arabicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

/// بيحوّل الأرقام لعربية-هندية (زي فواتير النظام المطبوعة).
String toArabicDigits(String input) {
  final out = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    final index = ch.codeUnitAt(0) - 0x30;
    out.write(index >= 0 && index <= 9 ? _arabicDigits[index] : ch);
  }
  return out.toString();
}

/// تاريخ بالشكل المناسب للغة: إنجليزي 22/12/2026، عربي ٢٢/١٢/٢٠٢٦.
String formatDate(DateTime value) {
  final text = '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
  return I18n.isEnglish ? text : toArabicDigits(text);
}

/// تاريخ ووقت.
String formatDateTime(DateTime value) {
  final time = '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
  return I18n.isEnglish ? '${formatDate(value)} $time' : '${formatDate(value)} ${toArabicDigits(time)}';
}

/// يوم/شهر بأسماء عربية أو إنجليزية.
const _monthsAr = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];
const _monthsEn = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String formatMonth(DateTime value) =>
    I18n.isEnglish ? _monthsEn[value.month - 1] : _monthsAr[value.month - 1];
