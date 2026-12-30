/// صلاحيات الشاشات والأرقام المالية.
///
/// قرار حسن (٣٠ ديسمبر): «المدير يشوف كل حاجة، مفيش حاجة تتقفل عليه — المدير
/// يشوف نفس أرقام المالك بالظبط على نفس المسارات والشاشات». الكاشير والموظف
/// العادي زي ما هما.
///
/// المكان ده هو المرجع الوحيد للصلاحيات المرئية، عشان مايبقاش كل شاشة بتقرر
/// لوحدها وتختلف مع التانية.
class Permissions {
  Permissions._();

  /// الأدوار اللي بتشوف الأرقام المالية كلها: المالك والمدير.
  static const Set<String> _fullView = {'owner', 'manager'};

  /// الأرباح (صافي الربح من دفتر الأستاذ).
  static bool seesProfit(String role) => _fullView.contains(role);

  /// قيمة المخزون.
  static bool seesInventoryValue(String role) => _fullView.contains(role);

  /// المصروفات.
  static bool seesExpenses(String role) => _fullView.contains(role);

  /// المحاسبة العامة (دليل الحسابات، ميزان المراجعة، دفتر اليومية).
  static bool seesAccounting(String role) => _fullView.contains(role);

  /// مبيعات اليوم.
  static bool seesTodaySales(String role) => _fullView.contains(role);

  /// سجل التدقيق.
  static bool seesAuditLog(String role) => _fullView.contains(role);

  /// نسخة احتياطية كاملة JSON — كانت للمالك بس، وبقت للمدير كمان.
  static bool canExportFullBackup(String role) => _fullView.contains(role);

  /// الأدوار اللي بتشوف كل الأرقام — للاختبارات وللشاشات اللي بتسأل سؤال عام.
  static bool seesEverything(String role) => _fullView.contains(role);
}
