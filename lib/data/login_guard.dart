import '../app/i18n.dart';

/// قواعد الدخول بعد التفعيل:
/// - الجهاز لازم يكون مفعّل على صيدلية معيّنة (slug محفوظ).
/// - الحساب لازم يكون تابع لنفس الصيدلية.
class LoginGuard {
  static String get tenantMismatchMessage =>
      tr('الحساب ده مش تابع للصيدلية المفعّلة على الجهاز. اتأكد إنك بتدخل بحساب من نفس الصيدلية.');

  /// رسالة الخطأ لما الدخول يرفض بـ401 والجهاز مفعّل على صيدلية.
  static String unauthorizedMessage(String activatedSlug) => activatedSlug.isEmpty
      ? tr('البريد أو كلمة المرور غير صحيحة')
      : trf(
          '{message} (الصيدلية المفعّلة: {slug}). ولو الحساب من نفس الصيدلية يبقى كلمة المرور غير صحيحة.',
          {'message': tenantMismatchMessage, 'slug': activatedSlug});

  /// هل الحساب اللي دخل تابع للصيدلية المفعّلة؟
  static bool matchesTenant(String? bootTenantSlug, String activatedSlug) {
    if (activatedSlug.isEmpty) return true; // ترخيص مالك عام
    final slug = (bootTenantSlug ?? '').trim();
    if (slug.isEmpty) return true; // السيرفر مش بيرجع slug — نعتمد على رفضه هو
    return slug == activatedSlug;
  }

  /// استخراج slug الصيدلية من رد /api/bootstrap.
  static String tenantSlugFromBootstrap(Map<String, dynamic> boot) {
    final tenant = (boot['tenant'] as Map?)?.cast<String, dynamic>();
    return (tenant?['slug'] ?? '').toString();
  }
}
