/// إعدادات ثابتة على مستوى التطبيق.
///
/// عنوان السيرفر في مكان واحد بس — عنوان الإنتاج. مفيش أي عنوان تاني مكتوب
/// في التطبيق: أي عنوان محفوظ على جهاز قديم بيتحوّل للعنوان الرسمي قبل أي طلب.
///
/// عشان تنقل السيرفر:
///   flutter build apk --release --dart-define=SERVER_URL=https://new-host.example
/// أو غيّر `_defaultBaseUrl` هنا وبس.
class AppConfig {
  const AppConfig._();

  /// القيمة الافتراضية لو مفيش `--dart-define=SERVER_URL`.
  static const String _defaultBaseUrl =
      'https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev';

  /// عنوان السيرفر الفعلي (من الـdart-define أو الافتراضي).
  static const String baseUrl =
      String.fromEnvironment('SERVER_URL', defaultValue: _defaultBaseUrl);

  /// العنوان من غير مسافات ولا سلاش في الآخر — للمقارنة.
  static String normalize(String url) =>
      url.trim().replaceAll(RegExp(r'/+$'), '');

  /// هل العنوان ده محتاج يتبدّل بالعنوان الرسمي؟
  ///
  /// الفاضي محتاج، وأي حاجة مش مطابقة للعنوان الرسمي محتاجة. مفيش قايمة
  /// عناوين قديمة في الكود: العنوان الرسمي هو المرجع الوحيد.
  static bool isLegacy(String url) {
    final value = normalize(url);
    if (value.isEmpty) return true;
    return value != normalize(baseUrl);
  }

  /// العنوان اللي التطبيق يستخدمه بدل العنوان المحفوظ (لو مش هو الرسمي).
  static String migrate(String savedUrl) =>
      isLegacy(savedUrl) ? baseUrl : normalize(savedUrl);
}
