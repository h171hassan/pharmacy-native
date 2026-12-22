import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/startup_router.dart';
import 'package:pharmacy_native/data/models.dart';

const _validDevice = LicenseStatus(raw: {}, valid: true, activated: true, deviceActivated: true, deviceActivationRequired: false);
const _needsDevice = LicenseStatus(raw: {}, valid: true, activated: true, deviceActivated: false, deviceActivationRequired: true);

void main() {
  group('أول تشغيل', () {
    test('جهاز جديد (مفيش تفعيل ولا جلسة) → شاشة التفعيل', () {
      final screen = StartupRouter.decide(
        hasLocalActivation: false,
        hasSession: false,
        license: _validDevice,
        serverReachable: true,
      );
      expect(screen, StartupScreen.activation);
    });

    test('جهاز جديد وفيه جلسة قديمة بايتة → شاشة التفعيل برضه', () {
      final screen = StartupRouter.decide(
        hasLocalActivation: false,
        hasSession: true,
        license: _validDevice,
        serverReachable: true,
      );
      expect(screen, StartupScreen.activation, reason: 'الجلسة لوحدها مش بتعدّي للدخول');
    });

    test('جهاز جديد والنت واقع → شاشة التفعيل (مش الدخول)', () {
      final screen = StartupRouter.decide(
        hasLocalActivation: false,
        hasSession: false,
        license: null,
        serverReachable: false,
      );
      expect(screen, StartupScreen.activation);
    });
  });

  group('بعد التفعيل', () {
    test('مفعّل ومفيش جلسة → الدخول', () {
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: false, license: _validDevice, serverReachable: true),
        StartupScreen.login,
      );
    });

    test('مفعّل وفيه جلسة → الرئيسية', () {
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: true, license: _validDevice, serverReachable: true),
        StartupScreen.home,
      );
    });

    test('تفعيل محفوظ بس السيرفر بيقول الجهاز مش مفعّل → التفعيل', () {
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: true, license: _needsDevice, serverReachable: true),
        StartupScreen.activation,
      );
    });

    test('ترخيص سليم بس الجهاز مش مفعّل → التفعيل (مش الدخول)', () {
      const lic = LicenseStatus(raw: {}, valid: true, activated: true, deviceActivated: false, deviceActivationRequired: false);
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: false, license: lic, serverReachable: true),
        StartupScreen.activation,
      );
    });

    test('أوفلاين وفيه تفعيل محفوظ → الدخول', () {
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: false, license: null, serverReachable: false),
        StartupScreen.login,
      );
    });
  });

  group('ترخيص المالك (مفيش تفعيل جهاز)', () {
    test('مالك عام سليم من غير device_activated → الدخول (مش التفعيل)', () {
      const owner = LicenseStatus(
        raw: {},
        valid: true,
        activated: true,
        deviceActivated: false,
        deviceActivationRequired: false,
        plan: 'owner',
      );
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: false, license: owner, serverReachable: true),
        StartupScreen.login,
      );
    });

    test('grandfathered من غير plan owner → الدخول برضه', () {
      const grand = LicenseStatus(
        raw: {},
        valid: true,
        activated: true,
        deviceActivated: false,
        deviceActivationRequired: false,
        grandfather: true,
      );
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: true, license: grand, serverReachable: true),
        StartupScreen.home,
      );
    });

    test('مالك منتهي → التفعيل', () {
      const expired = LicenseStatus(
        raw: {},
        valid: true,
        expired: true,
        activated: true,
        plan: 'owner',
      );
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: false, license: expired, serverReachable: true),
        StartupScreen.activation,
      );
    });

    test('لو السيرفر طالب تفعيل جهاز صريح → التفعيل حتى لو plan owner', () {
      const ownerNeedsDevice = LicenseStatus(
        raw: {},
        valid: true,
        activated: true,
        deviceActivated: false,
        deviceActivationRequired: true,
        plan: 'owner',
      );
      expect(
        StartupRouter.decide(
            hasLocalActivation: true,
            hasSession: false,
            license: ownerNeedsDevice,
            serverReachable: true),
        StartupScreen.activation,
      );
    });

    test('صيدلية عادية من غير device_activated → التفعيل زي ما هي', () {
      const pharmacy = LicenseStatus(
        raw: {},
        valid: true,
        activated: true,
        deviceActivated: false,
        plan: 'monthly',
      );
      expect(
        StartupRouter.decide(
            hasLocalActivation: true, hasSession: false, license: pharmacy, serverReachable: true),
        StartupScreen.activation,
      );
    });
  });
}
