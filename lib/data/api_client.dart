import '../app/app_config.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'net_status.dart';
import 'update_service.dart';

import 'storage.dart';

import 'models.dart';
import '../app/i18n.dart';

/// خطأ من الـAPI — الرسالة جاهزة للعرض للمستخدم بالعربي.
class ApiException implements Exception {
  ApiException(
    this.message, {
    this.code = '',
    this.status = 0,
    this.data = const {},
  });

  final String message;
  final String code;
  final int status;
  final Map<String, dynamic> data;

  bool get isNetwork => status == 0;
  bool get needsDeviceActivation => code == 'device_activation_required';

  LicenseStatus? get license => data['license'] is Map
      ? LicenseStatus.fromJson((data['license'] as Map).cast<String, dynamic>())
      : null;

  @override
  String toString() => message;
}

/// عميل الـAPI بتاع نظام الصيدلية — نفس المسارات اللي الواجهة الحالية بتستخدمها.
///
/// كل طلب بيبعت هيدر `x-device-id` = معرّف التثبيت، ولازم يفضل ثابت بعد التفعيل
/// وإلا السيرفر بيرد 403 `device_activation_required`.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.deviceId,
    this.tenantSlug = '',
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final String deviceId;
  final String tenantSlug;
  final http.Client _http;

  /// بيبني عميل بالجلسة المحفوظة على الجهاز (نفس اللي التطبيق بيدخل بيه).
  static Future<ApiClient> fromSettings() async {
    final s = await AppSettings.load();
    return ApiClient(
      baseUrl: s.serverUrl,
      deviceId: s.installId,
      tenantSlug: s.tenantSlug,
    )..sessionCookie = s.sessionCookie;
  }

  /// كوكي الجلسة (pharm_session) — بيتخزن على الجهاز وبيتبعت في كل طلب.
  String? sessionCookie;

  /// بيتنادى لما السيرفر يرجّع Set-Cookie جديد (بيجدّد الجلسة مع أي طلب) —
  /// عشان النسخة المحدثة تتخزن على الجهاز فورًا.
  void Function(String cookie)? onSessionCookie;

  /// العنوان الافتراضي — معرّف في مكان واحد بس (`AppConfig`).
  static String get defaultBaseUrl => AppConfig.baseUrl;
  static const Duration _timeout = Duration(seconds: 30);

  Uri _uri(
    String path, {
    Map<String, String>? query,
    bool includeTenant = true,
  }) {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    // المسار ممكن ييجي ومعاه باراميترز جاهزة (زي /api/reports?from=..&to=..)
    // فلازم ندمجها مع باراميترز المستأجر بدل ما نستبدلها.
    final parts = path.split('?');
    final params = <String, String>{...?query};
    if (parts.length > 1 && parts[1].isNotEmpty) {
      for (final pair in parts[1].split('&')) {
        if (pair.isEmpty) continue;
        final kv = pair.split('=');
        params[Uri.decodeQueryComponent(kv.first)] = kv.length > 1
            ? Uri.decodeQueryComponent(kv.sublist(1).join('='))
            : '';
      }
    }
    if (includeTenant && tenantSlug.isNotEmpty) params['t'] = tenantSlug;
    return Uri.parse('$base${parts.first}')
        .replace(queryParameters: params.isEmpty ? null : params);
  }

  /// تنزيل ملف من السيرفر (CSV/JSON) بنفس جلسة التطبيق (كوكي `pharm_session`).
  /// بيرجّع البايتس واسم الملف من `content-disposition` لو موجود.
  /// غير 200 → ApiException بنص السيرفر زي باقي الطلبات.
  Future<({Uint8List bytes, String filename, String contentType})> getFile(
    String path, {
    Duration? timeout,
  }) async {
    final headers = <String, String>{
      'accept': '*/*',
      'x-device-id': deviceId,
      if (UpdateService.currentCode > 0) 'x-app-code': '${UpdateService.currentCode}',
      if ((sessionCookie ?? '').isNotEmpty) 'cookie': 'pharm_session=$sessionCookie',
    };
    final uri = _uri(path);
    http.Response res;
    try {
      res = await _http.get(uri, headers: headers).timeout(timeout ?? _timeout);
    } catch (_) {
      NetStatus.instance.markOffline();
      throw ApiException(tr('تعذر الاتصال بالخادم. اتأكد من الإنترنت وحاول تاني.'), code: 'network');
    }
    NetStatus.instance.markOnline();
    _captureCookie(res);
    UpdateService.captureHeaders(res.headers);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      String message = tr('تعذر تنزيل الملف');
      try {
        final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        message = (body['error'] ?? body['message'] ?? message).toString();
      } catch (_) {
        if (res.bodyBytes.isNotEmpty && res.bodyBytes.length < 400) {
          message = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
        }
      }
      throw ApiException(message, status: res.statusCode);
    }
    final disposition = res.headers['content-disposition'] ?? '';
    final match = RegExp(r'filename\*?=(?:UTF-8\x27\x27)?\"?([^\";]+)').firstMatch(disposition);
    final name = match?.group(1)?.trim() ?? path.split('/').last.split('?').first;
    return (
      bytes: res.bodyBytes,
      filename: name.isEmpty ? 'export' : name,
      contentType: res.headers['content-type'] ?? 'application/octet-stream',
    );
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool withSession = true,
    bool includeTenant = true,
    Duration? timeout,
  }) async {
    final limit = timeout ?? _timeout;
    final headers = <String, String>{
      'content-type': 'application/json; charset=utf-8',
      'accept': 'application/json',
      'x-device-id': deviceId,
      // رقم نسختنا — السيرفر بيقارنه بالـmin_code ويعلن التحديث في الهيدرز.
      if (UpdateService.currentCode > 0)
        'x-app-code': '${UpdateService.currentCode}',
    };
    final cookie = sessionCookie;
    if (withSession && cookie != null && cookie.isNotEmpty) {
      headers['cookie'] = 'pharm_session=$cookie';
    }

    http.Response res;
    try {
      final uri = _uri(path, query: query, includeTenant: includeTenant);
      final payload = body == null ? null : jsonEncode(body);
      switch (method) {
        case 'GET':
          res = await _http.get(uri, headers: headers).timeout(limit);
        case 'PATCH':
          res = await _http
              .patch(uri, headers: headers, body: payload)
              .timeout(limit);
        case 'PUT':
          res = await _http
              .put(uri, headers: headers, body: payload)
              .timeout(limit);
        case 'DELETE':
          res = await _http
              .delete(uri, headers: headers, body: payload)
              .timeout(limit);
        default:
          res = await _http
              .post(uri, headers: headers, body: payload ?? '{}')
              .timeout(limit);
      }
    } catch (_) {
      // فشل الاتصال نفسه (مفيش نت أو السيرفر مش واصل). السيرفر بيرد أحيانًا
      // في ٤ ثواني (bootstrap)، فبنحاول مرة تانية قبل ما نعرض بانر «تعذر الاتصال».
      try {
        await Future<void>.delayed(const Duration(seconds: 1));
        final uri = _uri(path, query: query, includeTenant: includeTenant);
        final payload = body == null ? null : jsonEncode(body);
        switch (method) {
          case 'GET':
            res = await _http.get(uri, headers: headers).timeout(limit);
          case 'PATCH':
            res = await _http.patch(uri, headers: headers, body: payload).timeout(limit);
          case 'PUT':
            res = await _http.put(uri, headers: headers, body: payload).timeout(limit);
          case 'DELETE':
            res = await _http.delete(uri, headers: headers, body: payload).timeout(limit);
          default:
            res = await _http.post(uri, headers: headers, body: payload ?? '{}').timeout(limit);
        }
      } catch (_) {
        NetStatus.instance.markOffline();
        throw ApiException(
          tr('تعذر الاتصال بالخادم. اتأكد من الإنترنت وحاول تاني.'),
          code: 'network',
        );
      }
    }
    // أي رد من السيرفر — حتى لو خطأ منطقي — معناه الاتصال شغال.
    NetStatus.instance.markOnline();

    _captureCookie(res);
    // أي رد ممكن يحمل إعلان تحديث — بنقراه فورًا.
    UpdateService.captureHeaders(res.headers);

    // D1 بيتأخر في القراءة بعد الكتابة: لو كتابة رجّعت 404 بنعيدها مرة واحدة
    // بعد ثانية قبل ما نعرض خطأ للمستخدم.
    if (res.statusCode == 404 && method != 'GET') {
      await Future<void>.delayed(const Duration(seconds: 1));
      try {
        final uri = _uri(path, query: query, includeTenant: includeTenant);
        final payload = body == null ? null : jsonEncode(body);
        if (method == 'PATCH') {
          res = await _http
              .patch(uri, headers: headers, body: payload)
              .timeout(limit);
        } else if (method == 'PUT') {
          res = await _http
              .put(uri, headers: headers, body: payload)
              .timeout(limit);
        } else if (method == 'DELETE') {
          res = await _http
              .delete(uri, headers: headers, body: payload)
              .timeout(limit);
        } else {
          res = await _http
              .post(uri, headers: headers, body: payload ?? '{}')
              .timeout(limit);
        }
        _captureCookie(res);
      } catch (_) {
        // لو المحاولة التانية فشلت، بنكمل بالرد الأول.
      }
    }

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is Map) {
        data = decoded.cast<String, dynamic>();
      } else if (decoded is List) {
        // مسار بيرجّع مصفوفة على طول — بنغلّفها عشان الكود يقراها زي rows.
        data = <String, dynamic>{'rows': decoded};
      } else {
        data = <String, dynamic>{};
      }
    } catch (_) {
      data = <String, dynamic>{};
    }

    // 2xx من غير `ok` صريحة = نجاح. بعض المسارات بترجّع المصفوفة على طول
    // أو {rows: [...]} من غير `ok`، وكانت بتتحوّل لخطأ والتطبيق يفتكرها فاضية.
    final success = res.statusCode >= 200 && res.statusCode < 300;
    if (data['ok'] == true ||
        (success && data['ok'] != false && data['error'] == null)) {
      return data;
    }

    final serverMessage = (data['error'] ?? data['message'] ?? '')
        .toString()
        .trim();
    throw ApiException(
      serverMessage.isNotEmpty
          ? serverMessage
          : trf('خطأ من الخادم ({code})', {'code': res.statusCode}),
      code: (data['code'] ?? '').toString(),
      status: res.statusCode,
      data: data,
    );
  }

  void _captureCookie(http.Response res) {
    final raw = res.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final match = RegExp(r'pharm_session=([^;,\s]+)').firstMatch(raw);
    if (match == null) return;
    final value = match.group(1)!;
    final changed = value != sessionCookie;
    sessionCookie = value;
    if (changed) onSessionCookie?.call(value);
  }

  /// GET /api/license/status
  Future<LicenseStatus> licenseStatus() async {
    final data = await _send('GET', '/api/license/status');
    final lic = data['license'];
    return LicenseStatus.fromJson(
      lic is Map ? lic.cast<String, dynamic>() : data,
    );
  }

  /// POST /api/license/activate — المفتاح الكامل (PHARM2...) + معرّف التثبيت.
  Future<LicenseStatus> activate({
    required String licenseKey,
    required String deviceName,
  }) async {
    Map<String, dynamic> data;
    try {
      data = await _send(
        'POST',
        '/api/license/activate',
        body: {
          'license_key': licenseKey,
          'install_id': deviceId,
          'device_name': deviceName,
          if (tenantSlug.isNotEmpty) 'tenant_slug': tenantSlug,
        },
      );
    } on ApiException catch (e) {
      // رفض صريح من السيرفر (403 حد الأجهزة، 402 اشتراك منتهي، 401 محتاج رابط
      // الصيدلية...). السيرفر بيحط السبب في `error` النصي مش في `code`، فبنعرض
      // نصه زي ما هو. الرفض ده مايتحولش لنجاح أبدًا — جهاز تاني ممكن يكون مفعّل
      // على نفس الصيدلية، وده مش معناه إن الجهاز ده اتفعّل.
      throw ApiException(
        e.message,
        code: e.code,
        status: e.status,
        data: e.data,
      );
    }

    final lic = data['license'];
    final parsed = LicenseStatus.fromJson(
      lic is Map
          ? {
              ...lic.cast<String, dynamic>(),
              // حد الأجهزة بييجي في جسم الرد نفسه — بنعرضه للمستخدم.
              if (data['activations'] != null)
                'activations': data['activations'],
              if (data['max_devices'] != null)
                'max_devices': data['max_devices'],
            }
          : data,
    );
    if (parsed.deviceReady) return parsed;

    // رد 200 بس الترخيص مش جاهز: بنتأكد من حالة الترخيص الرسمية (نفس المصدر
    // اللي التشغيل بيقرر بيه) قبل ما نقول إن التفعيل فشل.
    LicenseStatus? fresh;
    try {
      fresh = await licenseStatus();
    } catch (_) {
      // السؤال فشل — بنكمل بالرد الأول.
    }
    if (fresh != null && fresh.deviceReady) return fresh;

    final reason = (fresh?.gateReason ?? '').trim();
    final fallback = parsed.gateReason.trim();
    throw ApiException(
      reason.isNotEmpty ? reason : fallback,
      code: 'activation_incomplete',
      data: data,
    );
  }

  /// POST /api/login — بريد وكلمة مرور.
  Future<Map<String, dynamic>> loginPassword({
    required String email,
    required String password,
  }) async {
    final res = await _send(
      'POST',
      '/api/login',
      body: {'email': email.trim(), 'password': password},
      withSession: false,
    );
    _captureSessionToken(res);
    return res;
  }

  /// POST /api/login/pin — دخول سريع بـPIN بدل كلمة السر.
  Future<Map<String, dynamic>> loginPin({
    required String email,
    required String pin,
  }) async {
    final res = await _send(
      'POST',
      '/api/login/pin',
      body: {'email': email.trim(), 'pin': pin.trim()},
      withSession: false,
    );
    _captureSessionToken(res);
    return res;
  }

  /// توكن الجلسة من جسم الرد (`session_token`) — السيرفر بيرجّعه مع الدخول،
  /// وبيتبعت بعدها ككوكي `pharm_session` (مفيش Bearer).
  void _captureSessionToken(Map<String, dynamic> res) {
    final token = (res['session_token'] ?? res['token'] ?? '')
        .toString()
        .trim();
    if (token.isEmpty) return;
    if (token == sessionCookie) return;
    sessionCookie = token;
    onSessionCookie?.call(token);
  }

  /// GET /api/bootstrap — بيانات الجلسة الكاملة بعد الدخول.
  Future<Map<String, dynamic>> bootstrap() => _send('GET', '/api/bootstrap');

  /// طلب خام لأي مسار — بتستخدمه طبقة المزامنة (POST/PUT/DELETE).
  Future<Map<String, dynamic>> raw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    Duration? timeout,
    bool includeTenant = true,
  }) => _send(
    method,
    path,
    body: body,
    query: query,
    timeout: timeout,
    includeTenant: includeTenant,
  );

  /// POST /api/logout
  Future<void> logout() async {
    try {
      await _send('POST', '/api/logout', body: const {});
    } catch (_) {
      // الخروج محليًا لازم ينجح حتى لو الشبكة قطعت.
    }
    sessionCookie = null;
  }

  void dispose() => _http.close();
}
