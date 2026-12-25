import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'api_client.dart';
import 'models.dart';
import '../app/i18n.dart';

String _profileString(Object? value) => value == null ? '' : value.toString();
bool _profileBool(Object? value) =>
    value == true || value == 1 || value == '1' || value == 'true';
int _profileInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

class AccountProfile {
  const AccountProfile({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.tenantId,
    required this.isSuper,
    required this.avatar,
  });

  final int id;
  final String name;
  final String email;
  final String phone;
  final String role;
  final int? tenantId;
  final bool isSuper;
  final String avatar;

  factory AccountProfile.fromJson(Map<String, dynamic> json) => AccountProfile(
    id: _profileInt(json['id']),
    name: _profileString(json['name']),
    email: _profileString(json['email']),
    phone: _profileString(json['phone']),
    role: _profileString(json['role']),
    tenantId: json['tenant_id'] == null ? null : _profileInt(json['tenant_id']),
    isSuper: _profileBool(json['is_super']),
    avatar: _profileString(json['avatar']),
  );

  factory AccountProfile.fromSessionUser(SessionUser user) => AccountProfile(
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    role: user.role,
    tenantId: _profileInt(user.raw['tenant_id']) == 0
        ? null
        : _profileInt(user.raw['tenant_id']),
    isSuper: user.isSuper,
    avatar: _profileString(user.raw['avatar']),
  );

  String get initials {
    final pieces = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .toList();
    if (pieces.isEmpty) return '?';
    return pieces.map((part) => String.fromCharCode(part.runes.first)).join();
  }

  Uint8List? get avatarBytes {
    if (!avatar.startsWith('data:image/')) return null;
    final comma = avatar.indexOf(',');
    if (comma < 0) return null;
    try {
      return base64Decode(avatar.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }
}

class AccountRepository {
  const AccountRepository(this.api);

  final ApiClient api;

  Future<AccountProfile> fetchCurrent() async {
    final response = await api.raw('GET', '/api/me', includeTenant: false);
    final user = response['user'];
    if (response['ok'] != true || user is! Map) {
      throw ApiException(
        tr('استجابة الحساب الشخصي غير جاهزة من السيرفر.'),
        code: 'profile_not_ready',
        status: 501,
        data: response,
      );
    }
    return AccountProfile.fromJson(Map<String, dynamic>.from(user));
  }

  Future<AccountProfile> updateProfile({
    String? name,
    String? phone,
    String? email,
    String? currentPassword,
    String? avatar,
  }) async {
    final body = <String, dynamic>{
      if (name != null) 'name': name,
      if (phone != null) 'phone': phone,
      if (email != null) 'email': email,
      if (currentPassword != null) 'current_password': currentPassword,
      if (avatar != null) 'avatar': avatar,
    };
    if (body.isEmpty) throw ArgumentError('No profile changes were provided.');
    final response = await api.raw(
      'PATCH',
      '/api/me',
      body: body,
      includeTenant: false,
    );
    final user = response['user'];
    if (response['ok'] != true || user is! Map) {
      throw ApiException(
        tr('استجابة تحديث الحساب غير جاهزة من السيرفر.'),
        code: 'profile_not_ready',
        status: 501,
        data: response,
      );
    }
    return AccountProfile.fromJson(Map<String, dynamic>.from(user));
  }

  Future<void> changePassword({
    required String current,
    required String next,
  }) async {
    await api.raw(
      'POST',
      '/api/change-password',
      body: {'current': current, 'next': next},
      includeTenant: false,
    );
  }
}

class ProfileAvatarProcessor {
  ProfileAvatarProcessor._();

  static const int maxDataUriCharacters = 200000;
  static const int maxSourceBytes = 8 * 1024 * 1024;

  /// Crops to a centered square and produces a small JPEG data-URI for PATCH /api/me.
  static String toDataUri(Uint8List sourceBytes) {
    if (sourceBytes.isEmpty || sourceBytes.length > maxSourceBytes) {
      throw FormatException(tr('الصورة كبيرة جدًا أو غير صالحة.'));
    }
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) throw FormatException(tr('الصورة غير مدعومة.'));

    for (final size in const [256, 224, 192]) {
      final square = img.copyResizeCropSquare(
        decoded,
        size: size,
        interpolation: img.Interpolation.average,
      );
      for (final quality in const [82, 72, 62, 52, 42]) {
        final compressed = img.encodeJpg(square, quality: quality);
        final uri = 'data:image/jpeg;base64,${base64Encode(compressed)}';
        if (uri.length <= maxDataUriCharacters) return uri;
      }
    }
    throw FormatException(tr('تعذر ضغط الصورة للحجم المسموح.'));
  }
}
