import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/data/alerts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  AppAlert alert(String key, {AlertKind kind = AlertKind.lowStock, int? productId}) => AppAlert(
        key: key,
        kind: kind,
        title: 'تنبيه',
        detail: 'تفاصيل',
        productId: productId,
      );

  test('العداد بيعد الجديد بس، والمقروء بيفضل في القايمة', () async {
    final store = await AlertStore.load();
    final alerts = [alert('low:a'), alert('low:b')];
    expect(store.unreadCount(alerts), 2);

    await store.markRead([alerts.first]);
    expect(store.unreadCount(alerts), 1);
    expect(store.isRead(alerts.first), isTrue);
    expect(store.isRead(alerts.last), isFalse);
  });

  test('تحديد الكل كمقروء بيصفّر العداد', () async {
    final store = await AlertStore.load();
    final alerts = [alert('low:a'), alert('exp:b', kind: AlertKind.nearExpiry)];
    await store.markAllRead(alerts);
    expect(store.unreadCount(alerts), 0);
    expect(store.isRead(alerts[1]), isTrue);
  });

  test('حالة القراءة محفوظة على الجهاز', () async {
    final store = await AlertStore.load();
    await store.markRead([alert('low:a')]);
    final again = await AlertStore.load();
    expect(again.isRead(alert('low:a')), isTrue);
    expect(again.unreadCount([alert('low:a')]), 0);
  });

  test('تنبيه جديد بعد قراءة القديم بيظهر كجديد', () async {
    final store = await AlertStore.load();
    await store.markRead([alert('low:a')]);
    expect(store.unreadCount([alert('low:a'), alert('low:a2')]), 1);
  });

  test('تنبيهات المخزون والصلاحية بتحمل معرّف الصنف عشان تفتح شاشته', () {
    final alerts = computeAlerts(
      AlertInput(
        lowStock: [(id: 2001, name: 'بانادول', stock: 0, minStock: 5)],
        nearExpiry: [(id: 2002, name: 'بروفين', batch: 'B1', expiry: '2026-12-30', daysLeft: 5)],
      ),
      today: DateTime(2026, 12, 22),
    );
    expect(alerts.firstWhere((a) => a.kind == AlertKind.lowStock).productId, 2001);
    expect(alerts.firstWhere((a) => a.kind == AlertKind.nearExpiry).productId, 2002);
  });
}
