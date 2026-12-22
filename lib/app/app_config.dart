/// إعدادات ثابتة على مستوى التطبيق.
///
/// عنوان السيرفر في مكان واحد بس. عشان تنقل السيرفر:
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

  /// عناوين قديمة اتخزنت على أجهزة قبل كده.
  ///
  /// لو الجهاز محفوظ عليه واحد منها، بنحدّثه للعنوان الحالي تلقائيًا عند التشغيل؛
  /// أي عنوان تاني (سيرفر خاص بالعميل مثلًا) بنسيبه زي ما هو.
  static const List<String> legacyBaseUrls = [
    _defaultBaseUrl,
    // العنوان القديم — الأجهزة المفعلّة عليه بتترحّل للعنوان الحالي تلقائيًا.
    'https://pharmacy-system.medicalstore-pharmacy.workers.dev',
  ];

  /// هل العنوان ده قديم ومحتاج تحديث؟
  static bool isLegacy(String url) {
    final value = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (value.isEmpty) return true;
    for (final old in legacyBaseUrls) {
      if (value == old.replaceAll(RegExp(r'/+$'), '')) return true;
    }
    return false;
  }

  /// العنوان اللي التطبيق يستخدمه بدل العنوان المحفوظ (لو قديم).
  static String migrate(String savedUrl) => isLegacy(savedUrl) ? baseUrl : savedUrl.trim();
}
