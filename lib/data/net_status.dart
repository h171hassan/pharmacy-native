import 'dart:async';

/// حالة الاتصال بالسيرفر.
///
/// مفيش بلوجن نت في التطبيق، فبنعرف الحالة من الطلبات نفسها: أي طلب وصل
/// للسيرفر (حتى لو رجّع خطأ منطقي) معناها فيه نت، وأي فشل في الاتصال نفسه
/// معناها مفيش نت. التغيير بيتبعت للمستمعين عشان المزامنة تشتغل فورًا لما
/// النت يرجع.
class NetStatus {
  NetStatus._();

  static final NetStatus instance = NetStatus._();

  bool _online = true;
  bool get online => _online;

  final _controller = StreamController<bool>.broadcast();
  Stream<bool> get changes => _controller.stream;

  void markOnline() {
    if (_online) return;
    _online = true;
    _controller.add(true);
  }

  void markOffline() {
    if (!_online) return;
    _online = false;
    _controller.add(false);
  }

  /// للاختبارات: إرجاع الحالة الافتراضية.
  void reset() => _online = true;
}
