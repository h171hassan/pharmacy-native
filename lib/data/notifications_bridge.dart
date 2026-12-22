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

  Future<void> show({required String title, required String body, int id = 0, String payload = ''}) async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('notify.show',
          {'title': title, 'body': body, 'id': id, 'payload': payload});
    } catch (_) {
      // لو الإشعارات مش متاحة، التنبيه لسه ظاهر جوه التطبيق.
    }
  }

  /// الضغط على إشعار النظام — بترجّع payload التنبيه (زي low:2001).
  void setTapHandler(void Function(String payload) handler) {
    if (!supported) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'notify.tapped') {
        final payload = call.arguments?.toString() ?? '';
        if (payload.isNotEmpty) handler(payload);
      }
      return null;
    });
  }

  /// لو التطبيق اتفتح من إشعار والتطبيق كان مقفول.
  Future<String?> initialPayload() async {
    if (!supported) return null;
    try {
      return await channel.invokeMethod<String>('notify.initial');
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelAll() async {
    if (!supported) return;
    try {
      await channel.invokeMethod<void>('notify.cancelAll');
    } catch (_) {}
  }
}
