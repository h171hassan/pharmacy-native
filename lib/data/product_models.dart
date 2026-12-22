import 'stock_math.dart';

/// صنف — نفس حقول النظام الحالي (اسم، باركود، مادة فعالة، سعر علبة/شريط).
class Product {
  const Product({
    this.id,
    this.serverId,
    required this.name,
    this.barcode = '',
    this.activeIngredient = '',
    this.category = '',
    this.company = '',
    this.priceBox = 0,
    this.priceStrip = 0,
    this.unitsPerBox = 1,
    this.minStrips = 0,
    this.isActive = true,
    this.updatedAt = '',
  });

  final int? id;
  final int? serverId;
  final String name;
  final String barcode;
  final String activeIngredient;
  final String category;
  final String company;
  final double priceBox;
  final double priceStrip;
  final int unitsPerBox;
  final int minStrips;
  final bool isActive;
  final String updatedAt;

  Product copyWith({
    int? id,
    int? serverId,
    String? name,
    String? barcode,
    String? activeIngredient,
    String? category,
    String? company,
    double? priceBox,
    double? priceStrip,
    int? unitsPerBox,
    int? minStrips,
    bool? isActive,
    String? updatedAt,
  }) =>
      Product(
        id: id ?? this.id,
        serverId: serverId ?? this.serverId,
        name: name ?? this.name,
        barcode: barcode ?? this.barcode,
        activeIngredient: activeIngredient ?? this.activeIngredient,
        category: category ?? this.category,
        company: company ?? this.company,
        priceBox: priceBox ?? this.priceBox,
        priceStrip: priceStrip ?? this.priceStrip,
        unitsPerBox: unitsPerBox ?? this.unitsPerBox,
        minStrips: minStrips ?? this.minStrips,
        isActive: isActive ?? this.isActive,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'name': name,
        'barcode': barcode,
        'active_ingredient': activeIngredient,
        'category': category,
        'company': company,
        'price_box': priceBox,
        'price_strip': priceStrip,
        'units_per_box': unitsPerBox,
        'min_strips': minStrips,
        'is_active': isActive ? 1 : 0,
        'updated_at': updatedAt.isEmpty ? DateTime.now().toIso8601String() : updatedAt,
      };

  factory Product.fromDb(Map<String, Object?> m) => Product(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        name: (m['name'] ?? '').toString(),
        barcode: (m['barcode'] ?? '').toString(),
        activeIngredient: (m['active_ingredient'] ?? '').toString(),
        category: (m['category'] ?? '').toString(),
        company: (m['company'] ?? '').toString(),
        priceBox: (m['price_box'] as num?)?.toDouble() ?? 0,
        priceStrip: (m['price_strip'] as num?)?.toDouble() ?? 0,
        unitsPerBox: (m['units_per_box'] as num?)?.toInt() ?? 1,
        minStrips: (m['min_strips'] as num?)?.toInt() ?? 0,
        isActive: (m['is_active'] as num?)?.toInt() != 0,
        updatedAt: (m['updated_at'] ?? '').toString(),
      );

  /// الشكل اللي بيتبعت للسيرفر (نفس أسماء حقول النظام).
  Map<String, Object?> toApi() => {
        if (serverId != null) 'id': serverId,
        'name': name,
        'barcode': barcode,
        'active_ingredient': activeIngredient,
        'category': category,
        'company': company,
        'price_box': priceBox,
        'price_strip': priceStrip,
        'units_per_box': unitsPerBox,
        'min_qty': minStrips,
        'is_active': isActive ? 1 : 0,
      };

  factory Product.fromApi(Map<String, dynamic> j) => Product(
        serverId: (j['id'] as num?)?.toInt(),
        name: (j['name'] ?? '').toString(),
        barcode: (j['barcode'] ?? '').toString(),
        activeIngredient: (j['active_ingredient'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        company: (j['company'] ?? '').toString(),
        priceBox: (j['price_box'] as num?)?.toDouble() ?? 0,
        priceStrip: (j['price_strip'] as num?)?.toDouble() ?? 0,
        unitsPerBox: (j['units_per_box'] as num?)?.toInt() ?? 1,
        minStrips: ((j['min_qty'] ?? j['min_strips']) as num?)?.toInt() ?? 0,
        isActive: (j['is_active'] as num?)?.toInt() != 0,
        updatedAt: (j['updated_at'] ?? '').toString(),
      );
}

/// تشغيلة (باتش) — رقم التشغيلة + الصلاحية + الكمية بالشريط + التكلفة.
class Batch {
  const Batch({
    this.id,
    this.serverId,
    required this.productId,
    required this.batchNo,
    required this.expiryDate,
    required this.qtyStrips,
    this.costStrip = 0,
    this.bonusQty = 0,
    this.branchId,
    this.supplierId,
    this.updatedAt = '',
  });

  final int? id;
  final int? serverId;
  final int productId;
  final String batchNo;
  final String expiryDate;
  final int qtyStrips;
  final double costStrip;
  final int bonusQty;
  final int? branchId;
  final int? supplierId;
  final String updatedAt;

  Batch copyWith({
    int? id,
    int? serverId,
    int? productId,
    String? batchNo,
    String? expiryDate,
    int? qtyStrips,
    double? costStrip,
    int? bonusQty,
    int? branchId,
    int? supplierId,
    String? updatedAt,
  }) =>
      Batch(
        id: id ?? this.id,
        serverId: serverId ?? this.serverId,
        productId: productId ?? this.productId,
        batchNo: batchNo ?? this.batchNo,
        expiryDate: expiryDate ?? this.expiryDate,
        qtyStrips: qtyStrips ?? this.qtyStrips,
        costStrip: costStrip ?? this.costStrip,
        bonusQty: bonusQty ?? this.bonusQty,
        branchId: branchId ?? this.branchId,
        supplierId: supplierId ?? this.supplierId,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  BatchLike toLike() => BatchLike(
        id: id ?? 0,
        batchNo: batchNo,
        expiryDate: expiryDate,
        qtyStrips: qtyStrips,
        costStrip: costStrip,
        bonusQty: bonusQty,
        branchId: branchId,
      );

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'product_id': productId,
        'batch_no': batchNo,
        'expiry_date': expiryDate,
        'qty_strips': qtyStrips,
        'cost_strip': costStrip,
        'bonus_qty': bonusQty,
        'branch_id': branchId,
        'supplier_id': supplierId,
        'updated_at': updatedAt.isEmpty ? DateTime.now().toIso8601String() : updatedAt,
      };

  factory Batch.fromDb(Map<String, Object?> m) => Batch(
        id: m['id'] as int?,
        serverId: m['server_id'] as int?,
        productId: (m['product_id'] as num?)?.toInt() ?? 0,
        batchNo: (m['batch_no'] ?? '').toString(),
        expiryDate: (m['expiry_date'] ?? '').toString(),
        qtyStrips: (m['qty_strips'] as num?)?.toInt() ?? 0,
        costStrip: (m['cost_strip'] as num?)?.toDouble() ?? 0,
        bonusQty: (m['bonus_qty'] as num?)?.toInt() ?? 0,
        branchId: (m['branch_id'] as num?)?.toInt(),
        supplierId: (m['supplier_id'] as num?)?.toInt(),
        updatedAt: (m['updated_at'] ?? '').toString(),
      );

  Map<String, Object?> toApi() => {
        if (serverId != null) 'id': serverId,
        'product_id': productId,
        'batch_no': batchNo,
        'expiry_date': expiryDate,
        'qty_strips': qtyStrips,
        'cost_strip': costStrip,
        'bonus_qty': bonusQty,
        if (branchId != null) 'branch_id': branchId,
        if (supplierId != null) 'supplier_id': supplierId,
      };
}
