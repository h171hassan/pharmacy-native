# نظام الصيدلية — تطبيق أصلي (Flutter)

تطبيق أصلي للأندرويد (وويندوز من نفس الكود) لنظام الصيدلية، عربي RTL، بنفس هوية النظام
(الأخضر `#0a7c5c` / `#075f47`) وخط Tajawal المضمّن.

## الحالة: المراحل 1–3

- شاشة تفعيل: اختيار الصيدلية من دليل (بحث debounce ٤٠٠ مللي على `GET /api/public/pharmacies?q=`)
  أو «مالك عام»، مفتاح ترخيص `PHARM2…`، اسم الجهاز، تخزين التفعيل والـslug محليًا.
- شاشة دخول: بريد + كلمة مرور أو PIN، كوكي `pharm_session` محفوظ على الجهاز.
- شاشة رئيسية: بيانات المستخدم/الدور/الفروع + حالة الترخيص + شبكة الـ١٠ مراحل.
- طبقة SQLite محلية (`lib/data/local_db.dart`) + تخزين الإعدادات/الجلسة.

### المرحلة 2 — الأصناف والتشغيلات والبدائل
قائمة أصناف ببحث وفلتر، تفاصيل الصنف، التشغيلات بترتيب FEFO، بدائل (ربط يدوي أو نفس المادة الفعالة)،
إضافة/تعديل صنف وتشغيلة. كل كتابة → SQLite + `outbox` في نفس الترانزاكشن (`SyncEngine` بيبعتها).

### الطباعة
واجهة واحدة `ReceiptPrinter` بـ٣ منفذين + طباعة النظام:
- `TcpEscPosTransport` — طابعة حرارية على الشبكة (بورت 9100).
- `BluetoothEscPosTransport` — ESC/POS بلوتوث (SPP) عبر جسر Kotlin.
- `UsbEscPosTransport` — ESC/POS عبر USB host.
- `SystemPrintReceiptPrinter` — طباعة عادية (نص/PDF).
الأذونات (بلوتوث/USB) اختيارية وبتتطلب وقت الاستخدام، والإعدادات فيها اختيار الجهاز وتجربة طباعة.

### المرحلة 3 — الكاشير
بحث/باركود، سلة (شريط/علبة)، خصم سطر وخصم فاتورة، دفع كاش/كارت/محفظة مع الباقي،
خصم FEFO من التشغيلات داخل ترانزاكشن واحد، فاتورة + سطور محفوظة محليًا، تعليق/استكمال فواتير.

## التشغيل والبناء

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release            # APK
flutter build appbundle --release      # AAB لمتجر جوجل بلاي
flutter build windows --release        # لازم يشتغل على ويندوز نفسه
```

### المتطلبات
- Flutter 3.50.4 (stable) — Dart 3.14
- JDK 17
- Android SDK: platforms 35 و36، build-tools 36.0.0، platform-tools
- مش محتاج NDK (مشال من `android/app/build.gradle.kts` عن قصد — مفيش كود native)

### التوقيع
مفيش keystore في المستودع. للبناء للنشر:
```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```
وحط في `android/key.properties` (مش بيتعمله commit):
```
storeFile=/absolute/path/upload-keystore.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

### الإعدادات
- عنوان الخادم في مكان واحد بس: `lib/app/app_config.dart` (`AppConfig.baseUrl`).
  لنقل السيرفر: `flutter build apk --release --dart-define=SERVER_URL=https://new-host.example`
  (أو غيّر القيمة الافتراضية في نفس الملف). الأجهزة اللي محفوظ عليها العنوان القديم بتتحدّث
  تلقائيًا عند التشغيل، وأي عنوان خاص بعميل بيتسيب زي ما هو. لسه فيه «إعدادات متقدمة» في شاشة التفعيل
  لتغيير العنوان يدويًا على الجهاز.
- مسار الصيدلية (`t=slug`) بيتحدد مرة واحدة وقت التفعيل وبيتخزن على الجهاز.
- مفيش أي مفاتيح أو أسرار في الكود.

## البنية
```
lib/
  app/        theme.dart (الهوية) · root_gate.dart (مسار: فحص ← تفعيل ← دخول ← رئيسية)
  data/       api_client.dart · models.dart · storage.dart · local_db.dart
              license_key.dart (فحص PHARM2) · pharmacy_directory.dart (دليل الصيدليات)
  screens/    activation_screen.dart · login_screen.dart · home_screen.dart
  widgets/    common.dart
test/         11+ اختبار وحدة (parsing المفتاح، عقد الـAPI، الدليل، الكوكي)
```

## نسخة ويندوز (Windows desktop)

### المتطلبات على جهاز البناء
- Windows 10/11 (64-bit).
- Flutter 3.35+ (stable) و Visual Studio 2022 مع حزمة **Desktop development with C++**
  (MSVC v143 + Windows 10/11 SDK + CMake). من غيرها `flutter build windows` بيرفض.
- مفيش NDK ولا Java مطلوبين لنسخة ويندوز.

### البناء
```bat
flutter pub get
flutter build windows --release
```
الناتج: `build\windows\x64\runner\Release\pharmacy_native.exe`
ومعاه `flutter_windows.dll` و`data\` و`sqlite3.dll` — لازم يتوزعوا **كأرشيف واحد** في نفس المجلد،
مش الـexe لوحده.

### حاجات خاصة بويندوز (متغطاة في الكود)
- **قاعدة البيانات**: على ويندوز/لينكس/ماك التطبيق بيستخدم SQLite عبر FFI (`sqflite_common_ffi`)
  بدل sqflite بتاع الموبايل، بنفس الملف والجداول والترحيلات.
  مسار الملف: `%APPDATA%\<app>\pharmacy_native\pharmacy_native.db` (بيتبني في
  `LocalDb.databasePathForPlatform`). نسخة احتياطية = نسخ الملف ده والتطبيق مقفول.
- **الطباعة**: نوع جديد في إعدادات الطباعة «طابعة ويندوز مثبتة (خام ESC/POS)».
  التطبيق بيقرأ أسماء الطابعات المثبتة بـ`Get-Printer`، وبيبعت بايتات ESC/POS خام
  للطابعة عبر `winspool.drv` (StartDocPrinter بـ`RAW`) — نفس طريقة برامج الكاشير.
  لو الطابعة شبكة، ممكن كمان تختار «طابعة حرارية على الشبكة» وIP:9100 وده شغال زي الموبايل.
- **قارئ الباركود**: قارئ USB (keyboard wedge) شغال زي الكيبورد، مش محتاج إعداد.
- **بلوتوث/USB المباشر**: خاص بأندرويد (جسر Kotlin)، مش متاح على ويندوز — استخدم
  نوع «ويندوز» أو «شبكة».
- **الخط**: خط Tajawal مضمّن في الأصول، فالواجهة العربية مش معتمدة على خطوط النظام.

### التحقق قبل التسليم
- شغّل `flutter test` (١٤٠+ اختبار، منهم اختبارات مسار قاعدة ويندوز وسكربت الطباعة الخام).
- جرّب على الجهاز: تفعيل بمفتاح test-pharmacy، دخول، فتح وردية، بيعة، إيصال على الطابعة،
  إغلاق وردية، وتقرير.

## اختبارات التكامل (لايف)
كل سكربتات `integration/` بتاخد عنوان السيرفر من `--dart-define` (مفيش عنوان مكتوب في أي سكربت):

```
flutter test integration/live_api_test.dart \
  --dart-define=SERVER_URL=https://your-host.example \
  --dart-define=PHARM_TENANT=test-pharmacy \
  --dart-define=PHARM_DEVICE=test-desk-1 \
  --dart-define=PHARM_EMAIL=... --dart-define=PHARM_PASSWORD=...
```

`PHARM_BASE` لسه مقبولة كبديل قديم لنفس القيمة (لو حد عنده أوامر قديمة).
