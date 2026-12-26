import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart' show Database;
import '../app/i18n.dart';

import 'api_client.dart';
import 'catalog_sync.dart';
import 'local_db.dart';
import 'net_status.dart';
import 'sales_sync.dart';
import 'sync_engine.dart';
import 'sync_status.dart';

/// نتيجة آخر مزامنة تلقائية.
class AutoSyncResult {
  const AutoSyncResult(
      {required this.at, this.pushed = 0, this.failed = 0, this.pulled = 0, this.sales = 0, this.error});
  final DateTime at;
  final int pushed;
  final int failed;
  final int pulled;

  /// فواتير/مرتجعات اتسحبت من السيرفر في الدورة دي.
  final int sales;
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

  /// قاعدة بيانات بديلة للاختبارات (الافتراضي `LocalDb.instance()`).
  @visibleForTesting
  static Database? debugDb;
  Timer? _kickTimer;
  Timer? _periodic;
  Timer? _retry;
  Timer? _probe;
  StreamSubscription<bool>? _netSub;
  bool _running = false;

  /// مزامنة شغالة دلوقتي + طلب تاني مستني — عشان رجوع النت وسط مزامنة
  /// مايضيعش، وبرضه مايتعملش كذا مزامنة في نفس اللحظة.
  bool _syncing = false;
  bool _again = false;
  AutoSyncResult? _last;
  final _controller = StreamController<AutoSyncResult>.broadcast();

  AutoSyncResult? get last => _last;
  Stream<AutoSyncResult> get results => _controller.stream;
  bool get enabled => _api != null;

  static const Duration debounce = Duration(seconds: 2);

  /// السحب الدوري للكتالوج: كل ١٠ دقايق بدل ٣٠ ثانية.
  /// الصفوف اللي اتغيرت بس هي اللي بتيجي (سحب تفاضلي)، والحداثة اللي
  /// المستخدم حاسس بيها بتيجي من [pullSoon] — بعد أي تعديل، وأول ما يرجع
  /// للتطبيق، وعند فتح الشاشات المهمة.
  static const Duration periodicEvery = Duration(minutes: 10);

  /// أقل مدة بين سحبين «فوريين» — عشان فتح كذا شاشة ورا بعض مايبقاش كذا طلب.
  static const Duration quickPullGap = Duration(seconds: 20);

  /// إعادة محاولة رفع الطابور وهي فيه عمليات معلّقة.
  static const Duration retryEvery = Duration(seconds: 15);

  /// محاولة كشف رجوع النت وهو مفصول.
  static const Duration probeEvery = Duration(seconds: 10);

  AppLifecycleListener? _lifecycle;

  void start(ApiClient api, {Duration? interval}) {
    _api = api;
    // أول ما المستخدم يرجع للتطبيق: سحب فوري (لو عدّى الحد الأدنى).
    _lifecycle ??= AppLifecycleListener(onResume: () => unawaited(pullSoon()));
    _periodic?.cancel();
    _periodic = Timer.periodic(interval ?? periodicEvery, (_) => _tick());
    _retry?.cancel();
    _retry = Timer.periodic(retryEvery, (_) => _retryPending());
    _probe?.cancel();
    _probe = Timer.periodic(probeEvery, (_) => _probeNetwork());
    _netSub?.cancel();
    // أول ما النت يرجع: رفع أي حاجة معلّقة فورًا (إجباري) ثم مزامنة كاملة.
    _netSub = NetStatus.instance.changes.listen((online) {
      if (online) unawaited(_onReconnect());
    });
    SyncStatus.instance.refresh();
    // فيه عمليات مستنية من آخر مرة؟ تترفع على طول من غير ما نستنى مؤقّت.
    unawaited(_pushIfPending());
  }

  void stop() {
    _lifecycle?.dispose();
    _lifecycle = null;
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

  /// النت رجع: أي عملية معلّقة — حتى اللي فشلت قبل كده — تترفع فورًا.
  Future<void> _onReconnect() async {
    try {
      await LocalDb.requeueFailed();
    } catch (_) {
      // مفيش طابور — بنكمل بالمزامنة العادية.
    }
    await syncNow();
  }

  /// رفع الطابور لو فيه حاجة معلّقة بس.
  Future<void> _pushIfPending() async {
    if (_api == null) return;
    try {
      if (await LocalDb.pendingOutboxCount() > 0) await pushNow();
    } catch (_) {
      // القاعدة لسه بتفتح — المؤقّت هيعوّض.
    }
  }

  DateTime? _lastQuickPull;

  /// سحب فوري «لو محتاج»: بيتندّه بعد أي تعديل ناجح، وأول ما المستخدم يرجع
  /// للتطبيق، وعند فتح شاشة بتقرا بيانات. فيه حد أدنى بين السحبين عشان
  /// مايبقاش في طلب مع كل نقرة.
  Future<void> pullSoon({Duration gap = quickPullGap}) async {
    if (_api == null || _running) return;
    final now = DateTime.now();
    final last = _lastQuickPull;
    if (last != null && now.difference(last) < gap) return;
    _lastQuickPull = now;
    await pullNow();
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
      // بعد أي تعديل ناجح: سحب فوري عشان التغيير يظهر على الأجهزة التانية
      // بنفس سرعة الأول (بدل ما نستنى السحب الدوري).
      if (report.pushed > 0 && report.failed == 0) {
        unawaited(pullSoon(gap: const Duration(seconds: 5)));
      }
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
      // سحب الكتالوج لوحده: لو رمى استثناء مش هيوقف سحب الفواتير.
      PullReport report;
      try {
        report = await CatalogSync(api: api, db: debugDb).pullAll();
      } catch (e) {
        report = PullReport(error: '$e');
      }
      // الفواتير والمرتجعات من السيرفر (عشان فاتورة جهاز تظهر على التاني).
      // بتشتغل دايمًا — حتى لو سحب الكتالوج فشل — عشان شاشة الفواتير
      // ماتفضلش فاضية بسبب خطأ في مسار تاني.
      SalesPullReport? salesReport;
      try {
        // من غير فلتر فرع: شاشة الفواتير بتعرض كل الأجهزة وكل الفروع،
        // والفلترة بالفرع بتخلي فواتير فرع تاني تختفي.
        salesReport = await SalesSync(api: api, db: debugDb).pull();
      } catch (e) {
        salesReport = SalesPullReport(error: '$e');
      }
      final salesError = salesReport.error;
      // أول خطأ بيتعرض في شريط المزامنة (الكود القديم كان بيسجّل نجاح بعد
      // خطأ السحب فيمسحه — ده اللي كان بيخلي المشكلة تبان من غير سبب).
      final error = report.error ?? salesError;
      final result = AutoSyncResult(
        at: DateTime.now(),
        pulled: report.products,
        sales: salesReport.sales + salesReport.returns,
        error: error,
      );
      _last = result;
      if (error == null) {
        await SyncStatus.instance.recordSuccess(pushed: 0);
      } else {
        await SyncStatus.instance.recordFailure(error);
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
  ///
  /// لو فيه مزامنة شغالة، الطلب الجديد بيتسجل ويتنفّذ بعدها — عشان رجوع
  /// النت أو فتح التطبيق وسط مزامنة مايضيّعش.
  Future<AutoSyncResult?> syncNow() async {
    if (_syncing) {
      _again = true;
      return _last;
    }
    _syncing = true;
    try {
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
    } finally {
      _syncing = false;
      if (_again) {
        _again = false;
        unawaited(syncNow());
      }
    }
  }
}
