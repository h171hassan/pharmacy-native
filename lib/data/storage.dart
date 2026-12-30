import '../app/app_config.dart';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'local_db.dart';
import 'models.dart';

/// إعدادات التطبيق المخزنة على الجهاز (تفعيل + جلسة + عنوان الخادم).
class AppSettings {
  AppSettings({
    required this.installId,
    required this.serverUrl,
    required this.tenantSlug,
    required this.deviceName,
    this.sessionCookie,
    this.lastEmail = '',
    this.licenseJson,
    this.userJson,
    this.printerHost = '',
    this.printerPort = 9100,
    this.printerKind = 'system',
    this.printerAddress = '',
    this.printerUsbId = 0,
    this.printerName = '',
    this.printerRaster = false,
    this.barcodeKind = 'keyboard',
    this.barcodeHost = '',
    this.barcodePort = 9101,
    this.barcodeName = '',
    this.barcodeEnter = true,
    this.telegramPromptDismissedOn = '',
    this.telegramLinkPending = false,
    this.lastActivationAttempt = '',
  });

  String installId;
  String serverUrl;
  String tenantSlug;
  String deviceName;
  String? sessionCookie;

  /// آخر بريد دخل بيه — بيملا شاشة الدخول لو الجلسة انتهت.
  String lastEmail;
  Map<String, dynamic>? licenseJson;
  Map<String, dynamic>? userJson;

  /// آخر محاولة تفعيل: مصدرها (محلي/السيرفر) والحالة والرسالة زي ما حصلت.
  /// بتُحفظ عشان لو الجهاز قفل أو التطبيق اتقفل، التفاصيل تفضل موجودة
  /// في شاشة التفعيل بدل ما تضيع.
  String lastActivationAttempt;

  /// إعدادات الطباعة: 'system' أو 'escpos' (طابعة شبكة على host:port).
  String printerHost;
  int printerPort;
  String printerKind;
  String printerAddress;
  int printerUsbId;

  /// اسم طابعة ويندوز المثبتة (للطباعة الخام عبر spooler).
  String printerName;

  /// طباعة الإيصال كصورة بدل نص (لو الطابعة مش بتوصّل الحروف العربية).
  bool printerRaster;

  /// قارئ الباركود: 'keyboard' (USB/بلوتوث بيشتغل زي الكيبورد)،
  /// 'network' (بيقرا على host:port)، 'manual'.
  String barcodeKind;
  String barcodeHost;
  int barcodePort;

  /// اسم/موديل القارئ — للتعريف في الإعدادات.
  String barcodeName;

  /// القارئ بيبعت Enter بعد الكود (بيخلي القراءة تتسجل على طول).
  bool barcodeEnter;

  /// آخر يوم اتقفل فيه تنبيه «اربط تليجرام» («لاحقًا») — بصيغة yyyy-mm-dd.
  String telegramPromptDismissedOn;

  /// المستخدم ضغط «اربط تليجرام» من شاشة التفعيل: بنفتح شاشة الربط أول ما يدخل.
  bool telegramLinkPending;

  static const _kInstallId = 'pharm_install_id';
  static const _kServerUrl = 'pharm_server_url';
  static const _kServerMigrated = 'pharm_server_host_migrated';
  static const _kTenant = 'pharm_tenant_slug';
  static const _kDeviceName = 'pharm_device_name';
  static const _kSession = 'pharm_session_cookie';
  static const _kLastEmail = 'pharm_last_email';
  static const _kLicense = 'pharm_license_cache';
  static const _kUser = 'pharm_user_cache';
  static const _kLastAttempt = 'pharm_last_activation_attempt';
  static const _kPrinterHost = 'pharm_printer_host';
  static const _kPrinterPort = 'pharm_printer_port';
  static const _kPrinterKind = 'pharm_printer_kind';
  static const _kPrinterAddress = 'pharm_printer_address';
  static const _kPrinterUsb = 'pharm_printer_usb';
  static const _kPrinterName = 'pharm_printer_name';
  static const _kPrinterRaster = 'pharm_printer_raster';
  static const _kBarcodeKind = 'pharm_barcode_kind';
  static const _kBarcodeHost = 'pharm_barcode_host';
  static const _kBarcodePort = 'pharm_barcode_port';
  static const _kBarcodeName = 'pharm_barcode_name';
  static const _kBarcodeEnter = 'pharm_barcode_enter';
  static const _kTgPromptDismissed = 'pharm_tg_prompt_dismissed';
  static const _kTgLinkPending = 'pharm_tg_link_pending';

  static Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    var installId = p.getString(_kInstallId) ?? '';
    if (installId.isEmpty) {
      installId = newInstallId();
      await p.setString(_kInstallId, installId);
    }
    Map<String, dynamic>? license;
    Map<String, dynamic>? user;
    try {
      final raw = p.getString(_kLicense);
      if (raw != null) license = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {}
    try {
      final raw = p.getString(_kUser);
      if (raw != null) user = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {}
    // عنوان السيرفر في مكان واحد: أي عنوان محفوظ مش هو العنوان الرسمي بيتبدّل
    // بالرسمي مرة واحدة على الجهاز (كده الأجهزة اللي عليها عنوان قديم بتترحّل
    // من غير ما يبقى في التطبيق عنوان تاني مكتوب). بعد كده العنوان المحفوظ
    // بيفضل زي ما هو، عشان عنوان كتبه المالك بنفسه ما يتمسحش مع كل فتح.
    final savedUrl = p.getString(_kServerUrl) ?? '';
    var serverUrl = savedUrl.trim();
    if (!(p.getBool(_kServerMigrated) ?? false)) {
      serverUrl = AppConfig.migrate(savedUrl);
      await p.setBool(_kServerMigrated, true);
    }
    if (serverUrl.trim().isEmpty) serverUrl = AppConfig.baseUrl;
    if (serverUrl != savedUrl) await p.setString(_kServerUrl, serverUrl);
    return AppSettings(
      installId: installId,
      serverUrl: serverUrl,
      tenantSlug: p.getString(_kTenant) ?? '',
      deviceName: p.getString(_kDeviceName) ?? '',
      sessionCookie: p.getString(_kSession),
      lastEmail: p.getString(_kLastEmail) ?? '',
      lastActivationAttempt: p.getString(_kLastAttempt) ?? '',
      licenseJson: license,
      userJson: user,
      printerHost: p.getString(_kPrinterHost) ?? '',
      printerPort: p.getInt(_kPrinterPort) ?? 9100,
      printerKind: p.getString(_kPrinterKind) ?? 'system',
      printerAddress: p.getString(_kPrinterAddress) ?? '',
      printerUsbId: p.getInt(_kPrinterUsb) ?? 0,
      printerName: p.getString(_kPrinterName) ?? '',
      printerRaster: p.getBool(_kPrinterRaster) ?? false,
      barcodeKind: p.getString(_kBarcodeKind) ?? 'keyboard',
      barcodeHost: p.getString(_kBarcodeHost) ?? '',
      barcodePort: p.getInt(_kBarcodePort) ?? 9101,
      barcodeName: p.getString(_kBarcodeName) ?? '',
      barcodeEnter: p.getBool(_kBarcodeEnter) ?? true,
      telegramPromptDismissedOn: p.getString(_kTgPromptDismissed) ?? '',
      telegramLinkPending: p.getBool(_kTgLinkPending) ?? false,
    );
  }

  Future<void> saveServer({String? url, String? tenant, String? device}) async {
    final p = await SharedPreferences.getInstance();
    if (url != null) {
      serverUrl = url.trim();
      await p.setString(_kServerUrl, serverUrl);
    }
    if (tenant != null) {
      tenantSlug = tenant.trim();
      await p.setString(_kTenant, tenantSlug);
    }
    if (device != null) {
      deviceName = device.trim();
      await p.setString(_kDeviceName, deviceName);
    }
  }

  Future<void> saveBarcode({
    required String kind,
    String? host,
    int? port,
    String? name,
    bool? enter,
  }) async {
    barcodeKind = kind;
    if (host != null) barcodeHost = host.trim();
    if (port != null) barcodePort = port;
    if (name != null) barcodeName = name.trim();
    if (enter != null) barcodeEnter = enter;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kBarcodeKind, barcodeKind);
    await p.setString(_kBarcodeHost, barcodeHost);
    await p.setInt(_kBarcodePort, barcodePort);
    await p.setString(_kBarcodeName, barcodeName);
    await p.setBool(_kBarcodeEnter, barcodeEnter);
  }

  Future<void> savePrinter({
    required String kind,
    String? host,
    int? port,
    String? address,
    int? usbId,
    String? name,
    bool? raster,
  }) async {
    printerKind = kind;
    if (host != null) printerHost = host.trim();
    if (port != null) printerPort = port;
    if (address != null) printerAddress = address.trim();
    if (usbId != null) printerUsbId = usbId;
    if (name != null) printerName = name.trim();
    if (raster != null) printerRaster = raster;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kPrinterKind, printerKind);
    await p.setString(_kPrinterHost, printerHost);
    await p.setInt(_kPrinterPort, printerPort);
    await p.setString(_kPrinterAddress, printerAddress);
    await p.setInt(_kPrinterUsb, printerUsbId);
    await p.setString(_kPrinterName, printerName);
    await p.setBool(_kPrinterRaster, printerRaster);
  }

  /// مفتاح اليوم بصيغة yyyy-mm-dd — أساس إخفاء تنبيه تليجرام لبقية اليوم.
  static String dayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  /// تنبيه ربط تليجرام اتقفل النهارده؟
  bool get telegramPromptDismissedToday => telegramPromptDismissedOn == dayKey();

  /// «لاحقًا» — التنبيه مايظهرش تاني في نفس اليوم.
  Future<void> dismissTelegramPromptToday() async {
    telegramPromptDismissedOn = dayKey();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kTgPromptDismissed, telegramPromptDismissedOn);
  }

  /// علم «هيفتح شاشة الربط بعد الدخول» — بيتحط من شاشة التفعيل.
  Future<void> setTelegramLinkPending(bool value) async {
    telegramLinkPending = value;
    final p = await SharedPreferences.getInstance();
    if (value) {
      await p.setBool(_kTgLinkPending, true);
    } else {
      await p.remove(_kTgLinkPending);
    }
  }

  Future<void> saveLicense(LicenseStatus status) async {
    licenseJson = status.raw;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLicense, jsonEncode(status.raw));
    await LocalDb.saveLicense(status, deviceName: deviceName, tenantSlug: tenantSlug);
  }

  /// يحفظ آخر بريد مستخدم عشان شاشة الدخول تتفتح مليانة.
  Future<void> saveLastEmail(String email) async {
    final clean = email.trim();
    if (clean.isEmpty) return;
    lastEmail = clean;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLastEmail, clean);
  }

  /// بيحدّث الكوكي بس (السيرفر بيجدده مع أي طلب) من غير ما يلمس بيانات المستخدم.
  Future<void> saveCookie(String cookie) async {
    if (cookie.isEmpty) return;
    sessionCookie = cookie;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kSession, cookie);
  }

  Future<void> saveSession(String? cookie, SessionUser? user) async {
    sessionCookie = cookie;
    userJson = user?.raw;
    final p = await SharedPreferences.getInstance();
    if (cookie == null || cookie.isEmpty) {
      await p.remove(_kSession);
    } else {
      await p.setString(_kSession, cookie);
    }
    if (user == null) {
      await p.remove(_kUser);
    } else {
      await p.setString(_kUser, jsonEncode({...user.raw, '_pharmacy': user.pharmacyName}));
    }
  }

  Future<void> clearSession() => saveSession(null, null);

  /// بتحفظ نتيجة آخر محاولة تفعيل (تفاصيل تشخيص، مش سر: مفيش مفتاح ترخيص جواها).
  Future<void> saveActivationAttempt(String text) async {
    lastActivationAttempt = text;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLastAttempt, text);
  }

  /// إعادة التفعيل: بتمسح الترخيص والصيدلية والجلسة من الجهاز (معرّف التثبيت
  /// بيفضل زي ما هو، فالسيرفر بيعرف إنه نفس الجهاز). بعدها التطبيق بيرجع
  /// لشاشة التفعيل زي أول تشغيل — من غير ما يحتاج حذف وإعادة تثبيت.
  Future<void> clearActivation() async {
    licenseJson = null;
    userJson = null;
    sessionCookie = null;
    lastEmail = '';
    // اسم الجهاز والصيدلية بيفضلوا كقيمة مبدئية في شاشة التفعيل: نفس اسم الجهاز
    // معناه إن السيرفر يشوفه نفس الجهاز المسجل (ماياخدش مكان جديد من حد الأجهزة)،
    // والصيدلية تظهر مختارة والمستخدم يقدر يغيّرها.
    final p = await SharedPreferences.getInstance();
    for (final key in const [_kLicense, _kUser, _kSession, _kLastEmail]) {
      await p.remove(key);
    }
    await LocalDb.clearLicenseState();
  }

  /// UUID v4 — معرّف التثبيت الثابت اللي السيرفر بيعرف بيه الجهاز.
  static String newInstallId() {
    final r = Random.secure();
    final bytes = List<int>.generate(16, (_) => r.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
