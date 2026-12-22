// بحث دليل الصيدليات الحقيقي — من غير تسجيل دخول.
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/pharmacy_directory.dart';

// عنوان السيرفر: --dart-define=SERVER_URL=... (وPHARM_BASE لسه شغالة للتوافق)
const _base = String.fromEnvironment('SERVER_URL', defaultValue: String.fromEnvironment('PHARM_BASE'));

void main() {
  late PharmacyDirectory dir;
  setUpAll(() => dir = PharmacyDirectory(baseUrl: _base));
  tearDownAll(() => dir.dispose());

  for (final q in ['Test', 'test-pharmacy', 'صيدلية', 'Eman']) {
    test('البحث عن "$q" بيرجع نتايج', () async {
      final result = await dir.search(q);
      // ignore: avoid_print
      print('SEARCH "$q": ${result.items.length} نتيجة ${result.items.map((e) => e.slug).toList()} · error=${result.error}');
      expect(result.error, isNull, reason: 'مفيش خطأ متوقع');
      expect(result.items, isNotEmpty, reason: 'لازم ترجع نتيجة واحدة على الأقل');
      expect(result.items.first.slug, isNotEmpty);
    });
  }

  test('البحث بيشتغل من أول حرف (مفيش شرط ٣ حروف)', () async {
    final result = await dir.search('ص');
    // ignore: avoid_print
    print('SEARCH 1-char: items=${result.items.length} error=${result.error}');
    expect(result.error, isNull);
    expect(result.items, isNotEmpty);
  });

  test('بحث مش موجود بيرجع قائمة فاضية من غير خطأ', () async {
    final result = await dir.search('zzzzzz-مش-موجود');
    // ignore: avoid_print
    print('SEARCH miss: items=${result.items.length} error=${result.error}');
    expect(result.error, isNull);
    expect(result.items, isEmpty);
  });
}
