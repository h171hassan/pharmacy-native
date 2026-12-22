import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api_client.dart';
import 'local_db.dart';
import '../app/i18n.dart';

/// معلومات تحديث متاحة من السيرفر.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    this.build,
    this.url = '',
    this.notes = '',
    this.mandatory = false,
  });

  final String version;
  final int? build;
  final String url;
  final String notes;
  final bool mandatory;

  String get label => build == null || build == 0 ? version : '$version+$build';
}

/// فحص التحديثات وتنزيلها.
///
/// الـendpoint المتوقع: `GET /api/app/version` ويرجّع
/// `{ok, version, build, url, notes, mandatory}` — ولو مش موجود بنعتبره
/// «مفيش تحديث» من غير ما نزعّل المستخدم.
class UpdateService {
  UpdateService({this.api, this.platform});

  ApiClient? api;

  /// للاختبارات: تثبيت المنصة بدل `Platform.operatingSystem`.
  final String? platform;

  String get _os => platform ?? Platform.operatingSystem;

  static const _dismissedKey = 'update_dismissed_version';

  /// آخر تحديث أعلن عنه السيرفر في الهيدرز — الشريط بيسمع عليه فورًا.
  static final ValueNotifier<UpdateInfo?> latest = ValueNotifier<UpdateInfo?>(null);

  /// هل نعلن تحديث؟ المقارنة بأرقام versionCode (مش نص الاسم).
  /// - نسخة السيرفر مش معروفة أو صفر → مفيش إعلان (fail silent).
  /// - نسختنا مساوية أو أحدث → مفيش إعلان خالص.
  static bool shouldAnnounce(int? latestCode, int currentCode) {
    if (latestCode == null || latestCode <= 0) return false;
    if (currentCode <= 0) return true;
    return latestCode > currentCode;
  }

  /// يقرا versionCode الحالي من الحزمة (package_info_plus) — لا ثوابت ولا pubspec.
  /// الـCI بيحدد versionCode وقت البناء (مثال 1051)، وpubspec ممكن يقول +31 —
  /// فالمرجع هو buildNumber اللي التطبيق المثبّت شايفه.
  static Future<void> ensureCurrentCode({bool force = false}) async {
    if (currentCode > 0 && !force) return;
    try {
      final info = await PackageInfo.fromPlatform();
      currentCode = parseCode(info.buildNumber);
    } catch (_) {
      // مش متاح — نكمل بالرقم اللي عندنا (صفر).
    }
  }

  /// رقم من نص فيه علامات: «1051» أو «+1051» أو «1.18.2+1051» أو «v1051».
  static int parseCode(String? raw) {
    if (raw == null) return 0;
    final text = raw.trim();
    if (text.isEmpty) return 0;
    final direct = int.tryParse(text);
    if (direct != null) return direct;
    final plus = text.split('+');
    if (plus.length > 1) {
      final after = int.tryParse(plus.last.trim());
      if (after != null) return after;
    }
    final digits = RegExp(r'\d+').allMatches(text).map((m) => m.group(0)!).toList();
    if (digits.isEmpty) return 0;
    return int.tryParse(digits.last) ?? 0;
  }

  /// اسم النسخة الحالي للعرض: «1.18.2 (1051)».
  static Future<String> currentLabel() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final code = parseCode(info.buildNumber);
      return code > 0 ? '${info.version} ($code)' : info.version;
    } catch (_) {
      return currentCode > 0 ? '$currentCode' : '';
    }
  }

  /// رقم نسخة التطبيق الحالي (versionCode) — بيتبعت في كل طلب.
  static int currentCode = 0;

  /// يقرا هيدرز أي رد: X-App-Latest-Code / X-App-Latest-Name / X-App-Min-Code.
  static void captureHeaders(Map<String, String> headers, {String? os}) {
    final code = int.tryParse((headers['x-app-latest-code'] ?? '').trim());
    if (code == null || code <= 0) return;
    // نسختنا هي الأحدث → مفيش شريط، ومفيش حاجة مخزنة تفضل ظاهرة.
    if (!shouldAnnounce(code, currentCode)) return;
    final name = (headers['x-app-latest-name'] ?? '').trim();
    final minCode = int.tryParse((headers['x-app-min-code'] ?? '').trim()) ?? 0;
    final info = UpdateInfo(
      version: name.isEmpty ? '$code' : name,
      build: code,
      // السيرفر بيفرض التحديث لما نسختك تقل عن min_code.
      mandatory: minCode > 0 && currentCode > 0 && currentCode < minCode,
    );
    final current = latest.value;
    if (current != null && (current.build ?? 0) >= code && !info.mandatory) return;
    latest.value = info;
  }

  /// نفس الحاجة من جسم bootstrap: `app: {latest_code, latest_name, min_code}`.
  static void captureBootstrap(Map<String, dynamic> res) {
    final app = res['app'];
    if (app is! Map) return;
    final code = int.tryParse('${app['latest_code'] ?? ''}') ?? 0;
    if (code <= 0) return;
    if (!shouldAnnounce(code, currentCode)) return;
    final minCode = int.tryParse('${app['min_code'] ?? ''}') ?? 0;
    latest.value = UpdateInfo(
      version: '${app['latest_name'] ?? code}',
      build: code,
      url: '${app[Platform.operatingSystem == 'windows' ? 'windows_url' : 'android_url'] ?? ''}',
      notes: '${app['notes'] ?? ''}',
      mandatory: minCode > 0 && currentCode > 0 && currentCode < minCode,
    );
  }

  /// بيقارن نسختين زي 1.2.0 / 1.2.0+7.
  static bool isNewer(String candidate, String current) {
    List<int> parts(String v) {
      final clean = v.split('+').first;
      return clean.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
    }

    final a = parts(candidate);
    final b = parts(current);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    // نفس النسخة: نقارن رقم البناء لو موجود.
    final ab = int.tryParse(candidate.split('+').elementAtOrNull(1) ?? '') ?? 0;
    final bb = int.tryParse(current.split('+').elementAtOrNull(1) ?? '') ?? 0;
    return ab > bb;
  }

  /// بيرجّع التحديث لو فيه نسخة أحدث ولسه المستخدم ما قالش «لاحقًا» عليها.
  Future<UpdateInfo?> check({bool respectDismissed = true}) async {
    try {
      final client = api ?? await ApiClient.fromSettings();
      final res = await client.raw('GET', '/api/app/version');
      final info = _parse(res);
      if (info == null) return null;
      await ensureCurrentCode();
      if (!shouldAnnounce(info.build, currentCode)) return null;
      if (respectDismissed) {
        final dismissed = await LocalDb.get(_dismissedKey);
        if (dismissed == info.label) return null;
      }
      return info;
    } catch (_) {
      // مفيش endpoint أو مفيش نت — مفيش تحديث.
      return null;
    }
  }

  /// شكل الرد من `/api/app/version`:
  /// `{ok, android:{version, version_code, url, notes, configured}, windows:{...}}`
  static UpdateInfo? parsePayload(Map<String, dynamic> res, String os) {
    final key = os == 'windows' ? 'windows' : 'android';
    final block = res[key] is Map
        ? Map<String, dynamic>.from(res[key] as Map)
        : (res['app'] is Map ? Map<String, dynamic>.from(res['app'] as Map) : res);
    if (block['configured'] == false) return null;
    final version = '${block['version'] ?? ''}'.trim();
    if (version.isEmpty || version == 'null') return null;
    // رقم النسخة الرقمي شرط: لو ناقص أو مش رقم → مفيش شريط (fail silent).
    final code = parseCode('${block['version_code'] ?? block['build'] ?? ''}');
    if (code <= 0) return null;
    return UpdateInfo(
      version: version,
      build: code,
      url: '${block['url'] ?? block['apk_url'] ?? ''}'.trim(),
      notes: '${block['notes'] ?? ''}'.trim(),
      mandatory: block['mandatory'] == true || '${block['mandatory']}' == '1',
    );
  }

  UpdateInfo? _parse(Map<String, dynamic> res) => parsePayload(res, _os);

  Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.buildNumber.isEmpty ? info.version : '${info.version}+${info.buildNumber}';
  }

  /// «لاحقًا»: مش هيظهر تاني لنفس النسخة.
  Future<void> dismiss(UpdateInfo info) async {
    await LocalDb.set(_dismissedKey, info.label);
  }

  /// فتح لينك التنزيل في المتصفح على المنصتين.
  ///
  /// التنزيل جوه التطبيق كان بيفضل «بيتنزل…» ومبينزلش، فبقى المتصفح
  /// هو المسؤول: بيورّي تقدم حقيقي، ولو فشل بيقول السبب بنفسه.
  Future<String> download(UpdateInfo info) async {
    var target = info.url;
    if (target.isEmpty) {
      try {
        final client = api ?? await ApiClient.fromSettings();
        final base = client.baseUrl.replaceAll(RegExp(r'/+$'), '');
        target = '$base/download/${_os == 'windows' ? 'windows' : 'android'}';
      } catch (_) {
        target = '';
      }
    }
    if (target.isEmpty) return tr('مفيش لينك تنزيل للتحديث');
    try {
      final ok = await launchUrl(Uri.parse(target), mode: LaunchMode.externalApplication);
      return ok ? tr('اتفتح لينك التنزيل في المتصفح — كمّل التنزيل والتثبيت من هناك') : tr('مش قادر أفتح لينك التنزيل');
    } catch (_) {
      return tr('مش قادر أفتح لينك التنزيل');
    }
  }
}

/// جسر أندرويد لتنزيل APK وتشغيل المثبّت (DownloadManager + FileProvider).
class AppUpdater {
  static const _channel = MethodChannel('pharmacy_native/updater');

  /// على ويندوز مفيش تثبيت داخل التطبيق — بنفتح لينك التنزيل في المتصفح.
  static bool get isWindows => Platform.isWindows;

  /// بيرجّع رسالة للمستخدم.
  static Future<String> startDownload(String url) async {
    try {
      final res = await _channel.invokeMethod<String>('downloadAndInstall', {'url': url});
      return res ?? tr('بيتنزل التحديث…');
    } catch (e) {
      return trf('مش قادر أبدأ التنزيل ({error})', {'error': e});
    }
  }

  /// هل الإذن «تثبيت تطبيقات غير معروفة» مفعّل؟
  static Future<bool> canInstall() async {
    try {
      return await _channel.invokeMethod<bool>('canInstallPackages') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// فتح شاشة الإذن للمستخدم.
  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openInstallSettings');
    } catch (_) {
      // الشاشة مش متاحة — الرسالة بتظهر للمستخدم في الواجهة.
    }
  }
}
