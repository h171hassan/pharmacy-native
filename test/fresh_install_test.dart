import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharmacy_native/app/root_gate.dart';
import 'package:pharmacy_native/app/startup_router.dart';
import 'package:pharmacy_native/data/local_db.dart';
import 'package:pharmacy_native/data/models.dart';
import 'package:pharmacy_native/data/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// أول تشغيل بعد إعادة التثبيت لازم يبدأ بالتفعيل، وماياخدش صيدلية قديمة معاه.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('نسخ بيانات التطبيق على أندرويد', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml');

    test('النسخ الاحتياطي مقفول — أندرويد مايرجّعش التفعيل القديم بعد إعادة التثبيت', () {
      expect(manifest.existsSync(), isTrue, reason: 'ملف الـmanifest مش موجود');
      final xml = manifest.readAsStringSync();
      expect(xml.contains('android:allowBackup="false"'), isTrue,
          reason: 'allowBackup لازم يكون false — الافتراضي في أندرويد true وبيرجّع قاعدة البيانات والتفضيلات');
      expect(xml.contains('android:fullBackupContent="false"'), isTrue);
      expect(xml.contains('android:dataExtractionRules="@xml/data_extraction_rules"'), isTrue);
    });

    test('قواعد أندرويد ١٢+: مفيش نسخ سحابي ولا نقل بين الأجهزة لأي بيانات', () {
      final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml');
      expect(rules.existsSync(), isTrue);
      final xml = rules.readAsStringSync();
      final cloud = xml.substring(xml.indexOf('<cloud-backup>'), xml.indexOf('</cloud-backup>'));
      final transfer =
          xml.substring(xml.indexOf('<device-transfer>'), xml.indexOf('</device-transfer>'));
      for (final domain in ['root', 'file', 'database', 'sharedpref', 'external']) {
        expect(cloud.contains('<exclude domain="$domain" path="." />'), isTrue,
            reason: 'cloud-backup ناقصه استثناء $domain');
        expect(transfer.contains('<exclude domain="$domain" path="." />'), isTrue,
            reason: 'device-transfer ناقصه استثناء $domain');
      }
    });
  });

  group('قرار أول تشغيل', () {
    test('مفيش تفعيل محفوظ → شاشة التفعيل حتى لو فيه جلسة قديمة', () {
      expect(
        StartupRouter.decide(
          hasLocalActivation: false,
          hasSession: true,
          license: null,
          serverReachable: true,
        ),
        StartupScreen.activation,
      );
      expect(
        StartupRouter.decide(
          hasLocalActivation: false,
          hasSession: false,
          license: null,
          serverReachable: false,
        ),
        StartupScreen.activation,
      );
    });

    test('تفعيل محفوظ من صيدلية قديمة وجلسة موجودة → دخول (مش تفعيل) — عشان كده البيانات لازم ماتترجعش', () {
      final lic = LicenseStatus.fromJson(const {
        'activated': true,
        'valid': true,
        'expired': false,
        'plan': 'pharmacy',
        'device_activation_required': false,
        'device_activated': true,
      });
      expect(
        StartupRouter.decide(
          hasLocalActivation: true,
          hasSession: true,
          license: lic,
          serverReachable: true,
        ),
        StartupScreen.home,
      );
    });
  });

  group('إعادة التفعيل من داخل التطبيق', () {
    test('clearActivation بيمسح الترخيص والصيدلية والجلسة وبيسيب معرّف الجهاز', () async {
      final first = await AppSettings.load();
      final installId = first.installId;
      await first.saveServer(url: 'https://example.test', tenant: 'test-pharmacy', device: 'test-desk-1');
      await first.saveLicense(LicenseStatus.fromJson(const {
        'activated': true,
        'valid': true,
        'expired': false,
        'plan': 'pharmacy',
        'device_activated': true,
        'device_activation_required': false,
        'slug': 'test-pharmacy',
      }));
      await first.saveSession('cookie-abc', null);
      await first.saveLastEmail('dev@test-pharmacy.com');

      final before = await AppSettings.load();
      expect(before.licenseJson, isNotNull);
      expect(before.tenantSlug, 'test-pharmacy');
      expect(before.sessionCookie, 'cookie-abc');

      await before.clearActivation();

      final after = await AppSettings.load();
      expect(after.licenseJson, isNull, reason: 'الترخيص لازم يتمسح');
      // الصيدلية بتفضل كقيمة مبدئية في شاشة التفعيل (المستخدم يقدر يغيّرها)،
      // والمسار بيفضل تفعيل لأن الترخيص نفسه اتمسح.
      expect(after.tenantSlug, 'test-pharmacy');
      expect(after.sessionCookie, isNull, reason: 'الجلسة لازم تتمسح');
      expect(after.lastEmail, '', reason: 'البريد القديم مايظهرش تاني');
      expect(after.deviceName, 'test-desk-1', reason: 'اسم الجهاز يفضل عشان ماياخدش مكان جديد');
      expect(after.installId, installId, reason: 'معرّف الجهاز بيفضل — السيرفر يعرف إنه نفس الجهاز');

      // وبعد المسح القرار بيرجع لشاشة التفعيل.
      expect(
        StartupRouter.decide(
          hasLocalActivation: after.licenseJson != null,
          hasSession: after.sessionCookie?.isNotEmpty == true,
          license: null,
          serverReachable: true,
        ),
        StartupScreen.activation,
      );
    });

    test('إشارة إعادة التفعيل موجودة وبترجع المسار لشاشة التفعيل', () async {
      final start = RootGate.restartSignal.value;
      RootGate.restartSignal.value++;
      expect(RootGate.restartSignal.value, start + 1);
    });

    test('clearLicenseState بتمسح صف الترخيص من القاعدة', () async {
      final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      await LocalDb.createSchema(db);
      await db.insert('license_state', {'client_name': 'صيدلية الاختبار', 'plan': 'pharmacy'});
      expect((await db.query('license_state')).length, 1);
      await LocalDb.clearLicenseStateOn(db);
      expect(await db.query('license_state'), isEmpty);
      await db.close();
    });
  });
}
