import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:local_notifier/local_notifier.dart';

import 'api_client.dart';
import '../app/i18n.dart';

/// تنبيه جاي من السيرفر: نوعه ومعرّف الكيان اللي بيتكلم عنه.
///
/// الشكل اللي بنستقبله (أي واحد منهم):
/// - JSON: `{"type":"shortage","id":"58","title":"...","body":"..."}`
/// - نص بسيط: `shortage` أو `shortage:58`
/// - بيانات رسالة FCM (`data`) بنفس المفاتيح.
class PushTarget {
  const PushTarget({required this.type, this.id = '', this.title = '', this.body = ''});

  final String type;
  final String id;
  final String title;
  final String body;

  bool get isEmpty => type.isEmpty;

  static String _str(Object? v) => v == null ? '' : '$v'.trim();

  /// توحيد النوع: حروف صغيرة وشُرَط بدل الشُرَط المائلة.
  static String normalizeType(String raw) =>
      raw.trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_');

  /// قراءة الهدف من نص خام (payload الإشعار).
  static PushTarget? parse(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return null;
    if (text.startsWith('{')) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) return fromData(Map<String, dynamic>.from(decoded));
      } catch (_) {
        // مش JSON سليم — بنكمّل كأنه نص عادي.
      }
    }
    final cut = text.indexOf(':');
    if (cut <= 0) {
      final type = normalizeType(text);
      return type.isEmpty ? null : PushTarget(type: type);
    }
    return PushTarget(type: normalizeType(text.substring(0, cut)), id: text.substring(cut + 1).trim());
  }

  /// قراءة الهدف من خريطة بيانات رسالة FCM.
  static PushTarget? fromData(Map<String, dynamic> data) {
    final type = normalizeType(_str(data['type'] ??
        data['kind'] ??
        data['target'] ??
        data['route'] ??
        data['screen'] ??
        ''));
    if (type.isEmpty) return null;
    return PushTarget(
      type: type,
      id: _str(data['id'] ?? data['entity_id'] ?? data['ref'] ?? data['entity'] ?? ''),
      title: _str(data['title']),
      body: _str(data['body'] ?? data['message'] ?? ''),
    );
  }

  @override
  String toString() => id.isEmpty ? type : '$type:$id';
}

/// معالج رسائل FCM والتطبيق مقفول/في الخلفية.
///
/// الرسائل `data`-only، فإحنا اللي بنعرض الإشعار (بـflutter_local_notifications)
/// عشان نتحكم في العنوان والنص والـdeep link. لازم top-level ومعلّم بـvm:entry-point.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  await PushService.showBackground(message);
}

/// إشعارات Push: أندرويد عبر FCM، وويندوز عبر toast محلي.
///
/// كل حاجة اختيارية: لو `google-services.json` مش موجود أو الإذن مرفوض،
/// التطبيق بيكمل عادي من غير Push (التنبيهات على تليجرام تفضل شغالة).
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  /// endpoint تسجيل توكن الجهاز على السيرفر (بيحدده وكيل السيرفر).
  static const tokenPath = '/api/device-token';

  /// قناة الإشعارات على أندرويد — نفس الاسم اللي في المانيفست.
  static const channelId = 'pharmacy_push';
  static String get channelName => tr('تنبيهات الصيدلية');

  /// endpoint التنبيهات المعلّقة (ويندوز بيسأله كل ٥ دقايق لأن FCM مش بيوصل ويندوز).
  static const pendingPath = '/api/push/pending';

  /// كل قد إيه بنسأل السيرفر على ويندوز.
  static const windowsPollEvery = Duration(minutes: 5);

  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  Timer? _pollTimer;
  final Set<String> _seen = <String>{};

  bool _started = false;
  bool _localReady = false;
  bool _windowsReady = false;
  void Function(PushTarget target)? _onOpen;

  /// هل الـPush شغال على الجهاز ده؟
  bool get isRunning => _started;

  /// للاختبارات بس: بنعلّم الخدمة إنها شغالة من غير ما نلمس بلجينات المنصة.
  @visibleForTesting
  void debugMarkStarted(bool value) => _started = value;

  /// تشغيل الإشعارات بعد الدخول. أي فشل هنا مش بيوقف التطبيق.
  Future<void> start({
    required ApiClient api,
    required void Function(PushTarget target) onOpen,
  }) async {
    if (_started) return;
    _started = true;
    _onOpen = onOpen;
    try {
      if (Platform.isAndroid) {
        await _startAndroid(api);
      } else if (Platform.isWindows) {
        await _startWindows(api);
      }
    } catch (_) {
      // مفيش Push على الجهاز ده — بنكمل عادي.
    }
  }

  Future<void> stop() async {
    _started = false;
    _onOpen = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    if (Platform.isAndroid) {
      try {
        await FirebaseMessaging.instance.deleteToken();
      } catch (_) {}
    }
  }

  // ===== أندرويد =====

  Future<void> _startAndroid(ApiClient api) async {
    // من غير google-services.json التهيئة بترمي — بنسكت ونكمل.
    await Firebase.initializeApp();
    final messaging = FirebaseMessaging.instance;
    try {
      await messaging.requestPermission(alert: true, badge: true, sound: true);
    } catch (_) {}
    await _initLocalNotifications();
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    try {
      final token = await messaging.getToken();
      await uploadToken(api, token);
    } catch (_) {}
    messaging.onTokenRefresh.listen((token) => uploadToken(api, token));

    // إشعار جاي والتطبيق مفتوح: بنعرضه إحنا (FCM مش بيعرضه لوحده).
    FirebaseMessaging.onMessage.listen(_showForeground);
    // المستخدم داس على الإشعار والتطبيق كان في الخلفية.
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final target = PushTarget.fromData(message.data) ??
          PushTarget.parse(message.notification?.body);
      if (target != null) _open(target);
    });
    // التطبيق كان مقفول واتفتح من إشعار محلي عرضناه إحنا (رسالة data-only).
    try {
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) {
        final target = PushTarget.parse(launch?.notificationResponse?.payload);
        // بنستنى الرئيسية تتركب قبل ما نفتح الشاشة.
        if (target != null) Future.delayed(const Duration(seconds: 2), () => _open(target));
      }
    } catch (_) {}
    // التطبيق كان مقفول واتفتح من الإشعار.
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        final target = PushTarget.fromData(initial.data) ??
            PushTarget.parse(initial.notification?.body);
        if (target != null) _open(target);
      }
    } catch (_) {}
  }

  /// إذن إشعارات النظام (أندرويد 13+ — POST_NOTIFICATIONS) على نفس
  /// instance اللي بنعرض بيه الإشعارات، عشان الطلب يروح لنفس القناة.
  Future<bool> requestPermission() async {
    try {
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return true; // مش أندرويد — مفيش إذن مطلوب
      final granted = await android.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return true; // مفيش قناة إشعارات (اختبارات/سطح مكتب) — مش رفض
    }
  }

  Future<void> _initLocalNotifications() async {
    if (_localReady) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    // القناة بتتعمل بدري، لأن FCM بيستخدمها من غير ما يمر على الكود ده.
    try {
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(AndroidNotificationChannel(
        channelId,
        channelName,
        description: tr('نواقص، صلاحية، تحويلات، وفروق عهدة'),
        importance: Importance.high,
      ));
    } catch (_) {}
    await _local.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final target = PushTarget.parse(response.payload);
        if (target != null) _open(target);
      },
    );
    _localReady = true;
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final target = PushTarget.fromData(message.data) ??
        PushTarget.parse(message.notification?.body);
    await showLocal(
      title: PushService.titleOf(message),
      body: PushService.bodyOf(message),
      payload: target?.toString() ?? '',
    );
  }

  /// عنوان الإشعار: من `data` (الرسائل data-only) وبعده `notification`.
  static String titleOf(RemoteMessage message) {
    final fromData = (message.data['title'] ?? '').toString().trim();
    if (fromData.isNotEmpty) return fromData;
    final fromNotification = (message.notification?.title ?? '').toString().trim();
    return fromNotification.isEmpty ? tr('نظام الصيدلية') : fromNotification;
  }

  /// نص الإشعار بنفس المنطق.
  static String bodyOf(RemoteMessage message) {
    final fromData = (message.data['body'] ?? message.data['message'] ?? '').toString().trim();
    if (fromData.isNotEmpty) return fromData;
    return (message.notification?.body ?? '').toString().trim();
  }

  /// عرض إشعار من الـisolate الخلفي (من غير واجهة ولا callbacks).
  static Future<void> showBackground(RemoteMessage message) async {
    try {
      final plugin = FlutterLocalNotificationsPlugin();
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await plugin.initialize(settings: const InitializationSettings(android: android));
      final target = PushTarget.fromData(message.data) ??
          PushTarget.parse(message.notification?.body);
      final details = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: tr('نواقص، صلاحية، تحويلات، وفروق عهدة'),
        importance: Importance.high,
        priority: Priority.high,
      );
      await plugin.show(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: titleOf(message),
        body: bodyOf(message),
        notificationDetails: NotificationDetails(android: details),
        payload: target?.toString() ?? '',
      );
    } catch (_) {
      // مفيش إذن أو مفيش قناة — الإشعار بيتفوت ومش بيوقف التطبيق.
    }
  }

  /// عرض إشعار محلي (أندرويد) — بيستخدمه الـforeground والاختبار.
  Future<void> showLocal({
    required String title,
    required String body,
    String payload = '',
  }) async {
    if (!Platform.isAndroid) {
      await showWindowsToast(title: title, body: body, payload: payload);
      return;
    }
    try {
      await _initLocalNotifications();
      final details = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: tr('نواقص، صلاحية، تحويلات، وفروق عهدة'),
        importance: Importance.high,
        priority: Priority.high,
      );
      await _local.show(
        id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title: title,
        body: body,
        notificationDetails: NotificationDetails(android: details),
        payload: payload,
      );
    } catch (_) {}
  }

  /// تسجيل توكن الجهاز على السيرفر. الفشل مش بيوقف حاجة — بيتعاد مع كل تشغيل.
  Future<bool> uploadToken(ApiClient api, String? token) async {
    final value = (token ?? '').trim();
    if (value.isEmpty) return false;
    try {
      await api.raw('POST', tokenPath, body: {
        'token': value,
        'platform': _platformName,
        'device_id': api.deviceId,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  // ===== ويندوز =====

  Future<void> _startWindowsReady() async {
    if (_windowsReady) return;
    await LocalNotifier.instance.setup(appName: tr('نظام الصيدلية'));
    _windowsReady = true;
  }

  Future<void> _startWindows(ApiClient api) async {
    await _startWindowsReady();
    // FCM مش بيوصل ويندوز: بنسأل السيرفر كل ٥ دقايق عن التنبيهات الجديدة.
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(windowsPollEvery, (_) => pollPending(api));
    // أول سؤال بعد شوية بدل ما نزحم الإقلاع.
    Future.delayed(const Duration(seconds: 20), () {
      if (_started) pollPending(api);
    });
  }

  /// سؤال السيرفر عن التنبيهات المعلّقة (ويندوز). أي فشل بيتجاهل بهدوء.
  Future<List<PushTarget>> pollPending(ApiClient api) async {
    if (!_started) return const [];
    try {
      final res = await api.raw(
        'GET',
        pendingPath,
        query: {'device_id': api.deviceId},
        timeout: const Duration(seconds: 20),
      );
      final fresh = <PushTarget>[];
      for (final target in parsePending(res)) {
        final key = target.toString();
        if (!_seen.add(key)) continue;
        fresh.add(target);
      }
      // منع نمو القائمة من غير حدود.
      if (_seen.length > 200) _seen.removeAll(_seen.take(_seen.length - 200).toList());
      for (final target in fresh) {
        await showWindowsToast(
          title: target.title.isEmpty ? tr('نظام الصيدلية') : target.title,
          body: target.body,
          payload: target.toString(),
        );
      }
      return fresh;
    } catch (_) {
      return const [];
    }
  }

  /// قراءة قائمة التنبيهات من رد السيرفر (أي شكل معتاد).
  static List<PushTarget> parsePending(Map<String, dynamic> res) {
    final raw = res['items'] ?? res['rows'] ?? res['notifications'] ?? res['data'];
    if (raw is! List) return const [];
    final out = <PushTarget>[];
    for (final item in raw) {
      if (item is Map) {
        final target = PushTarget.fromData(Map<String, dynamic>.from(item));
        if (target != null) out.add(target);
      } else if (item is String) {
        final target = PushTarget.parse(item);
        if (target != null) out.add(target);
      }
    }
    return out;
  }

  /// toast محلي على ويندوز — الضغط عليه بيفتح الشاشة بتاعة التنبيه.
  Future<void> showWindowsToast({
    required String title,
    required String body,
    String payload = '',
  }) async {
    if (!Platform.isWindows) return;
    try {
      await _startWindowsReady();
      final notification = LocalNotification(title: title, body: body);
      final target = PushTarget.parse(payload);
      if (target != null) notification.onClick = () => _open(target);
      await notification.show();
    } catch (_) {}
  }

  void _open(PushTarget target) {
    if (target.isEmpty) return;
    _onOpen?.call(target);
  }
}

String get _platformName => Platform.isWindows ? 'windows' : (Platform.isAndroid ? 'android' : 'other');
