import 'dart:io';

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
      final current = await currentVersion();
      if (!isNewer(info.label, current)) return null;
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
    return UpdateInfo(
      version: version,
      build: int.tryParse('${block['version_code'] ?? block['build'] ?? ''}'),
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

  /// أندرويد: تنزيل داخل التطبيق ثم فتح المثبّت.
  /// ويندوز: فتح لينك التنزيل في المتصفح.
  Future<String> download(UpdateInfo info) async {
    if (info.url.isEmpty) return tr('مفيش لينك تنزيل للتحديث');
    if (_os == 'windows') {
      final ok = await launchUrl(Uri.parse(info.url), mode: LaunchMode.externalApplication);
      return ok ? tr('اتفتح لينك التنزيل في المتصفح') : tr('مش قادر أفتح لينك التنزيل');
    }
    final result = await AppUpdater.startDownload(info.url);
    return result;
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
