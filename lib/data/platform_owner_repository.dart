import 'api_client.dart';
import '../app/i18n.dart';

String _string(Object? value) => value == null ? '' : value.toString();

int _integer(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

class PlatformTenantStats {
  const PlatformTenantStats({
    this.total = 0,
    this.active = 0,
    this.expired = 0,
    this.expiringSoon = 0,
    this.pendingActivation = 0,
    this.disabled = 0,
  });

  final int total;
  final int active;
  final int expired;
  final int expiringSoon;
  final int pendingActivation;
  final int disabled;

  factory PlatformTenantStats.fromJson(Map<String, dynamic> json) =>
      PlatformTenantStats(
        total: _integer(json['total']),
        active: _integer(json['active']),
        expired: _integer(json['expired']),
        expiringSoon: _integer(json['expiring_soon']),
        pendingActivation: _integer(json['pending_activation']),
        disabled: _integer(json['disabled']),
      );
}

bool _boolean(Object? value) =>
    value == true || value == 1 || value == '1' || value == 'true';

class PlatformTenantUser {
  const PlatformTenantUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.active,
    this.phone = '',
    this.branchId,
    this.branchName = '',
    this.jobTitle = '',
    this.hasPin = false,
    this.avatar = '',
  });

  final int id;
  final String name;
  final String email;
  final String role;
  final bool active;
  final String phone;
  final int? branchId;
  final String branchName;
  final String jobTitle;
  final bool hasPin;
  final String avatar;

  factory PlatformTenantUser.fromJson(Map<String, dynamic> json) =>
      PlatformTenantUser(
        id: _integer(json['id']),
        name: _string(json['name']),
        email: _string(json['email']),
        role: _string(json['role']),
        active: _boolean(json['active']),
        phone: _string(json['phone']),
        branchId: json['branch_id'] == null
            ? null
            : _integer(json['branch_id']),
        branchName: _string(json['branch_name']),
        jobTitle: _string(json['job_title']),
        hasPin: _boolean(json['has_pin']),
        avatar: _string(json['avatar']),
      );
}

class PlatformDeviceSummary {
  const PlatformDeviceSummary({
    required this.installId,
    required this.deviceName,
    this.userEmail = '',
    this.lastSeenAt = '',
    this.firstSeenAt = '',
    this.status = '',
  });

  final String installId;
  final String deviceName;
  final String userEmail;
  final String lastSeenAt;
  final String firstSeenAt;
  final String status;

  factory PlatformDeviceSummary.fromJson(Map<String, dynamic> json) =>
      PlatformDeviceSummary(
        installId: _string(json['install_id']),
        deviceName: _string(json['device_name']),
        userEmail: _string(json['user_email']),
        lastSeenAt: _string(json['last_seen_at']),
        firstSeenAt: _string(json['first_seen_at']),
        status: _string(json['status']),
      );
}

class PlatformTenantSummary {
  const PlatformTenantSummary({
    required this.id,
    required this.name,
    required this.slug,
    required this.plan,
    required this.expiresAt,
    required this.effectiveStatus,
    required this.usersCount,
    required this.devicesCount,
    this.daysLeft,
    this.ownerEmail = '',
    this.devices = const [],
    this.pendingDelete = false,
    this.deleteScheduledAt = '',
    this.disableReason = '',
  });

  final int id;
  final String name;
  final String slug;
  final String plan;
  final String expiresAt;
  final String effectiveStatus;
  final int? daysLeft;
  final int usersCount;
  final int devicesCount;
  final String ownerEmail;
  final List<PlatformDeviceSummary> devices;
  final bool pendingDelete;
  final String deleteScheduledAt;
  final String disableReason;

  factory PlatformTenantSummary.fromJson(Map<String, dynamic> json) {
    final days = json['days_left'];
    return PlatformTenantSummary(
      id: _integer(json['id']),
      name: _string(json['name']),
      slug: _string(json['slug']),
      plan: _string(json['plan']),
      expiresAt: _string(json['expires_at']),
      effectiveStatus: _string(json['effective_status']),
      daysLeft: days == null ? null : _integer(days),
      usersCount: _integer(json['users_n']),
      devicesCount: _integer(json['devices_n']),
      ownerEmail: _string(json['owner_email']),
      devices: ((json['devices'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (device) => PlatformDeviceSummary.fromJson(
              Map<String, dynamic>.from(device),
            ),
          )
          .toList(),
      pendingDelete: _boolean(json['pending_delete']),
      deleteScheduledAt: _string(json['delete_scheduled_at']),
      disableReason: _string(json['disable_reason']),
    );
  }

  bool get neverExpires => expiresAt.trim().isEmpty;
  bool get isDisabled =>
      const {'disabled', 'suspended'}.contains(effectiveStatus.toLowerCase());
}

class PlatformLicenseSummary {
  const PlatformLicenseSummary({
    required this.id,
    required this.licenseUid,
    required this.clientName,
    required this.plan,
    required this.licenseKey,
    required this.status,
    required this.expiresAt,
    required this.licenseType,
    required this.effectiveStatus,
    required this.daysLeft,
    this.placeName = '',
    this.ownerName = '',
    this.ownerEmail = '',
    this.tenantId,
    this.tenantName = '',
    this.tenantSlug = '',
    this.tenantPlan = '',
    this.tenantExpiresAt = '',
    this.tenantStatus = '',
    this.price = 0,
    this.activations = 0,
    this.maxActivations = 0,
    this.pendingKey = '',
  });

  final int id;
  final String licenseUid;
  final String clientName;
  final String placeName;
  final String plan;
  final String licenseKey;
  final String status;
  final String expiresAt;
  final String licenseType;
  final String effectiveStatus;
  final int? daysLeft;
  final String ownerName;
  final String ownerEmail;
  final int? tenantId;
  final String tenantName;
  final String tenantSlug;
  final String tenantPlan;
  final String tenantExpiresAt;
  final String tenantStatus;
  final num price;
  final int activations;
  final int maxActivations;
  final String pendingKey;

  bool get isPermanent => expiresAt.trim().isEmpty;
  bool get isTenantBound => tenantId != null && tenantId! > 1;
  bool get isGrandfathered => licenseUid == 'OWNER-GRANDFATHER';

  factory PlatformLicenseSummary.fromJson(
    Map<String, dynamic> json,
  ) => PlatformLicenseSummary(
    id: _integer(json['id']),
    licenseUid: _string(json['license_uid']),
    clientName: _string(json['client_name'] ?? json['tenant_name']),
    placeName: _string(json['place_name']),
    plan: _string(json['plan']),
    licenseKey: _string(json['license_key']),
    status: _string(json['status']),
    expiresAt: _string(json['expires_at']),
    licenseType: _string(json['license_type']),
    effectiveStatus: _string(json['effective_status']),
    daysLeft: json['days_left'] == null ? null : _integer(json['days_left']),
    ownerName: _string(json['owner_name']),
    ownerEmail: _string(json['owner_email']),
    tenantId: json['tenant_id'] == null ? null : _integer(json['tenant_id']),
    tenantName: _string(json['tenant_name']),
    tenantSlug: _string(json['tenant_slug']),
    tenantPlan: _string(json['tenant_plan']),
    tenantExpiresAt: _string(json['tenant_expires_at']),
    tenantStatus: _string(json['tenant_status']),
    price: json['price'] is num
        ? json['price'] as num
        : num.tryParse(_string(json['price'])) ?? 0,
    activations: _integer(json['activations']),
    maxActivations: _integer(json['max_activations']),
    pendingKey: _string(json['pending_key']),
  );
}

class PlatformOwnerSnapshot {
  const PlatformOwnerSnapshot({required this.stats, required this.tenants});

  final PlatformTenantStats stats;
  final List<PlatformTenantSummary> tenants;

  factory PlatformOwnerSnapshot.fromJson(Map<String, dynamic> json) {
    if (json['ok'] != true || json['stats'] is! Map || json['rows'] is! List) {
      throw ApiException(
        tr('استجابة لوحة المالك لسه ناقصة من السيرفر.'),
        code: 'owner_summary_not_ready',
        status: 501,
        data: json,
      );
    }
    final stats = Map<String, dynamic>.from(json['stats'] as Map);
    final rows = (json['rows'] as List)
        .whereType<Map>()
        .map(
          (row) =>
              PlatformTenantSummary.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList();
    return PlatformOwnerSnapshot(
      stats: PlatformTenantStats.fromJson(stats),
      tenants: rows,
    );
  }
}

class PlatformPlanOption {
  const PlatformPlanOption({
    required this.id,
    required this.name,
    required this.days,
    required this.price,
    required this.currency,
    this.maxUsers = 0,
    this.maxDevices = 0,
  });

  final String id;
  final String name;
  final int days;
  final num price;
  final String currency;
  final int maxUsers;
  final int maxDevices;

  factory PlatformPlanOption.fromJson(Map<String, dynamic> json) =>
      PlatformPlanOption(
        id: _string(json['id']),
        name: _string(json['name_ar'] ?? json['name']),
        days: _integer(json['days']),
        price: json['price'] is num
            ? json['price'] as num
            : num.tryParse(_string(json['price'])) ?? 0,
        currency: _string(json['currency']).isEmpty
            ? 'EGP'
            : _string(json['currency']),
        maxUsers: _integer(json['max_users']),
        maxDevices: _integer(json['max_devices']),
      );
}

class PlatformAuditRecord {
  const PlatformAuditRecord({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.tenantSlug,
    required this.userId,
    required this.userName,
    required this.branchId,
    required this.action,
    required this.entity,
    required this.entityId,
    required this.details,
    required this.createdAt,
    required this.ip,
  });

  final int id;
  final int tenantId;
  final String tenantName;
  final String tenantSlug;
  final int userId;
  final String userName;
  final int branchId;
  final String action;
  final String entity;
  final String entityId;
  final String details;
  final String createdAt;
  final String ip;

  factory PlatformAuditRecord.fromJson(Map<String, dynamic> json) =>
      PlatformAuditRecord(
        id: _integer(json['id']),
        tenantId: _integer(json['tenant_id']),
        tenantName: _string(json['tenant_name']),
        tenantSlug: _string(json['tenant_slug']),
        userId: _integer(json['user_id']),
        userName: _string(json['user_name']),
        branchId: _integer(json['branch_id']),
        action: _string(json['action']),
        entity: _string(json['entity']),
        entityId: _string(json['entity_id']),
        details: _string(json['details']),
        createdAt: _string(json['created_at']),
        ip: _string(json['ip']),
      );
}

class PlatformAuditPage {
  const PlatformAuditPage({
    required this.total,
    required this.limit,
    required this.offset,
    required this.rows,
  });
  final int total;
  final int limit;
  final int offset;
  final List<PlatformAuditRecord> rows;
}

class PlatformSupportStats {
  const PlatformSupportStats({
    this.newCount = 0,
    this.resolved = 0,
    this.closed = 0,
  });
  final int newCount;
  final int resolved;
  final int closed;
  factory PlatformSupportStats.fromJson(Map<String, dynamic> json) =>
      PlatformSupportStats(
        newCount: _integer(json['new']),
        resolved: _integer(json['resolved']),
        closed: _integer(json['closed']),
      );
}

class PlatformSupportCase {
  const PlatformSupportCase({
    required this.id,
    required this.code,
    required this.tenantId,
    required this.tenantName,
    required this.tenantSlug,
    required this.name,
    required this.phone,
    required this.type,
    required this.message,
    required this.status,
    required this.reply,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final String code;
  final int tenantId;
  final String tenantName;
  final String tenantSlug;
  final String name;
  final String phone;
  final String type;
  final String message;
  final String status;
  final String reply;
  final String createdAt;
  final String updatedAt;

  factory PlatformSupportCase.fromJson(Map<String, dynamic> json) =>
      PlatformSupportCase(
        id: _integer(json['id']),
        code: _string(json['code']),
        tenantId: _integer(json['tenant_id']),
        tenantName: _string(json['tenant_name']),
        tenantSlug: _string(json['tenant_slug']),
        name: _string(json['name']),
        phone: _string(json['phone']),
        type: _string(json['type']),
        message: _string(json['message']),
        status: _string(json['status']),
        reply: _string(json['reply']),
        createdAt: _string(json['created_at']),
        updatedAt: _string(json['updated_at']),
      );
}

class PlatformSupportPage {
  const PlatformSupportPage({
    required this.total,
    required this.limit,
    required this.offset,
    required this.stats,
    required this.rows,
  });
  final int total;
  final int limit;
  final int offset;
  final PlatformSupportStats stats;
  final List<PlatformSupportCase> rows;
}

class PlatformOwnerRepository {
  const PlatformOwnerRepository(this.api);

  final ApiClient api;

  Future<Map<String, dynamic>> fetchTenantDetails(int tenantId) async {
    try {
      final result = await api.raw(
        'GET',
        '/api/tenants/$tenantId',
        includeTenant: false,
      );
      final tenant = result['tenant'];
      if (result['ok'] == true && tenant is Map) {
        return Map<String, dynamic>.from(tenant);
      }
      if (_integer(result['id']) == tenantId && result.isNotEmpty)
        return result;
    } on ApiException catch (error) {
      if (error.status != 404 && error.status != 501) rethrow;
    }

    final list = await api.raw('GET', '/api/tenants', includeTenant: false);
    final rows = list['rows'];
    if (list['ok'] != true || rows is! List) {
      throw ApiException(
        tr('تفاصيل الصيدلية غير متاحة من السيرفر.'),
        code: 'tenant_details_not_ready',
        status: 501,
        data: list,
      );
    }
    for (final row in rows.whereType<Map>()) {
      final value = Map<String, dynamic>.from(row);
      if (_integer(value['id']) == tenantId) return value;
    }
    throw ApiException(
      tr('الصيدلية غير موجودة في القائمة.'),
      code: 'tenant_not_found',
      status: 404,
    );
  }

  Future<PlatformAuditPage> fetchAudit({
    int? tenantId,
    String action = '',
    String from = '',
    String to = '',
    String query = '',
    int limit = 100,
    int offset = 0,
  }) async {
    final response = await api.raw(
      'GET',
      '/api/admin/audit',
      query: {
        if (tenantId != null) 'tenant_id': '$tenantId',
        if (action.trim().isNotEmpty) 'action': action.trim(),
        if (from.trim().isNotEmpty) 'from': from.trim(),
        if (to.trim().isNotEmpty) 'to': to.trim(),
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'limit': '$limit',
        'offset': '$offset',
      },
      includeTenant: false,
    );
    final rows = response['rows'];
    if (response['ok'] != true || rows is! List) {
      throw ApiException(
        tr('سجل التدقيق غير متاح من السيرفر.'),
        code: 'admin_audit_not_ready',
        status: 501,
        data: response,
      );
    }
    return PlatformAuditPage(
      total: _integer(response['total']),
      limit: _integer(response['limit'] ?? limit),
      offset: _integer(response['offset'] ?? offset),
      rows: rows
          .whereType<Map>()
          .map(
            (row) =>
                PlatformAuditRecord.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList(),
    );
  }

  Future<PlatformSupportPage> fetchSupport({
    int? tenantId,
    String status = '',
    String query = '',
    int limit = 100,
    int offset = 0,
  }) async {
    final response = await api.raw(
      'GET',
      '/api/admin/support',
      query: {
        if (tenantId != null) 'tenant_id': '$tenantId',
        if (status.trim().isNotEmpty && status != 'all') 'status': status,
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'limit': '$limit',
        'offset': '$offset',
      },
      includeTenant: false,
    );
    final rows = response['rows'];
    final stats = response['stats'];
    if (response['ok'] != true || rows is! List || stats is! Map) {
      throw ApiException(
        tr('قائمة الدعم غير متاحة من السيرفر.'),
        code: 'admin_support_not_ready',
        status: 501,
        data: response,
      );
    }
    return PlatformSupportPage(
      total: _integer(response['total']),
      limit: _integer(response['limit'] ?? limit),
      offset: _integer(response['offset'] ?? offset),
      stats: PlatformSupportStats.fromJson(Map<String, dynamic>.from(stats)),
      rows: rows
          .whereType<Map>()
          .map(
            (row) =>
                PlatformSupportCase.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList(),
    );
  }

  Future<PlatformSupportCase> updateSupportCase(
    int caseId, {
    String? status,
    String? reply,
  }) async {
    final response = await api.raw(
      'POST',
      '/api/admin/support/$caseId',
      body: {
        if (status != null) 'status': status,
        if (reply != null) 'reply': reply,
      },
      includeTenant: false,
    );
    final row = response['row'];
    if (response['ok'] != true || row is! Map) {
      throw ApiException(
        tr('تعذر تحديث رسالة الدعم.'),
        code: 'admin_support_update_failed',
        status: 501,
        data: response,
      );
    }
    return PlatformSupportCase.fromJson(Map<String, dynamic>.from(row));
  }

  Future<List<PlatformLicenseSummary>> fetchLicenses() async {
    final response = await api.raw(
      'GET',
      '/api/licenses',
      includeTenant: false,
    );
    final rows = response['rows'];
    if (response['ok'] != true || rows is! List) {
      throw ApiException(
        tr('قائمة التراخيص غير متاحة من السيرفر.'),
        code: 'licenses_not_ready',
        status: 501,
        data: response,
      );
    }
    return rows
        .whereType<Map>()
        .map(
          (row) =>
              PlatformLicenseSummary.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<Map<String, dynamic>> createStandaloneLicense({
    required String clientName,
    required String ownerEmail,
    required String ownerPassword,
    required String plan,
    String placeName = '',
    String? expiresAt,
    int? maxBranches,
    int? maxUsers,
    int? maxActivations,
  }) => api.raw(
    'POST',
    '/api/licenses',
    body: {
      'client_name': clientName,
      'owner_email': ownerEmail,
      'owner_password': ownerPassword,
      'license_type': 'local',
      'plan': plan,
      if (placeName.trim().isNotEmpty) 'place_name': placeName.trim(),
      if (expiresAt != null) 'expires_at': expiresAt,
      if (maxBranches != null) 'max_branches': maxBranches,
      if (maxUsers != null) 'max_users': maxUsers,
      if (maxActivations != null) 'max_activations': maxActivations,
    },
    includeTenant: false,
  );

  Future<Map<String, dynamic>> renewStandaloneLicense({
    required int licenseId,
    String? plan,
    String? expiresAt,
    int? extendDays,
    int? maxBranches,
    int? maxUsers,
    int? maxDevices,
    String? ownerEmail,
    String? ownerPassword,
    String? ownerName,
  }) => api.raw(
    'POST',
    '/api/licenses/$licenseId/renew',
    body: {
      if (plan != null) 'plan': plan,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (extendDays != null) 'extend_days': extendDays,
      if (maxBranches != null) 'max_branches': maxBranches,
      if (maxUsers != null) 'max_users': maxUsers,
      if (maxDevices != null) 'max_devices': maxDevices,
      if (ownerEmail != null) 'owner_email': ownerEmail,
      if (ownerPassword != null) 'owner_password': ownerPassword,
      if (ownerName != null) 'owner_name': ownerName,
    },
    includeTenant: false,
  );

  Future<Map<String, dynamic>> setLicenseState(
    int licenseId,
    String action, {
    String reason = '',
  }) {
    if (!const {'activate', 'deactivate', 'revoke'}.contains(action)) {
      throw ArgumentError.value(action, 'action', 'Unsupported license action');
    }
    return api.raw(
      'POST',
      '/api/licenses/$licenseId/$action',
      body: {if (reason.trim().isNotEmpty) 'reason': reason.trim()},
      includeTenant: false,
    );
  }

  Future<Map<String, dynamic>> fetchPlatformSettings() async {
    final response = await api.raw(
      'GET',
      '/api/settings',
      includeTenant: false,
    );
    final settings = response['settings'];
    if (response['ok'] != true || settings is! Map) {
      throw ApiException(
        tr('إعدادات المنصة غير متاحة من السيرفر.'),
        code: 'platform_settings_not_ready',
        status: 501,
        data: response,
      );
    }
    return Map<String, dynamic>.from(settings);
  }

  Future<Map<String, dynamic>> updatePlatformSettings(
    Map<String, dynamic> changes,
  ) async {
    final response = await api.raw(
      'POST',
      '/api/settings',
      body: changes,
      includeTenant: false,
    );
    final settings = response['settings'];
    if (response['ok'] != true || settings is! Map) {
      throw ApiException(
        tr('استجابة حفظ إعدادات المنصة غير جاهزة من السيرفر.'),
        code: 'platform_settings_not_ready',
        status: 501,
        data: response,
      );
    }
    return Map<String, dynamic>.from(settings);
  }

  Future<PlatformOwnerSnapshot> fetchSummary({int? expiringWithinDays}) async {
    final result = await api.raw(
      'GET',
      '/api/tenants?view=summary',
      query: expiringWithinDays == null
          ? null
          : {'expiring': '$expiringWithinDays'},
      includeTenant: false,
    );
    return PlatformOwnerSnapshot.fromJson(result);
  }

  Future<List<PlatformPlanOption>> fetchPlans() async {
    final response = await api.raw(
      'GET',
      '/api/app/plans',
      includeTenant: false,
    );
    final plans = response['plans'];
    if (response['ok'] != true || plans is! List) {
      throw ApiException(
        tr('قائمة الباقات غير متاحة من السيرفر.'),
        code: 'plans_not_ready',
        status: 501,
      );
    }
    return plans
        .whereType<Map>()
        .map(
          (plan) =>
              PlatformPlanOption.fromJson(Map<String, dynamic>.from(plan)),
        )
        .where((plan) => plan.id.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>> renewTenant(
    int tenantId, {
    required String plan,
    int addonBranches = 0,
    int addonDevices = 0,
  }) => api.raw(
    'POST',
    '/api/tenants/$tenantId/renew',
    body: {
      'plan': plan,
      'addon_branches': addonBranches,
      'addon_devices': addonDevices,
    },
    includeTenant: false,
  );

  Future<Map<String, dynamic>> changePlan(
    int tenantId,
    String plan, {
    int addonBranches = 0,
    int addonDevices = 0,
  }) => api.raw(
    'POST',
    '/api/tenants/$tenantId/plan',
    body: {
      'plan': plan,
      'addon_branches': addonBranches,
      'addon_devices': addonDevices,
    },
    includeTenant: false,
  );

  Future<Map<String, dynamic>> createTenant({
    required String name,
    required String slug,
    required String ownerEmail,
    required String ownerPassword,
    required String plan,
    int addonBranches = 0,
    int addonDevices = 0,
    String placeName = '',
    String ownerPhone = '',
    int? maxDevices,
  }) => api.raw(
    'POST',
    '/api/tenants',
    body: {
      'name': name,
      'slug': slug,
      'owner_email': ownerEmail,
      'owner_password': ownerPassword,
      'plan': plan,
      'addon_branches': addonBranches,
      'addon_devices': addonDevices,
      if (placeName.trim().isNotEmpty) 'place_name': placeName.trim(),
      if (ownerPhone.trim().isNotEmpty) 'owner_phone': ownerPhone.trim(),
      if (maxDevices != null) 'max_devices': maxDevices,
    },
    includeTenant: false,
  );

  Future<Map<String, dynamic>> scheduleTenantDelete(
    int tenantId,
    String slug,
  ) => api.raw(
    'POST',
    '/api/tenants/$tenantId/delete',
    body: {'confirm': slug},
    includeTenant: false,
  );

  Future<Map<String, dynamic>> cancelTenantDelete(int tenantId) => api.raw(
    'POST',
    '/api/tenants/$tenantId/cancel-delete',
    body: const {},
    includeTenant: false,
  );

  /// الحذف النهائي: بيتطلب **باسورد المالك**، والسيرفر هو اللي بيتحقق منه.
  /// مابنبعتش اسم الصيدلية خلاص — عشان مايبقاش فيه طريق حذف من غير الباسورد.
  Future<Map<String, dynamic>> purgeTenant(int tenantId, String ownerPassword) =>
      api.raw(
        'POST',
        '/api/tenants/$tenantId/purge',
        body: {'owner_password': ownerPassword},
        includeTenant: false,
      );

  Future<List<PlatformTenantUser>> fetchTenantUsers(int tenantId) async {
    final result = await api.raw(
      'GET',
      '/api/tenants/$tenantId/users',
      includeTenant: false,
    );
    final rows = result['rows'];
    if (result['ok'] != true || rows is! List) {
      throw ApiException(
        tr('قائمة حسابات الصيدلية لسه مش جاهزة من السيرفر.'),
        code: 'tenant_users_not_ready',
        status: 501,
        data: result,
      );
    }
    return rows
        .whereType<Map>()
        .map(
          (row) => PlatformTenantUser.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<Map<String, dynamic>> createTenantUser(
    int tenantId,
    Map<String, dynamic> body,
  ) => api.raw(
    'POST',
    '/api/tenants/$tenantId/users',
    body: body,
    includeTenant: false,
  );

  Future<Map<String, dynamic>> updateTenantUser(
    int tenantId,
    int userId,
    Map<String, dynamic> body,
  ) => api.raw(
    'PUT',
    '/api/tenants/$tenantId/users/$userId',
    body: body,
    includeTenant: false,
  );

  Future<List<PlatformDeviceSummary>> fetchTenantDevices(int tenantId) async {
    final result = await api.raw(
      'GET',
      '/api/tenants/$tenantId/devices',
      includeTenant: false,
    );
    final rows = result['rows'];
    if (result['ok'] != true || rows is! List) {
      throw ApiException(
        tr('قائمة الأجهزة لسه مش جاهزة من السيرفر.'),
        code: 'tenant_devices_not_ready',
        status: 501,
        data: result,
      );
    }
    return rows
        .whereType<Map>()
        .map(
          (row) =>
              PlatformDeviceSummary.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<Map<String, dynamic>> revokeTenantDevice(
    int tenantId,
    String installId,
  ) => api.raw(
    'POST',
    '/api/tenants/$tenantId/devices/$installId/revoke',
    body: const {},
    includeTenant: false,
  );

  Future<Map<String, dynamic>> suspendTenant(
    int tenantId, {
    String reason = '',
  }) => api.raw(
    'POST',
    '/api/tenants/$tenantId/suspend',
    body: {if (reason.trim().isNotEmpty) 'reason': reason.trim()},
    includeTenant: false,
  );

  Future<Map<String, dynamic>> activateTenant(int tenantId) => api.raw(
    'POST',
    '/api/tenants/$tenantId/activate',
    body: const {},
    includeTenant: false,
  );
}
