import 'stock_math.dart';
import '../app/i18n.dart';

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
    this.form = '',
    this.requiresRx = false,
    this.priceBox = 0,
    this.priceStrip = 0,
    this.unitsPerBox = 1,
    this.unitKind = '',
    this.priceUnit = 0,
    this.unitsPerStrip = 0,
    this.minStrips = 0,
    this.stockStrips = 0,
    this.stockBoxes = 0,
    this.stockAllStrips = 0,
    this.stockAllBoxes = 0,
    this.otherBranches = const [],
    this.branchesStock = const [],
    this.stockIsTotal = false,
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
  final String form;
  final bool requiresRx;
  final double priceBox;
  final double priceStrip;
  final int unitsPerBox;

  /// نوع الوحدة المفردة: tablet / capsule / vial / ampoule / bottle / tube / sachet / piece
  final String unitKind;

  /// سعر الوحدة المفردة (قرص/فيال/زجاجة…).
  final double priceUnit;

  /// عدد الوحدات في الشريط (أقراص/شريط).
  final int unitsPerStrip;
  final int minStrips;

  /// رصيد فرع المستخدم من السيرفر بالشريط (`stock_strips`).
  final double stockStrips;

  /// نفس الرصيد بالعلب (`stock_boxes`) — الوحدة الافتراضية للعرض.
  final double stockBoxes;

  /// رصيد كل الفروع بالشريط (`stock_all_strips`).
  final double stockAllStrips;

  /// رصيد كل الفروع بالعلب (`stock_all_boxes`).
  final double stockAllBoxes;

  /// فروع تانية فيها رصيد (`stock_other_branches`).
  final List<({int branchId, String name, double qtyStrips, double qtyBoxes})> otherBranches;

  /// كل الفروع اللي فيها رصيد (`branches_stock`) — بترجّع اسم الفرع وكميته.
  final List<({int branchId, String name, double qtyStrips, double qtyBoxes})> branchesStock;

  /// الحساب مالوش فرع: `stock` هنا إجمالي كل الفروع مش رصيد فرع واحد.
  final bool stockIsTotal;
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
    String? form,
    bool? requiresRx,
    double? priceBox,
    double? priceStrip,
    int? unitsPerBox,
    String? unitKind,
    double? priceUnit,
    int? unitsPerStrip,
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
        form: form ?? this.form,
        requiresRx: requiresRx ?? this.requiresRx,
        priceBox: priceBox ?? this.priceBox,
        priceStrip: priceStrip ?? this.priceStrip,
        unitsPerBox: unitsPerBox ?? this.unitsPerBox,
        unitKind: unitKind ?? this.unitKind,
        priceUnit: priceUnit ?? this.priceUnit,
        unitsPerStrip: unitsPerStrip ?? this.unitsPerStrip,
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
        'form': form,
        'requires_rx': requiresRx ? 1 : 0,
        'price_box': priceBox,
        'price_strip': priceStrip,
        'units_per_box': unitsPerBox,
        'unit_kind': unitKind,
        'price_unit': priceUnit,
        'tablets_per_strip': unitsPerStrip,
        'min_strips': minStrips,
        'stock_strips': stockStrips,
        'stock_boxes': stockBoxes,
        'stock_all_strips': stockAllStrips,
        'stock_all_boxes': stockAllBoxes,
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
        form: (m['form'] ?? '').toString(),
        requiresRx: (m['requires_rx'] as num?)?.toInt() == 1,
        priceBox: (m['price_box'] as num?)?.toDouble() ?? 0,
        priceStrip: (m['price_strip'] as num?)?.toDouble() ?? 0,
        unitsPerBox: (m['units_per_box'] as num?)?.toInt() ?? 1,
        unitKind: (m['unit_kind'] ?? '').toString(),
        priceUnit: (m['price_unit'] as num?)?.toDouble() ?? 0,
        unitsPerStrip: (m['tablets_per_strip'] as num?)?.toInt() ?? 0,
        minStrips: (m['min_strips'] as num?)?.toInt() ?? 0,
        stockStrips: (m['stock_strips'] as num?)?.toDouble() ?? 0,
        stockBoxes: (m['stock_boxes'] as num?)?.toDouble() ?? 0,
        stockAllStrips: (m['stock_all_strips'] as num?)?.toDouble() ?? 0,
        stockAllBoxes: (m['stock_all_boxes'] as num?)?.toDouble() ?? 0,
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
        'manufacturer': company,
        'form': form,
        'requires_rx': requiresRx ? 1 : 0,
        'price_box': priceBox,
        'price_strip': priceStrip,
        'strips_per_box': unitsPerBox,
        'unit_kind': unitKind,
        'price_unit': priceUnit,
        'tablets_per_strip': unitsPerStrip,
        'min_stock': minStrips,
        'active': isActive ? 1 : 0,
      };

  factory Product.fromApi(Map<String, dynamic> j) => Product(
        serverId: (j['id'] as num?)?.toInt(),
        name: (j['name'] ?? '').toString(),
        barcode: (j['barcode'] ?? '').toString(),
        activeIngredient: (j['active_ingredient'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        company: (j['manufacturer'] ?? j['company'] ?? '').toString(),
        form: (j['form'] ?? '').toString(),
        requiresRx: _int(j['requires_rx']) == 1,
        priceBox: _num(j['price_box']),
        priceStrip: _num(j['price_strip']),
        // units_per_box عند السيرفر = عدد الوحدات المفردة في العلبة (مش شرايط)،
        // وعدد الشرايط في العلبة هو strips_per_box.
        unitsPerBox: _int(j['strips_per_box']) ?? 1,
        unitKind: (j['unit_kind'] ?? '').toString(),
        priceUnit: _num(j['price_unit']) > 0 ? _num(j['price_unit']) : _num(j['price_tablet']),
        unitsPerStrip: _int(j['tablets_per_strip']) ?? 0,
        minStrips: _int(j['min_stock']) ?? _int(j['min_qty']) ?? _int(j['min_strips']) ?? 0,
        // رصيد فرع المستخدم بس — `stock` و`stock_all` ممكن يكونوا إجمالي كل
        // الفروع، فمبنستخدمهمش كرصيد افتراضي لما السيرفر يبعت تفصيل الفروع.
        // ولو الرد فيه إجمالي كل الفروع وتفصيل الفروع التانية، رصيد فرعي =
        // الإجمالي ناقص الفروع التانية — أدق من أي رقم مجمّع.
        stockStrips: _ownBranchStrips(j),
        stockBoxes: _num(j['stock_boxes']) > 0
            ? _num(j['stock_boxes'])
            : (_hasBranchSplit(j) ? 0 : _num(j['stock_boxes'])),
        stockAllStrips: _num(j['stock_all_strips']) > 0 ? _num(j['stock_all_strips']) : _num(j['stock_all']),
        stockAllBoxes: _num(j['stock_all_boxes']),
        otherBranches: _otherBranchesOf(j),
        branchesStock: _branchesStockOf(j),
        stockIsTotal: _stockIsTotal(j),
        isActive: _int(j['active']) != 0,
        updatedAt: (j['updated_at'] ?? '').toString(),
      );

  /// رصيد فرع المستخدم بالشريط.
  ///
  /// السيرفر بيحسب `stock` لفرع المستخدم (بيستبدله من تفصيل الفروع)، فبناخده
  /// زي ما هو — من غير أي طرح. لو الحساب مالوش فرع خالص، `stock` بيبقى إجمالي
  /// كل الفروع وبيتسجل في [stockIsTotal] عشان الشاشة تقول كده بصراحة.
  static double _ownBranchStrips(Map<String, dynamic> j) {
    final direct = _num(j['stock_strips']);
    if (direct > 0) return direct;
    if (j.containsKey('stock_strips') && !j.containsKey('stock')) return 0;
    return _num(j['stock']);
  }

  /// الحساب مالوش فرع: `stock` == إجمالي كل الفروع وفيه أكتر من فرع برصيد.
  static bool _stockIsTotal(Map<String, dynamic> j) {
    final all = _num(j['stock_all_strips']) > 0 ? _num(j['stock_all_strips']) : _num(j['stock_all']);
    if (all <= 0) return false;
    final own = _num(j['stock_strips']) > 0 ? _num(j['stock_strips']) : _num(j['stock']);
    if ((own - all).abs() > 0.001) return false;
    return _branchesStockOf(j).length > 1;
  }

  /// كل الفروع اللي فيها رصيد — `branches_stock` من رد السيرفر.
  static List<({int branchId, String name, double qtyStrips, double qtyBoxes})> _branchesStockOf(
      Map<String, dynamic> j) {
    final raw = (j['branches_stock'] as List?) ?? (j['stock_branches'] as List?) ?? const [];
    return [
      for (final row in raw)
        if (row is Map)
          (
            branchId: _int(row['branch_id']) ?? 0,
            name: (row['branch_name'] ?? row['branch'] ?? '').toString(),
            qtyStrips: _num(row['qty_strips'] ?? row['stock']),
            // السيرفر بيبعت العلب كسر ب٣ خانات عشرية — بنقرّبه لقرشين.
            qtyBoxes: round2(_num(row['qty_boxes'])),
          ),
    ];
  }

  static List<({int branchId, String name, double qtyStrips, double qtyBoxes})> _otherBranchesOf(
      Map<String, dynamic> j) {
    final raw = j['stock_other_branches'];
    if (raw is List) {
      return [
        for (final row in raw)
          if (row is Map)
            (
              branchId: _int(row['branch_id']) ?? 0,
              name: (row['branch_name'] ?? row['branch'] ?? '').toString(),
              qtyStrips: _num(row['qty_strips'] ?? row['qty']),
              qtyBoxes: round2(_num(row['qty_boxes'])),
            ),
      ];
    }
    return const [];
  }

  /// هل الرد فيه تفصيل فروع؟ لو أيوة، `stock` إجمالي ومش رصيد فرع.
  static bool _hasBranchSplit(Map<String, dynamic> j) =>
      j.containsKey('stock_strips') ||
      j.containsKey('stock_all_strips') ||
      j.containsKey('stock_all') ||
      (j['stock_other_branches'] is List && (j['stock_other_branches'] as List).isNotEmpty);

  // ===== أسعار الوحدات =====

  /// تقريب لقرشين — نفس تقريب السيرفر (نص قرش لفوق).
  static double round2(double v) => (v * 100).roundToDouble() / 100;

  /// سعر الشريط: من السيرفر، أو مشتق من سعر العلبة لو الشريط مش مسجل.
  /// المشتق بيتقرب لقرشين عشان الفاتورة ما تفرقش عن السيرفر.
  double get stripPrice {
    if (priceStrip > 0) return priceStrip;
    if (priceBox > 0 && unitsPerBox > 0) return round2(priceBox / unitsPerBox);
    return 0;
  }

  /// سعر العلبة: من السيرفر، أو الشريط × عدد الشرايط.
  double get boxPrice {
    if (priceBox > 0) return priceBox;
    return round2(stripPrice * (unitsPerBox <= 0 ? 1 : unitsPerBox));
  }

  /// سعر الوحدة المفردة (قرص/فيال/زجاجة): من السيرفر، أو الشريط ÷ وحدات الشريط.
  double get singleUnitPrice {
    if (priceUnit > 0) return priceUnit;
    if (unitsPerStrip > 0 && stripPrice > 0) return round2(stripPrice / unitsPerStrip);
    return 0;
  }

  /// هل البيع بالوحدة المفردة متاح (فيه سعر ومقاس).
  bool get canSellUnit => singleUnitPrice > 0 && (unitsPerStrip > 0 || unitKind.isNotEmpty) && unitKind != 'piece';

  /// اسم الوحدة المفردة بالعربي حسب نوعها.
  String get unitKindLabel => unitKindLabelOf(unitKind);

  /// معامل الوحدة الواحدة بالشرائط.
  double get unitFactor {
    if (unitsPerStrip > 0) return 1 / unitsPerStrip;
    return 1;
  }

  static String unitKindLabelOf(String kind) {
    switch (kind) {
      case 'tablet':
        return tr('قرص');
      case 'capsule':
        return tr('كبسولة');
      case 'vial':
        return tr('فيال');
      case 'ampoule':
        return tr('أمبول');
      case 'bottle':
        return tr('زجاجة');
      case 'tube':
        return tr('أنبوبة');
      case 'sachet':
        return tr('كيس');
      case 'piece':
        return tr('قطعة');
      default:
        return tr('وحدة');
    }
  }

  static int? _int(Object? v) {
    if (v == null || v == '') return null;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString().trim());
  }

  static double _num(Object? v) {
    if (v == null || v == '') return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }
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
    double? exactStrips,
    this.costStrip = 0,
    this.bonusQty = 0,
    this.branchId,
    this.supplierId,
    this.updatedAt = '',
    // ignore: prefer_initializing_formals
  }) : _exactStrips = exactStrips;

  final int? id;
  final int? serverId;
  final int productId;
  final String batchNo;
  final String expiryDate;

  /// الكمية المعروضة (عدد شرائط صحيح) — للعرض بس.
  final int qtyStrips;

  /// الكمية الحقيقية بالشريط بكسور (القرص = ١÷أقراص الشريط) — هي المرجع
  /// في التخصيص والخصم، عشان بيع الأقراص ما يضيّعش كسور من المخزون.
  final double? _exactStrips;

  /// الكمية الحقيقية بالشريط (بكسور). لو مش محددة بترجع الكمية الصحيحة.
  double get exactStrips => _exactStrips ?? qtyStrips.toDouble();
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
    double? exactStrips,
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
        exactStrips: exactStrips ?? (qtyStrips != null ? qtyStrips.toDouble() : this.exactStrips),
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
        qtyStrips: exactStrips,
        costStrip: costStrip,
        bonusQty: bonusQty,
        branchId: branchId,
      );

  Map<String, Object?> toDb() => {
        'server_id': serverId,
        'product_id': productId,
        'batch_no': batchNo,
        'expiry_date': expiryDate,
        'qty_strips': exactStrips,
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
        qtyStrips: ((m['qty_strips'] as num?)?.toDouble() ?? 0).floor(),
        exactStrips: (m['qty_strips'] as num?)?.toDouble() ?? 0,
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
        'qty_strips': exactStrips,
        'cost_strip': costStrip,
        'bonus_qty': bonusQty,
        if (branchId != null) 'branch_id': branchId,
        if (supplierId != null) 'supplier_id': supplierId,
      };
}
