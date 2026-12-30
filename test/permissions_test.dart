import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/permissions.dart';

/// قرار حسن: المدير يشوف نفس أرقام المالك بالظبط — مفيش حاجة تتقفل عليه.
/// الكاشير والموظف العادي زي ما هما.
void main() {
  const managerAreas = <String, bool Function(String)>{
    'الأرباح': Permissions.seesProfit,
    'قيمة المخزون': Permissions.seesInventoryValue,
    'المصروفات': Permissions.seesExpenses,
    'المحاسبة': Permissions.seesAccounting,
    'مبيعات اليوم': Permissions.seesTodaySales,
    'سجل التدقيق': Permissions.seesAuditLog,
    'نسخة JSON كاملة': Permissions.canExportFullBackup,
  };

  test('المدير = المالك في كل منطقة من الستة (+ النسخة الكاملة)', () {
    for (final e in managerAreas.entries) {
      expect(e.value('manager'), isTrue, reason: 'المدير لازم يشوف ${e.key}');
      expect(e.value('owner'), isTrue, reason: 'المالك لازم يشوف ${e.key}');
      expect(e.value('manager'), e.value('owner'), reason: '${e.key}: نفس النتيجة للاتنين');
    }
  });

  test('الكاشير والموظف العادي مالهمش وصول للأرقام دي', () {
    for (final role in ['cashier', 'pharmacist']) {
      for (final e in managerAreas.entries) {
        expect(e.value(role), isFalse, reason: '$role مايشوفش ${e.key}');
      }
    }
  });

  test('دور غير معروف بيتعامل زي الكاشير (أقل صلاحية)', () {
    for (final e in managerAreas.entries) {
      expect(e.value(''), isFalse);
      expect(e.value('unknown'), isFalse);
    }
  });
}
