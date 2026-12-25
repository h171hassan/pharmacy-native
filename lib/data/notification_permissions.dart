import 'package:shared_preferences/shared_preferences.dart';

import 'push_service.dart';

/// إذن إشعارات النظام: بيتطلب **مرة واحدة** أول تشغيل، ولو المستخدم رفض
/// مابنزنّش عليه تاني — بيتفتح من «الإعدادات العامة» لو حب.
class NotificationPermissions {
  NotificationPermissions._();

  static const _kAsked = 'notifications_permission_asked';

  /// بترجع true لو الإذن ممنوح (أو النظام مش محتاج إذن).
  static Future<bool> ensureAskedOnce() async {
    final prefs = await SharedPreferences.getInstance();
    final asked = prefs.getBool(_kAsked) ?? false;
    // اتسأل قبل كده؟ مابنزنّش على المستخدم تاني — لو حاب يفعّلها يفتحها
    // من «الإعدادات العامة».
    if (asked) return true;
    final granted = await _request();
    await prefs.setBool(_kAsked, true);
    return granted;
  }

  /// طلب صريح من زرار في الإعدادات (بيتطلب حتى لو اتسأل قبل كده).
  static Future<bool> requestNow() => _request();

  static Future<bool> _request() => PushService.instance.requestPermission();
}
