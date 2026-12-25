import 'package:flutter/material.dart';

import '../data/account_repository.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../data/platform_owner_repository.dart';
import '../data/storage.dart';
import '../app/app_prefs.dart';
import '../screens/home_screen.dart';
import '../features/platform/platform_owner_home_screen.dart';

/// اختيار شاشة ما بعد الدخول مبني على flag الخادم `user.is_super`، وليس دور `owner`.
/// RootGate يستخدم نفس الشاشة بعد الدخول الجديد وبعد استعادة الجلسة المحفوظة.
class AuthenticatedLanding extends StatelessWidget {
  const AuthenticatedLanding({
    super.key,
    required this.user,
    required this.license,
    required this.settings,
    required this.onLogout,
    required this.bootstrapKeys,
    required this.versionLabel,
    required this.onSync,
    required this.api,
    required this.pullNote,
    required this.prefs,
    required this.onProfileUpdated,
    this.ownerRepository,
    this.accountRepository,
  });

  final SessionUser user;
  final LicenseStatus? license;
  final AppSettings settings;
  final Future<void> Function() onLogout;
  final List<String> bootstrapKeys;
  final String versionLabel;
  final Future<String> Function()? onSync;
  final ApiClient api;
  final String? pullNote;
  final AppPrefs prefs;
  final ValueChanged<AccountProfile> onProfileUpdated;
  final PlatformOwnerRepository? ownerRepository;
  final AccountRepository? accountRepository;

  @override
  Widget build(BuildContext context) {
    // المالك العام: واجهة منصة بس — مفيش أي محتوى صيدلية حتى لو فيه صيدلية
    // مفعّلة على الجهاز. حساب الصيدلية: HomeScreen بكل أقسامه زي ما هو.
    if (user.isSuper) {
      return PlatformOwnerHomeScreen(
        user: user,
        settings: settings,
        api: api,
        prefs: prefs,
        onLogout: onLogout,
        onProfileUpdated: onProfileUpdated,
        repository: ownerRepository,
        accountRepository: accountRepository,
      );
    }
    return HomeScreen(
      user: user,
      license: license,
      settings: settings,
      onLogout: onLogout,
      bootstrapKeys: bootstrapKeys,
      versionLabel: versionLabel,
      onSync: onSync,
      api: api,
      pullNote: pullNote,
      prefs: prefs,
      onProfileUpdated: onProfileUpdated,
      ownerRepository: ownerRepository,
      accountRepository: accountRepository,
    );
  }
}
