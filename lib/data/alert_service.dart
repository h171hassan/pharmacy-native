import 'package:sqflite/sqflite.dart' hide Batch;

import 'alerts.dart';
import 'auto_sync.dart';
import 'local_db.dart';
import 'notifications_bridge.dart';
import 'product_models.dart';
import 'stock_math.dart';

/// بيجمع بيانات التنبيهات من القاعدة المحلية ويحوّلها لإشعارات.
class AlertService {
  AlertService({this.db, this.store, NotificationsBridge? bridge, this.notificationsEnabled = false})
      : _bridge = bridge ?? const NotificationsBridge();

  Database? db;
  AlertStore? store;
  final NotificationsBridge _bridge;
  bool notificationsEnabled;

  Future<Database?> get _database async => db ?? await LocalDb.instance();

  Future<AlertStore> get _alerts async => store ??= await AlertStore.load();

  /// بيبني التنبيهات الحالية من المخزون والصلاحيات وفرق الوردية وفشل المزامنة.
  Future<List<AppAlert>> current({DateTime? today}) async {
    final db = await _database;
    if (db == null) return const [];
    final now = today ?? DateTime.now();
    final products = (await db.query('products', where: 'is_active = 1')).map(Product.fromDb).toList();
    final batches = (await db.query('batches')).map(Batch.fromDb).toList();

    final byProduct = <int, List<Batch>>{};
    for (final batch in batches) {
      byProduct.putIfAbsent(batch.productId, () => []).add(batch);
    }

    final lowStock = <({int id, String name, double stock, int minStock})>[];
    final nearExpiry = <({int id, String name, String batch, String expiry, int daysLeft})>[];
    for (final product in products) {
      final own = byProduct[product.id] ?? const <Batch>[];
      final sellable = StockMath.sellableStrips(own.map((b) => b.toLike()));
      if (sellable <= product.minStrips) {
        lowStock.add((id: product.id ?? 0, name: product.name, stock: sellable, minStock: product.minStrips));
      }
      for (final batch in own) {
        final expiry = DateTime.tryParse(batch.expiryDate);
        if (expiry == null || batch.qtyStrips <= 0) continue;
        final days = DateTime(expiry.year, expiry.month, expiry.day)
            .difference(DateTime(now.year, now.month, now.day))
            .inDays;
        if (days < 0 || days > 30) continue;
        nearExpiry.add((id: product.id ?? 0, name: product.name, batch: batch.batchNo, expiry: batch.expiryDate, daysLeft: days));
      }
    }
    nearExpiry.sort((a, b) => a.daysLeft.compareTo(b.daysLeft));

    ({String cashier, double difference})? shiftDiff;
    final closed = await db.query('shifts',
        where: "status = 'closed' AND difference IS NOT NULL", orderBy: 'closed_at DESC', limit: 1);
    if (closed.isNotEmpty) {
      final difference = (closed.first['difference'] as num?)?.toDouble() ?? 0;
      final closedAt = DateTime.tryParse('${closed.first['closed_at']}');
      final isToday = closedAt != null &&
          closedAt.year == now.year &&
          closedAt.month == now.month &&
          closedAt.day == now.day;
      if (isToday) {
        shiftDiff = (cashier: '${closed.first['user_name'] ?? ''}', difference: difference);
      }
    }

    final syncFailures = AutoSync.instance.last?.failed ?? 0;

    return computeAlerts(
      AlertInput(
        lowStock: lowStock,
        nearExpiry: nearExpiry,
        shiftDifference: shiftDiff,
        syncFailures: syncFailures,
      ),
      today: now,
    );
  }

  /// بيجيب التنبيهات، ولو الإشعارات مفعّلة بيبعت الجديد منها كإشعار نظام مرة واحدة.
  Future<List<AppAlert>> refresh({DateTime? today}) async {
    final alerts = await current(today: today);
    if (notificationsEnabled && alerts.isNotEmpty) {
      final store = await _alerts;
      final fresh = store.unseen(alerts);
      if (fresh.isNotEmpty) {
        await _bridge.requestPermission();
        for (var i = 0; i < fresh.length && i < 5; i++) {
          await _bridge.show(
            title: fresh[i].title,
            body: fresh[i].detail,
            id: i + 1,
            // payload بسيط: نوع التنبيه + معرّف الصنف لو موجود
            payload: '${fresh[i].kind.name}:${fresh[i].productId ?? ''}',
          );
        }
        await store.markSeen(fresh);
      }
    }
    return alerts;
  }
}
