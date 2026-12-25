import 'api_client.dart';
import 'delivery_models.dart';
import '../app/i18n.dart';

/// طلبات أونلاين والتوصيل + الروشتات — نفس مسارات الموقع بالحرف:
/// `/api/online-orders` · `/api/online-orders/:id` · `/api/delivery_agents`
/// · `/api/rx-requests` · `/api/rx-requests/:id`.
///
/// الحساب كله على السيرفر (خصم المخزون FEFO، اللغاء بيرجّع المخزون، نقاط
/// الولاء عند التسليم) — التطبيق بيبعت ويقرا، ومابيحسبش حاجة بنفسه.
class DeliveryRepository {
  DeliveryRepository({this.api});

  ApiClient? api;

  Future<ApiClient> _client() async {
    final existing = api ?? await ApiClient.fromSettings();
    api = existing;
    return existing;
  }

  List<Map<String, dynamic>> _rows(Map<String, dynamic> res) {
    final rows = res['rows'];
    if (rows is List) {
      return rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  Future<List<OnlineOrder>> orders() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/online-orders');
    return _rows(res).map(OnlineOrder.fromJson).toList();
  }

  Future<OnlineOrderDetail> order(int id) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/online-orders/$id');
    final raw = res['order'];
    return OnlineOrderDetail.fromJson(raw is Map ? Map<String, dynamic>.from(raw) : res);
  }

  /// إنشاء طلب: بيرجّع (كود الطلب، الإجمالي) زي رد السيرفر.
  Future<({String code, double total})> createOrder({
    required String customerName,
    required String phone,
    String address = '',
    int? branchId,
    double deliveryFee = 0,
    int? agentId,
    String couponCode = '',
    String note = '',
    required List<({int productId, double qtyStrips})> items,
  }) async {
    final client = await _client();
    final res = await client.raw('POST', '/api/online-orders', body: {
      'customer_name': customerName,
      'phone': phone,
      if (address.trim().isNotEmpty) 'address': address.trim(),
      if (branchId != null) 'branch_id': branchId,
      'delivery_fee': deliveryFee,
      if (agentId != null) 'agent_id': agentId,
      if (couponCode.trim().isNotEmpty) 'coupon_code': couponCode.trim(),
      if (note.trim().isNotEmpty) 'note': note.trim(),
      'items': [
        for (final i in items) {'product_id': i.productId, 'qty_strips': i.qtyStrips},
      ],
    });
    final code = (res['code'] ?? '').toString();
    final total = res['total'] is num
        ? (res['total'] as num).toDouble()
        : double.tryParse('${res['total'] ?? ''}'.trim()) ?? 0;
    return (code: code, total: total);
  }

  Future<void> setOrderStatus({required int id, required String status, int? agentId}) async {
    final client = await _client();
    await client.raw('PUT', '/api/online-orders/$id', body: {
      'status': status,
      'agent_id': agentId,
    });
  }

  Future<List<DeliveryAgent>> agents() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/delivery_agents');
    return _rows(res).map(DeliveryAgent.fromJson).toList();
  }

  Future<List<RxRequest>> rxRequests() async {
    final client = await _client();
    final res = await client.raw('GET', '/api/rx-requests');
    return _rows(res).map(RxRequest.fromJson).toList();
  }

  Future<RxRequestDetail> rxRequest(int id) async {
    final client = await _client();
    final res = await client.raw('GET', '/api/rx-requests/$id');
    final raw = res['rx'];
    return RxRequestDetail.fromJson(raw is Map ? Map<String, dynamic>.from(raw) : res);
  }

  /// استلام روشتة جديدة (حضور/هاتف/واتساب) — بترجع كود الروشتة.
  Future<String> createRx({
    required String customerName,
    required String phone,
    String address = '',
    int? branchId,
    int? insuranceCompanyId,
    String insuranceCard = '',
    String imageData = '',
    String note = '',
  }) async {
    final client = await _client();
    final res = await client.raw('POST', '/api/rx-requests', body: {
      'customer_name': customerName,
      'phone': phone,
      if (address.trim().isNotEmpty) 'address': address.trim(),
      if (branchId != null) 'branch_id': branchId,
      if (insuranceCompanyId != null) 'insurance_company_id': insuranceCompanyId,
      if (insuranceCard.trim().isNotEmpty) 'insurance_card': insuranceCard.trim(),
      if (imageData.trim().isNotEmpty) 'image_data': imageData,
      if (note.trim().isNotEmpty) 'note': note.trim(),
    });
    return (res['code'] ?? '').toString();
  }

  /// تحويل الروشتة لطلب توصيل (بنود يدوية زي الموقع) — بيرجّع كود الطلب.
  Future<String> convertRx({
    required int id,
    required List<({int productId, double qtyStrips})> items,
    String pharmacistNote = '',
  }) async {
    final client = await _client();
    final res = await client.raw('PUT', '/api/rx-requests/$id', body: {
      'action': 'convert',
      'items': [
        for (final i in items) {'product_id': i.productId, 'qty_strips': i.qtyStrips},
      ],
      'pharmacist_note': pharmacistNote,
    });
    final order = res['order'];
    if (order is Map) return (order['code'] ?? '').toString();
    return (res['code'] ?? '').toString();
  }

  Future<void> rejectRx({required int id, String pharmacistNote = ''}) async {
    final client = await _client();
    await client.raw('PUT', '/api/rx-requests/$id', body: {
      'status': 'rejected',
      'pharmacist_note': pharmacistNote,
    });
  }

  /// رفض السيرفر بيتعرض بنصه زي ما هو — من غير ترجمة أو تلطيف.
  static String errorText(Object e) => e.toString().replaceFirst('Exception: ', '');
}

/// نص جاهز للشاشات: رسالة الخطأ من السيرفر أو نص عام.
String deliveryError(Object e) {
  final text = DeliveryRepository.errorText(e);
  return text.trim().isEmpty ? tr('حصل خطأ غير متوقع') : text;
}
