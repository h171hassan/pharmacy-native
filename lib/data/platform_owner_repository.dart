import 'api_client.dart';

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

class PlatformDeviceSummary {
  const PlatformDeviceSummary({
    required this.installId,
    required this.deviceName,
    required this.userEmail,
    required this.lastSeenAt,
  });

  final String installId;
  final String deviceName;
  final String userEmail;
  final String lastSeenAt;

  factory PlatformDeviceSummary.fromJson(Map<String, dynamic> json) =>
      PlatformDeviceSummary(
        installId: _string(json['install_id']),
        deviceName: _string(json['device_name']),
        userEmail: _string(json['user_email']),
        lastSeenAt: _string(json['last_seen_at']),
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
    );
  }

  bool get neverExpires => expiresAt.trim().isEmpty;
  bool get isDisabled =>
      const {'disabled', 'suspended'}.contains(effectiveStatus.toLowerCase());
}

class PlatformOwnerSnapshot {
  const PlatformOwnerSnapshot({required this.stats, required this.tenants});

  final PlatformTenantStats stats;
  final List<PlatformTenantSummary> tenants;

  factory PlatformOwnerSnapshot.fromJson(Map<String, dynamic> json) {
    if (json['ok'] != true || json['stats'] is! Map || json['rows'] is! List) {
      throw ApiException(
        'استجابة لوحة المالك لسه ناقصة من السيرفر.',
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

class PlatformOwnerRepository {
  const PlatformOwnerRepository(this.api);

  final ApiClient api;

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
        'قائمة الباقات غير متاحة من السيرفر.',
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

  Future<Map<String, dynamic>> renewTenant(int tenantId) => api.raw(
    'POST',
    '/api/tenants/$tenantId/renew',
    body: const {},
    includeTenant: false,
  );

  Future<Map<String, dynamic>> changePlan(int tenantId, String plan) => api.raw(
    'POST',
    '/api/tenants/$tenantId/plan',
    body: {'plan': plan},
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
