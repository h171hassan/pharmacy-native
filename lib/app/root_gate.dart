import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/account_repository.dart';
import '../data/active_branch.dart';
import '../data/api_client.dart';
import '../data/notification_permissions.dart';
import '../data/platform_owner_repository.dart';
import '../data/pharmacy_code.dart';

import 'dart:io';

import '../data/auto_sync.dart';
import '../data/config_cache.dart';
import '../data/sale_repository.dart';
import '../data/update_service.dart';
import '../data/backup_service.dart';
import 'authenticated_landing.dart';
import 'force_update_screen.dart';
import 'app_prefs.dart';
import 'i18n.dart';
import '../data/catalog_sync.dart';
import '../data/local_db.dart';
import '../data/login_guard.dart';
import 'push_router.dart';
import '../data/push_service.dart';
import 'startup_router.dart';
import '../data/models.dart';
import '../data/storage.dart';
import '../data/sync_engine.dart';
import '../screens/activation_screen.dart';
import '../screens/login_screen.dart';
import '../widgets/common.dart';
import 'theme.dart';

enum _Stage { boot, bootError, activation, login, home, update }

/// بيتحكم في مسار التطبيق: فحص الترخيص ← التفعيل ← الدخول ← الرئيسية.
class RootGate extends StatefulWidget {
  const RootGate({super.key, required this.prefs});

  final AppPrefs prefs;

  /// إشارة عامة: أي شاشة مسحت التفعيل (إعادة التفعيل/تغيير الصيدلية) بتزوّدها،
  /// والمسار هنا بيرجع يقرا الإعدادات من جديد ويقرر: تفعيل ← دخول ← رئيسية.
  static final ValueNotifier<int> restartSignal = ValueNotifier<int>(0);

  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> with WidgetsBindingObserver {
  /// آخر دخول كان دخول مالك عام — بيتصفّر مع الخروج عشان الصفحة ترجع لدخول صيدلية.
  bool _ownerMode = false;
  late AppSettings _settings;
  late ApiClient _api;
  _Stage _stage = _Stage.boot;
  LicenseStatus? _license;
  PullReport? _lastPull;
  SessionUser? _user;
  List<String> _bootstrapKeys = const [];
  String? _gateMessage;
  String? _bootError;
  String? _offlineNote;
  bool _ready = false;

  /// الجلسة انتهت فعلًا (مش أول تشغيل) — الشاشة بتقول كده للمستخدم.
  bool _sessionExpired = false;

  /// وضع المالك قبل الدخول: الترخيص معروض بس مش محفوظ ومش «مفعّل».
  bool _ownerPending = false;
  String _versionLabel = '—';

  /// التحديث الإجباري اللي التطبيق واقف عليه (لو فيه).
  UpdateInfo? _forcedUpdate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RootGate.restartSignal.addListener(_onRestartSignal);
    super.initState();
    _start();
  }

  /// الرجوع للتطبيق = مزامنة فورية في الاتجاهين (تعديلات الموقع تظهر على طول).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _user != null &&
        !_user!.isSuper) {
      AutoSync.instance.syncNow();
    }
  }

  /// إعادة التفعيل من داخل التطبيق: بنقرا الإعدادات تاني (الترخيص اتمسح)
  /// والمسار بيرجع لشاشة التفعيل بدل ما يفضل على شاشة قديمة.
  Future<void> _onRestartSignal() async {
    _user = null;
    _bootstrapKeys = const [];
    _lastPull = null;
    _sessionExpired = false;
    _settings = await AppSettings.load();
    _rebuildApi();
    if (!mounted) return;
    await _checkLicense();
  }

  @override
  void dispose() {
    RootGate.restartSignal.removeListener(_onRestartSignal);
    WidgetsBinding.instance.removeObserver(this);
    AutoSync.instance.stop();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final info = await PackageInfo.fromPlatform();
      _versionLabel = '${info.version} (${info.buildNumber})';
    } catch (_) {
      _versionLabel = '—';
    }
    _settings = await AppSettings.load();
    _user = _settings.userJson == null
        ? null
        : SessionUser.fromUserJson(_settings.userJson!);
    _rebuildApi();
    _ready = true;
    // إجباري: لو السيرفر عنده إصدار أحدث، التطبيق ما بيكملش قبل التحديث.
    if (await _enforceLatestVersion()) return;
    await _checkLicense();
  }

  /// تنظيف محلي عند الفتح: صفوف فواتير وهمية (معلّقة اتقفلت من غير رقم/سطور/
  /// طابور) وتكرار محلي (نفس client_uuid/رقم الفاتورة). مفيش أي أثر على
  /// المخزون أو الدرج — الصفوف دي فاضية أصلًا.
  Future<void> _cleanLocalSales() async {
    try {
      final repo = SaleRepository();
      final phantoms = await repo.purgePhantomSales();
      final dupes = await repo.dedupeLocalSales();
      if (phantoms + dupes > 0) {
        debugPrint('تنظيف محلي: $phantoms وهمية + $dupes مكررة');
      }
    } catch (_) {
      // القاعدة مش متاحة — بنكمّل.
    }
  }

  /// نسخة السيرفر الجديدة = إجباري تحديث + مسح الكاش والإعدادات القديمة.
  ///
  /// بيرجّع true لو التطبيق اتقفل على شاشة التحديث. لو مفيش نت أو السيرفر مش
  /// راجع إصدار، بيرجّع false وبنكمل (صيدلية من غير نت لازم تشتغل).
  Future<bool> _enforceLatestVersion() async {
    try {
      final forced = await UpdateService(api: _api).required();
      if (forced != null) {
        setState(() {
          _forcedUpdate = forced;
          _stage = _Stage.update;
        });
        return true;
      }
      // مفيش تحديث إجباري → نزامن إصدار الإعدادات (بيمسح الكاش القديم لو اتغيّر).
      await ConfigCache.syncWithServer(_api);
    } catch (_) {
      // أي فشل هنا ما يمنعش الفتح.
    }
    return false;
  }

  void _rebuildApi() {
    _api = ApiClient(
      baseUrl: _settings.serverUrl,
      deviceId: _settings.installId,
      tenantSlug: _settings.tenantSlug,
    )..sessionCookie = _settings.sessionCookie;
    // السيرفر بيجدّد الجلسة ٣٠ يوم مع أي استخدام — بنخزن النسخة المحدثة.
    _api.onSessionCookie = (cookie) {
      _settings.saveCookie(cookie);
    };
  }

  /// بيقرا كود الصيدلية وبادئة الباركود من السيرفر ويخزنهم محليًا.
  Future<void> _captureContext() async {
    try {
      final ctx = await _api.raw('GET', '/api/context');
      await PharmacyCode.saveContext(ctx);
    } catch (_) {
      // السيرفر مش راجع context — بنكمل بالكود المحفوظ أو الاحتياطي.
    }
  }

  Future<void> _checkLicense() async {
    setState(() {
      _stage = _Stage.boot;
      _bootError = null;
      _offlineNote = null;
    });
    // المالك العام مالوش tenant slug — الترخيص المحفوظ لوحده كفاية.
    final hasLocalActivation = _settings.licenseJson != null;
    // جهاز مش مفعّل ومفيش صيدلية محددة: مفيش أي حاجة نسأل السيرفر عنها —
    // شاشة التفعيل على طول. (كان بيبعت /api/license/status من غير t=slug
    // ومن غير جلسة، فالسيرفر يرد 401 والتطبيق يقع على شاشة خطأ بدل التفعيل.)
    if (!hasLocalActivation && _settings.tenantSlug.isEmpty) {
      setState(() {
        _gateMessage = null;
        _offlineNote = null;
        _stage = _Stage.activation;
      });
      return;
    }
    try {
      final lic = await _api.licenseStatus();
      _license = lic;
      final decision = StartupRouter.decide(
        hasLocalActivation: hasLocalActivation,
        hasSession: _settings.sessionCookie?.isNotEmpty == true,
        license: lic,
        serverReachable: true,
      );
      if (decision == StartupScreen.activation) {
        setState(() {
          // مفيش رسالة قديمة بتتعلّق على شاشة التفعيل: السبب بيتعرض لحظة
          // المحاولة بس، وإعادة التشغيل بترجع للإرشادات.
          _gateMessage = null;
          _stage = _Stage.activation;
        });
        return;
      }
      if (_settings.sessionCookie != null &&
          _settings.sessionCookie!.isNotEmpty) {
        try {
          final boot = await _api.bootstrap();
          final restoredUser = SessionUser.fromBootstrap(boot);
          if (!restoredUser.isSuper &&
              !LoginGuard.matchesTenant(
                LoginGuard.tenantSlugFromBootstrap(boot),
                _settings.tenantSlug,
              )) {
            await _api.logout();
            await _settings.clearSession();
            _user = null;
            _sessionExpired = false;
            setState(() {
              _offlineNote = LoginGuard.tenantMismatchMessage;
              _stage = _Stage.login;
            });
            return;
          }
          _user = restoredUser;
          if (restoredUser.isSuper) {
            _lastPull = null;
            AutoSync.instance.stop();
            unawaited(PushService.instance.stop());
          } else {
            await ActiveBranch.save(restoredUser.branchId);
            if (_settings.tenantSlug.isNotEmpty) unawaited(_captureContext());
            // صفوف فواتير وهمية (معلّقة اتقفلت من غير رقم/سطور/طابور) بتتشال.
            unawaited(_cleanLocalSales());
            // المزامنة التلقائية لازم تشتغل برضه على الجلسة المستعادة — من
            // غير كده (أول فتح بعد ما التطبيق يتقفل) مفيش سحب فواتير ولا رفع
            // للطابور خالص، وده اللي كان بيخلي فواتير الأجهزة التانية ماتوصلش.
            AutoSync.instance.start(_api);
            _startPush();
            unawaited(_autoBackup());
          }
          _bootstrapKeys = boot.keys.where((k) => k != 'ok').toList();
          setState(() => _stage = _Stage.home);
          return;
        } on ApiException catch (e) {
          if (e.needsDeviceActivation) {
            _license = e.license ?? _license;
            setState(() {
              _gateMessage = e.message;
              _stage = _Stage.activation;
            });
            return;
          }
          // الجلسة انتهت فعلًا (السيرفر بيرفضها) — شاشة دخول بالبريد مليان.
          // مفيش refresh token: الجلسة بتتجدد من نفسها طول ما بتُستخدم.
          await _settings.clearSession();
          _sessionExpired = true;
        }
      }
      setState(() {
        _gateMessage = null;
        _stage = _Stage.login;
      });
    } on ApiException catch (e) {
      final cached = _settings.licenseJson;
      // الجهاز مش مفعّل على السيرفر: شاشة التفعيل مش شاشة خطأ.
      if (e.needsDeviceActivation) {
        _license =
            e.license ??
            (cached != null ? LicenseStatus.fromJson(cached) : null);
        setState(() {
          _gateMessage = e.message;
          _stage = _Stage.activation;
        });
        return;
      }
      if (e.isNetwork) {
        final decision = StartupRouter.decide(
          hasLocalActivation: hasLocalActivation,
          hasSession: _settings.sessionCookie?.isNotEmpty == true,
          license: cached != null ? LicenseStatus.fromJson(cached) : null,
          serverReachable: false,
        );
        if (decision == StartupScreen.activation) {
          setState(() {
            _gateMessage = tr(
              'مفيش اتصال بالخادم. محتاج نت عشان تفعّل الجهاز أول مرة.',
            );
            _stage = _Stage.activation;
          });
          return;
        }
        _license = cached != null ? LicenseStatus.fromJson(cached) : null;
        setState(() {
          _offlineNote = tr(
            'مفيش اتصال بالخادم دلوقتي. الدخول هيتحقق أول ما الشبكة ترجع.',
          );
          _stage = decision == StartupScreen.home ? _Stage.home : _Stage.login;
        });
        return;
      }
      // مش مفعّل: أي خطأ من السيرفر (401 محتاج رابط الصيدلية مثلًا) مش سبب
      // لشاشة خطأ — التفعيل هو المخرج الوحيد، ورسالة السيرفر بتظهر جوه الشاشة.
      if (StartupRouter.decideOnError(hasLocalActivation: hasLocalActivation) ==
          StartupScreen.activation) {
        setState(() {
          _gateMessage = e.message;
          _offlineNote = null;
          _stage = _Stage.activation;
        });
        return;
      }
      setState(() {
        _bootError = e.message;
        _stage = _Stage.bootError;
      });
    } catch (e) {
      if (StartupRouter.decideOnError(hasLocalActivation: hasLocalActivation) ==
          StartupScreen.activation) {
        setState(() {
          _gateMessage = trf('حصل خطأ غير متوقع: {error}', {'error': e});
          _stage = _Stage.activation;
        });
        return;
      }
      setState(() {
        _bootError = trf('حصل خطأ غير متوقع: {error}', {'error': e});
        _stage = _Stage.bootError;
      });
    }
  }

  Future<LicenseStatus> _activate({
    required String licenseKey,
    required String deviceName,
    required String serverUrl,
    required String tenantSlug,
    required bool ownerLicense,
  }) async {
    // الصيدلية بتتحدد مرة واحدة بس: مسارها بيتخزن مع التفعيل وبيستخدم بعد كده.
    await _settings.saveServer(
      url: serverUrl,
      tenant: ownerLicense ? '' : tenantSlug,
      device: deviceName,
    );
    _rebuildApi();
    final lic = await _api.activate(
      licenseKey: licenseKey,
      deviceName: deviceName,
    );
    await _settings.saveLicense(lic);
    final returnedSlug = lic.slug.isNotEmpty
        ? lic.slug
        : (ownerLicense ? '' : tenantSlug);
    if (returnedSlug.isNotEmpty) {
      await _settings.saveServer(tenant: returnedSlug);
      _rebuildApi();
    }
    _license = lic;
    if (mounted) {
      Future.delayed(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        setState(() {
          _gateMessage = null;
          _offlineNote = null;
          _stage = _Stage.login;
        });
      });
    }
    return lic;
  }

  /// «مالك عام»: مفيش مفتاح ترخيص — بنحفظ عنوان السيرفر، ونسجّل حالة الترخيص
  /// اللي السيرفر بيرجّعها (owner/grandfathered)، وبعدها شاشة الدخول.
  Future<void> _ownerContinue({
    required String serverUrl,
    required String deviceName,
  }) async {
    await _settings.saveServer(url: serverUrl, tenant: '', device: deviceName);
    _rebuildApi();
    final lic = await _api.licenseStatus();
    if (!lic.deviceReady) {
      // السيرفر مش بيعتبر النشر owner — منسجّلش حاجة ونقول للمستخدم السبب.
      throw ApiException(
        lic.gateReason.isEmpty
            ? tr('التفعيل محتاج مفتاح ترخيص.')
            : lic.gateReason,
        code: 'owner_not_ready',
      );
    }
    // مفيش كتابة ترخيص ولا كاش «مفعّل» قبل نجاح دخول فعلي: وضع المالك قبل
    // الدخول مش تفعيل. الحالة بتتحفظ بعد الدخول الناجح في [_ownerLogin].
    _license = lic;
    _ownerPending = true;
    // بعد «متابعة للدخول» من تبويب المالك، شاشة الدخول تفتح في وضع المالك —
    // مش دخول صيدلية، ومفيش شارة «مفعّل» قبل تسجيل دخول فعلي.
    _ownerMode = true;
    if (!mounted) return;
    setState(() {
      _gateMessage = null;
      _offlineNote = null;
      _stage = _Stage.login;
    });
  }

  Future<void> _login({
    required String email,
    required String password,
    required String pin,
  }) async {
    try {
      if (pin.isNotEmpty) {
        await _api.loginPin(email: email, pin: pin);
      } else {
        await _api.loginPassword(email: email, password: password);
      }
    } on ApiException catch (e) {
      if (e.status == 401) {
        // رسالة واضحة: غالبًا الحساب مش تابع للصيدلية المفعّلة على الجهاز.
        // وفي وضع PIN الرسالة بتسمّي PIN مش كلمة مرور.
        throw ApiException(
          pin.isNotEmpty ? tr('البريد أو PIN غير صحيح') : LoginGuard.unauthorizedMessage(_settings.tenantSlug),
          code: e.code,
          status: e.status,
          data: e.data,
        );
      }
      rethrow;
    }
    await _settings.saveLastEmail(email);
    await _settings.saveSession(_api.sessionCookie, null);
    try {
      final boot = await _api.bootstrap();
      final user = SessionUser.fromBootstrap(boot);
      // حساب المالك العام لا يتبع صيدلية؛ كل الحسابات العادية تظل مربوطة بترخيص الجهاز.
      final bootSlug = LoginGuard.tenantSlugFromBootstrap(boot);
      if (!user.isSuper &&
          !LoginGuard.matchesTenant(bootSlug, _settings.tenantSlug)) {
        await _api.logout();
        await _settings.clearSession();
        throw ApiException(
          LoginGuard.tenantMismatchMessage,
          code: 'tenant_mismatch',
          status: 403,
        );
      }
      _bootstrapKeys = boot.keys.where((k) => k != 'ok').toList();
      await _settings.saveSession(_api.sessionCookie, user);
      _user = user;
      if (user.isSuper) {
        // المالك العام يدخل على المنصة فقط، ولا يقرأ قاعدة صيدلية محلية.
        _lastPull = null;
        AutoSync.instance.stop();
        await PushService.instance.stop();
      } else {
        await LocalDb.logSession(user);
        if (_settings.tenantSlug.isNotEmpty) unawaited(_captureContext());
        unawaited(_cleanLocalSales());
        await _pullCatalog();
        await ActiveBranch.save(user.branchId);
        AutoSync.instance.start(_api);
        _startPush();
        _autoBackup();
      }
      if (mounted) setState(() {});
      if (!mounted) return;
      setState(() {
        _offlineNote = null;
        _stage = _Stage.home;
      });
      // إذن إشعارات النظام: مرة واحدة بس، ولو رفض مانزنّش عليه.
      unawaited(NotificationPermissions.ensureAskedOnce());
    } on ApiException catch (e) {
      if (e.needsDeviceActivation) {
        _license = e.license ?? _license;
        if (!mounted) return;
        setState(() {
          _gateMessage = e.message;
          _stage = _Stage.activation;
        });
        return;
      }
      rethrow;
    }
  }

  /// إشعارات Push (أندرويد FCM / ويندوز toast) — اختيارية ومابتوقفش التطبيق.
  void _startPush() {
    PushService.instance.start(
      api: _api,
      onOpen: (target) {
        final user = _user;
        if (user == null) return;
        PushRouter.open(
          appNavigatorKey.currentContext ?? context,
          target,
          user: user,
          api: _api,
        );
      },
    );
  }

  /// نسخة احتياطية تلقائية يومية (مرة واحدة في اليوم، بتحتفظ بآخر ٧).
  Future<void> _autoBackup() async {
    try {
      final dbPath = await LocalDb.databasePathForPlatform();
      final service = BackupService(
        databasePath: dbPath,
        backupDir:
            '${File(dbPath).parent.path}${Platform.pathSeparator}backups',
      );
      await service.autoDailyIfNeeded();
    } catch (_) {
      // النسخة التلقائية مش حرجة — لو فشلت المستخدم يقدر يعملها يدويًا.
    }
  }

  /// سحب بيانات النظام (أصناف/تشغيلات/عملاء/موردين) للقاعدة المحلية.
  /// سحب + مصالحة: بيضيف الناقص ويصحح الأرقام من غير ما يمسح الطابور.
  Future<PullReport?> _pullCatalog() async {
    try {
      final reconciled = await CatalogSync(api: _api).reconcile();
      final report = PullReport(
        products: reconciled.products,
        batches: reconciled.batches,
        error: reconciled.ok ? null : reconciled.error,
      );
      _lastPull = report;
      return report;
    } catch (e) {
      _lastPull = PullReport(error: e.toString());
      return _lastPull;
    }
  }

  /// مزامنة: رفع العمليات المعلّقة ثم سحب بيانات النظام.
  Future<String> _sync() async {
    final report = await SyncEngine(api: _api).push();
    final pulled = await _pullCatalog();
    if (pulled != null && pulled.error == null) {
      return '${report.summary} · ${pulled.summary}';
    }
    return report.summary;
  }

  void _onProfileUpdated(AccountProfile profile) {
    final current = _user;
    if (current == null ||
        current.id != profile.id ||
        current.isSuper != profile.isSuper) {
      return;
    }
    final updated = current.copyWithProfile(
      name: profile.name,
      email: profile.email,
      phone: profile.phone,
      avatar: profile.avatar,
    );
    _user = updated;
    unawaited(_settings.saveSession(_api.sessionCookie, updated));
    if (mounted) setState(() {});
  }

  /// دخول المالك العام من صفحة الدخول: عنوان السيرفر + بريد + كلمة مرور أو PIN.
  /// من غير مفتاح ترخيص ومن غير جهاز مفعّل، ومن غير ربط بصيدلية.
  Future<void> _ownerLogin({
    required String serverUrl,
    required String email,
    required String password,
    required String pin,
  }) async {
    final url = serverUrl.trim();
    if (url.isEmpty) {
      throw ApiException(tr('أدخل عنوان السيرفر'), code: 'server_url_required');
    }
    await _settings.saveServer(url: url, tenant: '', device: _settings.deviceName);
    _rebuildApi();
    try {
      // نفس مسار دخول الصيدلية: PIN بيروح لـ/api/login/pin، وكلمة المرور
      // لـ/api/login. قبل كده كان بيعتت password فاضية والـPIN يتجاهل.
      if (pin.isNotEmpty) {
        await _api.loginPin(email: email, pin: pin);
      } else {
        await _api.loginPassword(email: email, password: password);
      }
    } on ApiException catch (e) {
      if (e.status == 401) {
        throw ApiException(
          pin.isNotEmpty ? tr('البريد أو PIN غير صحيح') : tr('البريد أو كلمة المرور غير صحيحة'),
          code: e.code,
          status: e.status,
          data: e.data,
        );
      }
      rethrow;
    }
    final boot = await _api.bootstrap();
    final user = SessionUser.fromBootstrap(boot);
    if (!user.isSuper) {
      await _api.logout();
      await _settings.clearSession();
      throw ApiException(tr('الحساب ده مش حساب مالك عام.'), code: 'not_super');
    }
    _bootstrapKeys = boot.keys.where((k) => k != 'ok').toList();
    await _settings.saveSession(_api.sessionCookie, user);
    // دلوقتي بس — بعد دخول مالك ناجح — بنحفظ حالة الترخيص على الجهاز.
    final ownerLicense = _license;
    if (ownerLicense != null) await _settings.saveLicense(ownerLicense);
    _ownerPending = false;
    _lastPull = null;
    AutoSync.instance.stop();
    await PushService.instance.stop();
    _ownerMode = true;
    _user = user;
    if (!mounted) return;
    setState(() {
      _offlineNote = null;
      _stage = _Stage.home;
    });
  }

  Future<void> _logout() async {
    _ownerMode = false;
    AutoSync.instance.stop();
    await PushService.instance.stop();
    await _api.logout();
    await _settings.clearSession();
    if (!mounted) return;
    setState(() {
      _user = null;
      _bootstrapKeys = const [];
      _stage = _Stage.login;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: PharmColors.primaryOf(context)),
        ),
      );
    }
    switch (_stage) {
      case _Stage.update:
        final forced = _forcedUpdate;
        if (forced == null) return const _BootScreen();
        return ForceUpdateScreen(
          info: forced,
          currentLabel: _versionLabel,
          onRetry: () async {
            setState(() {
              _forcedUpdate = null;
              _stage = _Stage.boot;
            });
            await _start();
          },
        );
      case _Stage.boot:
        return const _BootScreen();
      case _Stage.bootError:
        return _BootErrorScreen(
          message: _bootError ?? tr('مشكلة في الاتصال'),
          onRetry: _checkLicense,
        );
      case _Stage.activation:
        return ActivationScreen(
          settings: _settings,
          reason: _gateMessage,
          onActivate: _activate,
          onOwnerContinue: _ownerContinue,
        );
      case _Stage.login:
        return LoginScreen(
          key: ValueKey('login-$_ownerMode'),
          license: _license,
          initialOwnerMode: _ownerMode,
          ownerPending: _ownerPending,
          initialServerUrl: _settings.serverUrl,
          onOwnerLogin: _ownerLogin,
          offlineNote: _sessionExpired
              ? tr('انتهت الجلسة — سجّل الدخول تاني')
              : _offlineNote,
          initialEmail: _settings.lastEmail,
          sessionExpired: _sessionExpired,
          onLogin: _login,
          // رجوع لاختيار صيدلية تانية من شاشة الدخول (مكانش فيه مخرج خالص).
          onChangePharmacy: () async {
            // تغيير الصيدلية معناه ترخيص الصيدلية القديمة ما بقاش ساري على
            // الجهاز: بنمسحه عشان التشخيص مايقولش «ترخيص محفوظ: نعم».
            await _settings.clearActivation();
            if (!mounted) return;
            setState(() {
              _sessionExpired = false;
              _offlineNote = null;
              _gateMessage = null;
              _license = null;
              _ownerPending = false;
              _stage = _Stage.activation;
            });
          },
        );
      case _Stage.home:
        final user =
            _user ?? const SessionUser(id: 0, name: '', email: '', role: '');
        return AuthenticatedLanding(
          user: user,
          license: _license,
          settings: _settings,
          bootstrapKeys: _bootstrapKeys,
          onLogout: _logout,
          onSync: _sync,
          api: _api,
          pullNote: _lastPull?.error == null
              ? null
              : trf('مش قادر أسحب بيانات النظام: {error}', {
                  'error': _lastPull!.error,
                }),
          prefs: widget.prefs,
          versionLabel: _versionLabel,
          onProfileUpdated: _onProfileUpdated,
          ownerRepository: PlatformOwnerRepository(_api),
          accountRepository: AccountRepository(_api),
        );
    }
  }
}

class _BootScreen extends StatelessWidget {
  const _BootScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BrandMark(size: 84),
            const SizedBox(height: 20),
            Text(
              tr('💊 جاري تحميل الصيدلية...'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: PharmColors.primaryOf(context),
              ),
            ),
            const SizedBox(height: 18),
            const SizedBox(
              height: 26,
              width: 26,
              child: CircularProgressIndicator(strokeWidth: 2.6),
            ),
          ],
        ),
      ),
    );
  }
}

class _BootErrorScreen extends StatelessWidget {
  const _BootErrorScreen({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AuthBackground(
        child: PharmCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_rounded,
                size: 46,
                color: PharmColors.warnOf(context),
              ),
              const SizedBox(height: 12),
              Text(
                tr('تعذر الوصول للنظام'),
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: PharmColors.mutedOf(context),
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: tr('حاول تاني'),
                icon: Icons.refresh_rounded,
                onPressed: onRetry,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
