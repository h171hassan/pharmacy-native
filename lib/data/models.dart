import '../app/i18n.dart';

/// حالة الترخيص زي ما السيرفر بيرجعها في /api/license/status و /api/license/activate.
class LicenseStatus {
  const LicenseStatus({
    required this.raw,
    this.valid = false,
    this.expired = false,
    this.activated = false,
    this.deviceActivated = false,
    this.deviceActivationRequired = false,
    this.trialEnded = false,
    this.grandfather = false,
    this.clientName = '',
    this.plan = '',
    this.expiresAt = '',
    this.effectiveStatus = '',
    this.slug = '',
    this.code = '',
    this.barcodePrefix = '',
    this.message = '',
    this.daysLeft,
    this.maxDevices,
    this.activations,
    this.maxUsers,
    this.maxBranches,
    this.tenantId,
  });

  final Map<String, dynamic> raw;
  final bool valid;
  final bool expired;
  final bool activated;
  final bool deviceActivated;
  final bool deviceActivationRequired;
  final bool trialEnded;
  final bool grandfather;
  final String clientName;
  final String plan;
  final String expiresAt;
  final String effectiveStatus;
  final String slug;

  /// كود الصيدلية القصير (TEST) — أرقام الفواتير والباركود بيبدأوا بيه.
  final String code;

  /// بادئة باركود الأصناف (أول ٤ أرقام) — بتيجي من السيرفر جاهزة.
  final String barcodePrefix;
  final String message;
  final int? daysLeft;
  final int? maxDevices;
  final int? activations;
  final int? maxUsers;
  final int? maxBranches;
  final int? tenantId;

  factory LicenseStatus.fromJson(Map<String, dynamic>? json) {
    final j = json ?? const <String, dynamic>{};
    return LicenseStatus(
      raw: j,
      valid: _b(j['valid']),
      expired: _b(j['expired']),
      activated: _b(j['activated']),
      deviceActivated: _b(j['device_activated']),
      deviceActivationRequired: _b(j['device_activation_required']),
      trialEnded: _b(j['trial_ended']),
      grandfather: _b(j['grandfather']),
      clientName: _s(j['client_name']),
      plan: _s(j['plan']),
      expiresAt: _s(j['expires_at']),
      effectiveStatus: _s(j['effective_status']),
      slug: _s(j['slug']),
      code: _s(j['code']).isNotEmpty
          ? _s(j['code'])
          : _s(j['pharmacy_code']).isNotEmpty
          ? _s(j['pharmacy_code'])
          : _s(j['short_code']).isNotEmpty
          ? _s(j['short_code'])
          : _s(j['tenant_code']).isNotEmpty
          ? _s(j['tenant_code'])
          : _s(j['slug']),
      barcodePrefix: _s(j['barcode_prefix']).isNotEmpty
          ? _s(j['barcode_prefix'])
          : _s(j['barcodePrefix']),
      message: _s(j['message']),
      daysLeft: _i(j['days_left']),
      maxDevices: _i(j['max_devices']),
      activations: _i(j['activations']),
      maxUsers: _i(j['max_users']),
      maxBranches: _i(j['max_branches']),
      tenantId: _i(j['tenant_id']),
    );
  }

  /// سبب ظهور شاشة التفعيل — نص عربي زي ما بيظهر في الواجهة الحالية.
  /// هل الجهاز ده جاهز يستخدم من غير شاشة تفعيل؟
  ///
  /// ترخيص الصيدلية العادي لازم يبقى الجهاز متفعّل عليه بالمفتاح
  /// (`device_activated`)، لكن ترخيص المالك/الـgrandfathered (زي نشر
  /// الصيدلية الرئيسية) بيعتبر جاهز من غير تفعيل جهاز.
  bool get deviceReady =>
      valid &&
      !expired &&
      !deviceActivationRequired &&
      (deviceActivated || grandfather || plan == 'owner');

  String get gateReason {
    if (message.isNotEmpty) return message;
    if (deviceActivationRequired || deviceActivated == false) {
      return tr(
        'الجهاز ده مش مفعّل على الصيدلية. أدخل مفتاح الترخيص الخاص بصيدليتك عشان تكمل.',
      );
    }
    if (expired || trialEnded) {
      return trialEnded
          ? tr(
              'انتهت الفترة التجريبية. أدخل مفتاح التجديد عشان تكمّل بنفس بياناتك.',
            )
          : tr('انتهى الاشتراك. أدخل مفتاح التجديد عشان تكمّل بنفس بياناتك.');
    }
    if (effectiveStatus == 'disabled')
      return tr('السيستم معطّل. كلّم مالك البرنامج.');
    if (effectiveStatus == 'deleted')
      return tr('الصيدلية دي اتحذفت من السيستم.');
    if (effectiveStatus == 'revoked') return tr('الترخيص ده ملغي.');
    return tr('أدخل مفتاح الترخيص عشان تفعّل السيستم على الجهاز ده.');
  }

  String get planLabel {
    switch (plan) {
      case 'owner':
        return tr('مالك');
      case 'lifetime':
        return tr('مدى الحياة');
      case 'trial':
        return tr('تجريبي');
      case 'monthly':
        return tr('شهري');
      case 'yearly':
        return tr('سنوي');
      default:
        return plan.isEmpty ? '—' : plan;
    }
  }

  String get expiryLabel {
    if (expiresAt.isEmpty) return tr('دائم');
    if (daysLeft != null) {
      if (daysLeft! < 0)
        return trf('منتهي من {days} يوم', {'days': -daysLeft!});
      return trf('{date} (باقي {days} يوم)', {
        'date': expiresAt,
        'days': daysLeft!,
      });
    }
    return expiresAt;
  }

  String get statusLabel {
    if (!valid) {
      if (expired) return tr('منتهي');
      if (deviceActivationRequired) return tr('محتاج تفعيل الجهاز');
      return tr('غير مفعّل');
    }
    if (grandfather) return tr('مفعّل — مالك');
    return tr('مفعّل');
  }

  static bool _b(Object? v) => v == true || v == 1 || v == '1' || v == 'true';
  static String _s(Object? v) => v == null ? '' : v.toString();
  static int? _i(Object? v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }
}

/// بيانات المستخدم اللي بترجع من /api/bootstrap بعد الدخول.
class SessionUser {
  const SessionUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.phone = '',
    this.isSuper = false,
    this.branchId,
    this.pharmacyName = '',
    this.branches = const [],
    this.branchList = const [],
    this.raw = const {},
  });

  final int id;
  final String name;
  final String email;
  final String role;
  final String phone;
  final bool isSuper;
  final int? branchId;
  final String pharmacyName;
  final List<String> branches;

  /// الفروع بمعرّفاتها (للتحويلات والمخزون).
  final List<({int id, String name})> branchList;
  final Map<String, dynamic> raw;

  factory SessionUser.fromBootstrap(Map<String, dynamic> boot) {
    final user =
        (boot['user'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final settings =
        (boot['settings'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final branchList = (boot['branches'] as List?) ?? const [];
    final branchNames = <String>[];
    final branchesWithIds = <({int id, String name})>[];
    for (final b in branchList) {
      if (b is Map) {
        final n = b['name'] ?? b['title'];
        if (n != null) branchNames.add(n.toString());
        final id = (b['id'] as num?)?.toInt();
        if (id != null && n != null)
          branchesWithIds.add((id: id, name: n.toString()));
      }
    }
    return SessionUser(
      id: LicenseStatus._i(user['id']) ?? 0,
      name: LicenseStatus._s(user['name']),
      email: LicenseStatus._s(user['email']),
      role: LicenseStatus._s(user['role']),
      phone: LicenseStatus._s(user['phone']),
      isSuper: LicenseStatus._b(user['is_super']),
      branchId: LicenseStatus._i(user['branch_id']),
      pharmacyName: LicenseStatus._s(settings['pharmacy_name']),
      branches: branchNames,
      branchList: branchesWithIds,
      raw: user,
    );
  }

  SessionUser copyWithProfile({
    required String name,
    required String email,
    required String phone,
    String? avatar,
  }) {
    final nextRaw = <String, dynamic>{
      ...raw,
      'name': name,
      'email': email,
      'phone': phone,
      if (avatar != null) 'avatar': avatar,
    };
    return SessionUser(
      id: id,
      name: name,
      email: email,
      role: role,
      phone: phone,
      isSuper: isSuper,
      branchId: branchId,
      pharmacyName: pharmacyName,
      branches: branches,
      branchList: branchList,
      raw: nextRaw,
    );
  }

  factory SessionUser.fromUserJson(Map<String, dynamic> user) => SessionUser(
    id: LicenseStatus._i(user['id']) ?? 0,
    name: LicenseStatus._s(user['name']),
    email: LicenseStatus._s(user['email']),
    role: LicenseStatus._s(user['role']),
    phone: LicenseStatus._s(user['phone']),
    isSuper: LicenseStatus._b(user['is_super']),
    branchId: LicenseStatus._i(user['branch_id']),
    pharmacyName: LicenseStatus._s(user['_pharmacy']),
    raw: user,
  );

  String get roleLabel {
    if (isSuper) return tr('مالك عام');
    switch (role) {
      case 'cashier':
        return tr('كاشير');
      case 'pharmacist':
        return tr('صيدلي');
      case 'manager':
        return tr('مدير');
      case 'owner':
        return tr('مالك');
      default:
        return role.isEmpty ? tr('مستخدم') : role;
    }
  }

  String get initials {
    final n = name.trim();
    if (n.isEmpty) return tr('؟');
    final parts = n.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts.first.firstChar();
    return '${parts.first.firstChar()}${parts[1].firstChar()}';
  }
}

extension on String {
  String firstChar() => isEmpty ? '' : substring(0, 1);
}
