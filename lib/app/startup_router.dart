import '../data/models.dart';

/// الشاشة اللي التطبيق بيفتح عليها.
enum StartupScreen { activation, login, home, bootError }

/// قرار أول تشغيل — دالة خالصة عشان تتختبر لوحدها.
///
/// القواعد:
/// 1) مفيش تفعيل ناجح محفوظ → شاشة التفعيل دايمًا (حتى لو فيه جلسة قديمة).
/// 2) التفعيل موجود بس الجهاز مش مفعّل على السيرفر → شاشة التفعيل.
///    (ترخيص المالك/الـgrandfathered مستثنى: بيعدّي من غير تفعيل جهاز.)
/// 3) تفعيل سليم ومفيش جلسة → شاشة الدخول.
/// 4) تفعيل سليم وجلسة → الرئيسية.
class StartupRouter {
  const StartupRouter._();

  static StartupScreen decide({
    required bool hasLocalActivation,
    required bool hasSession,
    required LicenseStatus? license,
    required bool serverReachable,
  }) {
    // أول تشغيل على جهاز جديد: مفيش أي تفعيل محفوظ.
    if (!hasLocalActivation) return StartupScreen.activation;

    if (!serverReachable) {
      // أوفلاين: بنكمل بالتفعيل المحفوظ، والجلسة لو موجودة.
      return hasSession ? StartupScreen.home : StartupScreen.login;
    }

    if (license == null) return StartupScreen.bootError;

    // الترخيص لازم يكون سليم *والجهاز جاهز* — الترخيص لوحده مش كفاية.
    if (!license.deviceReady) return StartupScreen.activation;

    return hasSession ? StartupScreen.home : StartupScreen.login;
  }

  /// لما السيرفر يفشل (401 محتاج رابط الصيدلية، 404، أو أي خطأ): جهاز لسه
  /// متفعلش مالوش شاشة غير التفعيل. شاشة الخطأ للجهاز المفعّل بس.
  static StartupScreen decideOnError({required bool hasLocalActivation}) =>
      hasLocalActivation ? StartupScreen.bootError : StartupScreen.activation;
}
