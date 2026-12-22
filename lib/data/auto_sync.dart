import 'dart:async';

import 'api_client.dart';
import 'catalog_sync.dart';
import 'sync_engine.dart';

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
  bool _running = false;
  AutoSyncResult? _last;
  final _controller = StreamController<AutoSyncResult>.broadcast();

  AutoSyncResult? get last => _last;
  Stream<AutoSyncResult> get results => _controller.stream;
  bool get enabled => _api != null;

  static const Duration debounce = Duration(seconds: 2);
  static const Duration periodicEvery = Duration(seconds: 30);

  void start(ApiClient api, {Duration? interval}) {
    _api = api;
    _periodic?.cancel();
    _periodic = Timer.periodic(interval ?? periodicEvery, (_) => pullNow());
  }

  void stop() {
    _api = null;
    _kickTimer?.cancel();
    _periodic?.cancel();
    _periodic = null;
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
      if (report.pushed > 0 || report.failed > 0) _controller.add(result);
      return result;
    } catch (e) {
      final result = AutoSyncResult(at: DateTime.now(), error: e.toString());
      _last = result;
      _controller.add(result);
      return result;
    } finally {
      _running = false;
    }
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
      if (report.products > 0 || report.error != null) _controller.add(result);
      return result;
    } catch (e) {
      final result = AutoSyncResult(at: DateTime.now(), error: e.toString());
      _last = result;
      _controller.add(result);
      return result;
    } finally {
      _running = false;
    }
  }

  /// مزامنة كاملة: رفع ثم سحب.
  Future<AutoSyncResult?> syncNow() async {
    final pushed = await pushNow();
    final pulled = await pullNow();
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
