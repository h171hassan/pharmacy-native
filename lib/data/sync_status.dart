import 'package:flutter/foundation.dart';

import 'local_db.dart';
import 'net_status.dart';
import '../app/i18n.dart';

/// ملخص حالة المزامنة اللي بيظهر في الشاشة الرئيسية.
///
/// بيتقرأ من الطابور المحلي (outbox) ومن آخر مزامنة ناجحة محفوظة في
/// app_meta، وبيتبعت للمستمعين كل ما يتغير حاجة.
class SyncStatus extends ChangeNotifier {
  SyncStatus._();

  static final SyncStatus instance = SyncStatus._();

  static const _lastOkKey = 'last_sync_ok_at';
  static const _lastErrorKey = 'last_sync_error';

  int pending = 0;
  int failed = 0;
  DateTime? lastSuccessAt;
  String? lastError;
  bool busy = false;
  bool online = true;

  bool get hasIssue =>
      !online || pending > 0 || failed > 0 || (lastError != null && lastError!.isNotEmpty);

  Future<void> refresh() async {
    online = NetStatus.instance.online;
    pending = await LocalDb.pendingOutboxCount();
    failed = await LocalDb.failedOutboxCount();
    final ok = await LocalDb.get(_lastOkKey);
    lastSuccessAt = ok == null ? null : DateTime.tryParse(ok);
    lastError = await LocalDb.get(_lastErrorKey);
    notifyListeners();
  }

  void setBusy(bool value) {
    if (busy == value) return;
    busy = value;
    notifyListeners();
  }

  Future<void> recordSuccess({int pushed = 0}) async {
    lastError = null;
    lastSuccessAt = DateTime.now();
    online = true;
    await LocalDb.set(_lastOkKey, lastSuccessAt!.toIso8601String());
    await LocalDb.set(_lastErrorKey, '');
    await refresh();
  }

  Future<void> recordFailure(String message) async {
    lastError = message;
    await LocalDb.set(_lastErrorKey, message);
    await refresh();
  }

  /// نص قصير للشريط: «آخر مزامنة 4:48 م».
  String get lastSuccessLabel {
    final at = lastSuccessAt;
    if (at == null) return '';
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final m = at.minute.toString().padLeft(2, '0');
    final suffix = at.hour < 12 ? tr('ص') : tr('م');
    return '$h:$m $suffix';
  }
}
