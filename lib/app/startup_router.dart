import '../data/models.dart';

/// الشاشة اللي التطبيق بيفتح عليها.
enum StartupScreen { activation, login, home, bootError }

/// قرار أول تشغيل — دالة خالصة عشان تتختبر لوحدها.
///
/// القواعد:
/// 1) مفيش تفعيل ناجح محفوظ → شاشة التفعيل دايمًا (حتى لو فيه جلسة قديمة).
/// 2) التفعيل موجود بس الجهاز مش مفعّل على السيرفر → شاشة التفعيل.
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

    // الترخيص لازم يكون سليم *والجهاز مفعّل* — الترخيص لوحده مش كفاية.
    final deviceReady = license.valid && !license.deviceActivationRequired && license.deviceActivated;
    if (!deviceReady) return StartupScreen.activation;

    return hasSession ? StartupScreen.home : StartupScreen.login;
  }
}
