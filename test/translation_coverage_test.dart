// حارس الترجمة: أي نص عربي في الواجهة لازم يكون ملفوف بـtr()/trf()
// وله ترجمة إنجليزي في القاموس. الاختبار بيفشل لو ناقص أي واحد.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/i18n.dart';

/// مفاتيح القاموس الإنجليزي (بنقراها من المصدر عشان نفحص التغطية كلها).
Set<String> _dictionaryKeys() {
  final src = File('lib/app/strings_en.dart').readAsStringSync();
  return RegExp(r"^  '((?:[^'\\]|\\.)*)':", multiLine: true)
      .allMatches(src)
      .map((m) => m.group(1)!.replaceAll(r"\'", "'"))
      .toSet();
}

bool _hasArabic(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

void main() {
  test('كل نص عربي في الواجهة ملفوف بـtr/trf وله ترجمة', () {
    final dictionary = _dictionaryKeys();
    final missing = <String>[];
    final unwrapped = <String>[];

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('strings_en.dart')) continue;
      final source = entity.readAsStringSync();

      // 1) نصوص عربية جوه tr('...') / trf('...')
      for (final match in RegExp(r"trf?\(\s*'((?:[^'\\]|\\.)*)'").allMatches(source)) {
        final key = match.group(1)!.replaceAll(r"\'", "'");
        if (!_hasArabic(key)) continue;
        if (!dictionary.contains(key)) {
          final line = source.substring(0, match.start).split('\n').length;
          missing.add('${entity.path}:$line → $key');
        }
      }

      // 2) نصوص عربية ظاهرة من غير أي لف (Text('...') أو labelText: '...')
      for (final match in RegExp(r"(?:Text\(|labelText:|hintText:|tooltip:)\s*'((?:[^'\\]|\\.)*)'")
          .allMatches(source)) {
        final text = match.group(1)!;
        if (!_hasArabic(text)) continue;
        final before = source.substring(0, match.start);
        final wrapped = before.endsWith('tr(') || before.endsWith('trf(');
        if (!wrapped) {
          final line = before.split('\n').length;
          unwrapped.add('${entity.path}:$line → $text');
        }
      }
    }

    // ١) صفر نصوص عربية من غير ترجمة إنجليزي — أي واحد جديد بيفشل الاختبار.
    expect(missing, isEmpty, reason: 'نصوص عربية من غير ترجمة إنجليزي:\n${missing.take(20).join('\n')}');

    // ٢) النصوص اللي لسه مش ملفوفة: رقم ثابت بيتناقص كل جولة، وأي زيادة تفشل.
    const unwrappedBudget = 90;
    expect(unwrapped.length, lessThanOrEqualTo(unwrappedBudget),
        reason: 'زاد عدد النصوص غير الملفوفة عن الحد المسموح ($unwrappedBudget):\n${unwrapped.take(20).join('\n')}');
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
