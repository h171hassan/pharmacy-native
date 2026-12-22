// حارس الترجمة: أي نص عربي في الواجهة لازم يكون ملفوف بـtr()/trf()
// وله ترجمة إنجليزي في القاموس. الاختبار بيفشل لو ناقص أي واحد.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/i18n.dart';
import 'package:pharmacy_native/app/strings_en.dart';

/// مفاتيح القاموس الإنجليزي (بنقراها من المصدر عشان نفحص التغطية كلها).
Set<String> _dictionaryKeys() {
  final src = File('lib/app/strings_en.dart').readAsStringSync();
  return RegExp(r"^  '((?:[^'\\]|\\.)*)':", multiLine: true)
      .allMatches(src)
      .map((m) => m.group(1)!.replaceAll(r"\'", "'"))
      .toSet();
}

bool _hasArabic(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

/// مسار موحّد بشرطة عادية — عشان الاختبار يشتغل على ويندوز وأندرويد/لينكس.
String _posix(String path) => path.replaceAll(r'\', '/');

void main() {
  test('كل نص عربي في الواجهة ملفوف بـtr/trf وله ترجمة', () {
    final dictionary = _dictionaryKeys();
    final missing = <String>[];
    final unwrapped = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = _posix(entity.path);
      if (path.endsWith('strings_en.dart')) continue;
      final source = entity.readAsStringSync();

      // 1) نصوص عربية جوه tr('...') / trf('...')
      for (final match in RegExp(r"trf?\(\s*'((?:[^'\\]|\\.)*)'").allMatches(source)) {
        final key = match.group(1)!.replaceAll(r"\'", "'");
        if (!_hasArabic(key)) continue;
        if (!dictionary.contains(key)) {
          final line = source.substring(0, match.start).split('\n').length;
          missing.add('$path:$line → $key');
        }
      }

      // 2) نصوص عربية ظاهرة من غير أي لف (Text/FieldLabel/labelText/hintText/tooltip)
      for (final match in RegExp(
              r"(?:Text\(|FieldLabel\(|labelText:|hintText:|tooltip:)\s*'((?:[^'\\]|\\.)*)'")
          .allMatches(source)) {
        final text = match.group(1)!;
        if (!_hasArabic(text)) continue;
        final before = source.substring(0, match.start);
        final wrapped = before.endsWith('tr(') || before.endsWith('trf(');
        if (!wrapped) {
          final line = before.split('\n').length;
          unwrapped.add('$path:$line → $text');
        }
      }
    }

    // ١) صفر نصوص عربية من غير ترجمة إنجليزي — أي واحد جديد بيفشل الاختبار.
    expect(missing, isEmpty, reason: 'نصوص عربية من غير ترجمة إنجليزي:\n${missing.take(20).join('\n')}');

    // ٢) صفر نصوص عربية من غير لف — أي نص عربي جديد لازم يتلف بـtr/trf.
    expect(unwrapped, isEmpty,
        reason: 'نصوص عربية في الواجهة مش ملفوفة بـtr/trf:\n${unwrapped.take(20).join('\n')}');
  });

  test('كل نص عربي في lib ملفوف بـtr/trf (ما عدا الإيصال المطبوع وبيانات التنسيق)', () {
    // الإيصال المطبوع للعميل بيفضل عربي، وأسماء الشهور/الأرقام في i18n بيانات تنسيق.
    const skipped = {'lib/app/strings_en.dart', 'lib/data/receipt.dart', 'lib/app/i18n.dart'};
    final leaks = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = _posix(entity.path);
      if (skipped.contains(path)) continue;
      final source = entity.readAsStringSync();
      for (final match in RegExp(r"'((?:[^'\\\n]|\\.)*)'").allMatches(source)) {
        final text = match.group(1)!;
        if (!_hasArabic(text)) continue;
        final before = source.substring(0, match.start);
        final lineStart = before.lastIndexOf('\n') + 1;
        final linePrefix = source.substring(lineStart, match.start);
        if (linePrefix.trimLeft().startsWith('//')) continue;
        if (linePrefix.contains('nameAr:')) continue;
        final lineEnd = source.indexOf('\n', match.end);
        final fullLine = source.substring(
            lineStart, lineEnd < 0 ? source.length : lineEnd);
        if (fullLine.contains('i18n-ignore')) continue;
        final tail = before.trimRight();
        if (tail.endsWith('tr(') || tail.endsWith('trf(') || tail.endsWith('t(')) continue;
        leaks.add('$path:${before.split('\n').length} → $text');
      }
    }

    expect(leaks, isEmpty,
        reason: 'نصوص عربية من غير tr/trf:\n${leaks.take(20).join('\n')}');
  });

  test('مفيش قيمة إنجليزي فيها حروف عربي (نص منسوخ زي ما هو)', () {
    final bad = kEnglishStrings.entries
        .where((e) => RegExp(r'[\u0600-\u06FF]').hasMatch(e.value))
        .map((e) => '${e.key} → ${e.value}')
        .toList();
    expect(bad, isEmpty, reason: 'ترجمات فيها عربي:\n${bad.take(20).join('\n')}');
  });

  test('trf بيستبدل المتغيرات في العربي والإنجليزي', () {
    I18n.setFromCode('ar');
    expect(trf('صرف مرتب {name}؟', {'name': 'أحمد'}), 'صرف مرتب أحمد؟');

    I18n.setFromCode('en');
    expect(trf('صرف مرتب {name}؟', {'name': 'Ahmed'}), "Pay Ahmed's salary?");
    expect(trf('من: {date}', {'date': '2026-12-01'}), 'From: 2026-12-01');

    I18n.setFromCode('ar');
  });
}
