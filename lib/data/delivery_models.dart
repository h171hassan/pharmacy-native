/// نماذج «طلبات أونلاين والتوصيل» و«الروشتات» — نفس حقول السيرفر بالحرف.
library;

import '../app/i18n.dart';

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim()) ?? 0;
}

int _int(dynamic v) {
  if (v == null || v == '') return 0;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString().trim()) ?? 0;
}

String _str(dynamic v) => v == null ? '' : v.toString();

/// حالات الطلب زي الموقع (`ORDER_ST`).
Map<String, String> get orderStatusLabels => {
      'new': tr('جديد'),
      'confirmed': tr('تم التأكيد'),
      'preparing': tr('جاري التحضير'),
      'out_for_delivery': tr('خرج للتوصيل'),
      'delivered': tr('تم التسليم'),
      'cancelled': tr('ملغي'),
    };

/// حالات الروشتة زي الموقع.
Map<String, String> get rxStatusLabels => {
      'pending': tr('بانتظار المراجعة'),
      'converted': tr('تحولت لطلب'),
      'rejected': tr('مرفوضة'),
      'contacted': tr('تم التواصل'),
    };

class DeliveryAgent {
  const DeliveryAgent({required this.id, required this.name, this.phone = ''});
  final int id;
  final String name;
  final String phone;

  factory DeliveryAgent.fromJson(Map<String, dynamic> j) => DeliveryAgent(
        id: _int(j['id']),
        name: _str(j['name']),
        phone: _str(j['phone']),
      );
}

class OnlineOrder {
  const OnlineOrder({
    required this.id,
    required this.code,
    required this.customerName,
    required this.phone,
    required this.address,
    required this.branchName,
    required this.total,
    required this.status,
    this.agentId,
    this.agentName = '',
    this.source = '',
  });

  final int id;
  final String code;
  final String customerName;
  final String phone;
  final String address;
  final String branchName;
  final double total;
  final String status;
  final int? agentId;
  final String agentName;

  /// `rx` = جاية من روشتة، `internal` = إدخال داخلي.
  final String source;

  String get statusLabel => orderStatusLabels[status] ?? status;

  factory OnlineOrder.fromJson(Map<String, dynamic> j) => OnlineOrder(
        id: _int(j['id']),
        code: _str(j['code']),
        customerName: _str(j['customer_name']),
        phone: _str(j['phone']),
        address: _str(j['address']),
        branchName: _str(j['branch_name']),
        total: _num(j['total']),
        status: _str(j['status']),
        agentId: j['agent_id'] == null ? null : _int(j['agent_id']),
        agentName: _str(j['agent_name']),
        source: _str(j['source']),
      );
}

class OnlineOrderItem {
  const OnlineOrderItem({
    required this.productName,
    required this.qtyStrips,
    required this.unitPrice,
    this.returnedQty = 0,
  });

  final String productName;
  final double qtyStrips;
  final double unitPrice;
  final double returnedQty;

  double get total => qtyStrips * unitPrice;

  factory OnlineOrderItem.fromJson(Map<String, dynamic> j) => OnlineOrderItem(
        productName: _str(j['product_name']),
        qtyStrips: _num(j['qty_strips']),
        unitPrice: _num(j['unit_price']),
        returnedQty: _num(j['returned_qty']),
      );
}

/// تفاصيل الطلب — `GET /api/online-orders/:id`.
class OnlineOrderDetail {
  const OnlineOrderDetail({
    required this.code,
    required this.customerName,
    required this.phone,
    required this.address,
    required this.status,
    required this.branchName,
    required this.items,
    required this.subtotal,
    required this.discount,
    required this.deliveryFee,
    required this.total,
    this.insuranceNote = '',
    this.note = '',
  });

  final String code;
  final String customerName;
  final String phone;
  final String address;
  final String status;
  final String branchName;
  final List<OnlineOrderItem> items;
  final double subtotal;
  final double discount;
  final double deliveryFee;
  final double total;
  final String insuranceNote;
  final String note;

  String get statusLabel => orderStatusLabels[status] ?? status;

  factory OnlineOrderDetail.fromJson(Map<String, dynamic> j) {
    final items = j['items'];
    return OnlineOrderDetail(
      code: _str(j['code']),
      customerName: _str(j['customer_name']),
      phone: _str(j['phone']),
      address: _str(j['address']),
      status: _str(j['status']),
      branchName: _str(j['branch_name']),
      items: items is List
          ? items.whereType<Map>().map((e) => OnlineOrderItem.fromJson(Map<String, dynamic>.from(e))).toList()
          : const [],
      subtotal: _num(j['subtotal']),
      discount: _num(j['discount']),
      deliveryFee: _num(j['delivery_fee']),
      total: _num(j['total']),
      insuranceNote: _str(j['insurance_note']),
      note: _str(j['note']),
    );
  }
}

class RxRequest {
  const RxRequest({
    required this.id,
    required this.code,
    required this.customerName,
    required this.phone,
    required this.status,
    this.insuranceName = '',
    this.insuranceCard = '',
    this.createdAt = '',
  });

  final int id;
  final String code;
  final String customerName;
  final String phone;
  final String status;
  final String insuranceName;
  final String insuranceCard;
  final String createdAt;

  String get statusLabel => rxStatusLabels[status] ?? status;

  factory RxRequest.fromJson(Map<String, dynamic> j) => RxRequest(
        id: _int(j['id']),
        code: _str(j['code']),
        customerName: _str(j['customer_name']),
        phone: _str(j['phone']),
        status: _str(j['status']),
        insuranceName: _str(j['insurance_name']),
        insuranceCard: _str(j['insurance_card']),
        createdAt: _str(j['created_at']),
      );
}

/// تفاصيل الروشتة — `GET /api/rx-requests/:id`.
class RxRequestDetail {
  const RxRequestDetail({
    required this.code,
    required this.customerName,
    required this.phone,
    required this.address,
    this.note = '',
    this.insuranceCard = '',
    this.imageData = '',
    this.pharmacistNote = '',
  });

  final String code;
  final String customerName;
  final String phone;
  final String address;
  final String note;
  final String insuranceCard;

  /// صورة الروشتة (data URL) — بتتعرض في المراجعة.
  final String imageData;
  final String pharmacistNote;

  factory RxRequestDetail.fromJson(Map<String, dynamic> j) => RxRequestDetail(
        code: _str(j['code']),
        customerName: _str(j['customer_name']),
        phone: _str(j['phone']),
        address: _str(j['address']),
        note: _str(j['note']),
        insuranceCard: _str(j['insurance_card']),
        imageData: _str(j['image_data']),
        pharmacistNote: _str(j['pharmacist_note']),
      );
}
