import 'dart:io';

import 'package:flutter/services.dart';

/// إشعارات النظام (أندرويد): إذن + عرض إشعار.
///
/// على ويندوز/غيره بيرجع false بهدوء، والتنبيهات بتظهر جوه التطبيق.
class NotificationsBridge {
  const NotificationsBridge({this.channel = const MethodChannel('pharmacy_native/notifications')});

  final MethodChannel channel;

  bool get supported => !Platform.isWindows && Platform.isAndroid;

  /// بيطلب إذن الإشعارات (أندرويد ١٣+). بيرجع true لو الإذن ممنوح.
  Future<bool> requestPermission() async {
    if (!supported) return false;
    try {
      final result = await channel.invokeMethod<bool>('notify.permission');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> show({required String title, required String body, int id = 0}) async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('notify.show', {'title': title, 'body': body, 'id': id});
    } catch (_) {
      // لو الإشعارات مش متاحة، التنبيه لسه ظاهر جوه التطبيق.
    }
  }

  Future<void> cancelAll() async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('notify.cancelAll');
    } catch (_) {}
  }
}
