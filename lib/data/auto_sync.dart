import 'dart:async';
import '../app/i18n.dart';

import 'api_client.dart';
import 'catalog_sync.dart';
import 'local_db.dart';
import 'net_status.dart';
import 'sync_engine.dart';
import 'sync_status.dart';

/// نتيجة آخر مزامنة تلقائية.
class AutoSyncResult {
  const AutoSyncResult({required this.at, this.pushed = 0, this.failed = 0, this.pulled = 0, this.error});
  final DateTime at;
  final int pushed;
  final int failed;
  final int pulled;
  final String? error;
}

/// مزامنة فورية في الاتجاهين:
/// - بعد أي عملية محلية (بيع، عميل، مصروف، تحويل...) بيتبعت الطابور للسيرفر
///   على طول (مع debounce بسيط عشان كذا عملية ورا بعض مايعملوش زحمة).
/// - وفيه مؤقّت دوري بيسحب بيانات النظام عشان تعديلات الموقع تظهر.
///
/// كل ده بيشتغل بس بعد ما [start] تتنادى من بوابة التطبيق — الاختبارات
/// والوحدات اللي بتستخدم المستودعات مباشرة مش بتتأثر.
class AutoSync {
  AutoSync._();

  static final AutoSync instance = AutoSync._();

  ApiClient? _api;
  Timer? _kickTimer;
  Timer? _periodic;
  Timer? _retry;
  Timer? _probe;
  StreamSubscription<bool>? _netSub;
  bool _running = false;
  AutoSyncResult? _last;
  final _controller = StreamController<AutoSyncResult>.broadcast();

  AutoSyncResult? get last => _last;
  Stream<AutoSyncResult> get results => _controller.stream;
  bool get enabled => _api != null;

  static const Duration debounce = Duration(seconds: 2);
  static const Duration periodicEvery = Duration(seconds: 30);

  /// إعادة محاولة رفع الطابور وهي فيه عمليات معلّقة.
  static const Duration retryEvery = Duration(seconds: 15);

  /// محاولة كشف رجوع النت وهو مفصول.
  static const Duration probeEvery = Duration(seconds: 10);

  void start(ApiClient api, {Duration? interval}) {
    _api = api;
    _periodic?.cancel();
    _periodic = Timer.periodic(interval ?? periodicEvery, (_) => _tick());
    _retry?.cancel();
    _retry = Timer.periodic(retryEvery, (_) => _retryPending());
    _probe?.cancel();
    _probe = Timer.periodic(probeEvery, (_) => _probeNetwork());
    _netSub?.cancel();
    // أول ما النت يرجع: مزامنة كاملة فورًا (رفع الطابور ثم سحب البيانات).
    _netSub = NetStatus.instance.changes.listen((online) {
      if (online) syncNow();
    });
    SyncStatus.instance.refresh();
  }

  void stop() {
    _api = null;
    _kickTimer?.cancel();
    _periodic?.cancel();
    _periodic = null;
    _retry?.cancel();
    _retry = null;
    _probe?.cancel();
    _probe = null;
    _netSub?.cancel();
    _netSub = null;
  }

  /// الدورة الدورية: لو فيه عمليات معلّقة بنرفع الأول، وإلا بنسحب بيانات.
  Future<void> _tick() async {
    final pending = await LocalDb.pendingOutboxCount();
    if (pending > 0) {
      await syncNow();
    } else {
      await pullNow();
    }
  }

  Future<void> _retryPending() async {
    if (_api == null || _running) return;
    if (!NetStatus.instance.online) return;
    final pending = await LocalDb.pendingOutboxCount();
    if (pending == 0) return;
    await pushNow();
  }

  /// نداء خفيف بيثبت إن النت رجع، ووقتها الـlistener بيعمل مزامنة كاملة.
  Future<void> _probeNetwork() async {
    final api = _api;
    if (api == null || _running) return;
    if (NetStatus.instance.online) return;
    try {
      await api.raw('GET', '/api/sales', query: {'limit': '1'});
    } catch (_) {
      // لسه مفصول.
    }
  }

  /// بينادى بعد أي كتابة محلية — بيبعت الطابور بعد ثانيتين هدوء.
  void kick() {
    if (_api == null) return;
    _kickTimer?.cancel();
    _kickTimer = Timer(debounce, pushNow);
  }

  /// رفع الطابور فورًا.
  Future<AutoSyncResult?> pushNow() async {
    final api = _api;
    if (api == null || _running) return _last;
    _running = true;
    try {
      final report = await SyncEngine(api: api).push();
      final result = AutoSyncResult(
        at: DateTime.now(),
        pushed: report.pushed,
        failed: report.failed,
      );
      _last = result;
      if (report.failed == 0) {
        await SyncStatus.instance.recordSuccess(pushed: report.pushed);
      } else {
        final firstError = await _firstOutboxError();
        await SyncStatus.instance
            .recordFailure(firstError ?? trf('فشل مزامنة {count} عملية', {'count': report.failed}));
      }
      if (report.pushed > 0 || report.failed > 0) _controller.add(result);
      return result;
    } catch (e) {
      final result = AutoSyncResult(at: DateTime.now(), error: e.toString());
      _last = result;
      await SyncStatus.instance.recordFailure(e.toString());
      _controller.add(result);
      return result;
    } finally {
      _running = false;
    }
  }

  /// سبب فشل أول عملية معلّقة — بيتعرض في شريط المزامنة.
  Future<String?> _firstOutboxError() async {
    final db = await LocalDb.instance();
    if (db == null) return null;
    final rows = await db.rawQuery(
        "SELECT entity, last_error FROM outbox WHERE status = 'pending' AND COALESCE(last_error,'') <> '' LIMIT 1");
    if (rows.isEmpty) return null;
    final entity = (rows.first['entity'] ?? '').toString();
    final err = (rows.first['last_error'] ?? '').toString();
    return err.isEmpty ? null : '$entity: $err';
  }

  /// سحب بيانات النظام فورًا (أصناف/تشغيلات/عملاء/موردين).
  Future<AutoSyncResult?> pullNow() async {
    final api = _api;
    if (api == null || _running) return _last;
    _running = true;
    try {
      final report = await CatalogSync(api: api).pullAll();
      final result = AutoSyncResult(at: DateTime.now(), pulled: report.products, error: report.error);
      _last = result;
      if (report.error == null) {
        await SyncStatus.instance.recordSuccess(pushed: 0);
      } else {
        await SyncStatus.instance.recordFailure(report.error!);
      }
      if (report.products > 0 || report.error != null) _controller.add(result);
      return result;
    } catch (e) {
      final result = AutoSyncResult(at: DateTime.now(), error: e.toString());
      _last = result;
      await SyncStatus.instance.recordFailure(e.toString());
      _controller.add(result);
      return result;
    } finally {
      _running = false;
    }
  }

  /// مزامنة كاملة: رفع ثم سحب.
  Future<AutoSyncResult?> syncNow() async {
    SyncStatus.instance.setBusy(true);
    final pushed = await pushNow();
    final pulled = await pullNow();
    SyncStatus.instance.setBusy(false);
    if (pushed == null && pulled == null) return null;
    return AutoSyncResult(
      at: DateTime.now(),
      pushed: pushed?.pushed ?? 0,
      failed: pushed?.failed ?? 0,
      pulled: pulled?.pulled ?? 0,
      error: pushed?.error ?? pulled?.error,
    );
  }
}
