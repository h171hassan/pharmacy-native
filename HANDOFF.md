# حالة المشروع — نقطة توقف (آخر تحديث: 2026-12-22 17:10)

## الإصدار
`1.2.0+7` — zip اتبعت للمالك: `pharmacy_native_1.2.0_7.zip` (1.73MB، 269 ملف، pubspec.lock sha256 ee52ffd5…).
`flutter analyze` = 0 · 230 اختبار وحدة ناجح.

## خلص واتجرب حقيقي على test-pharmacy
- مزامنة أوفلاين كاملة (اختبار قطع شبكة: 3 عمليات → pushed=3 ثم pushed=0 بدون تكرار، فاتورة TESTPHARMA-000070).
- فاتورة بالوحدات + كاش/كارت/محفظة (000066/000067/000068).
- أمر شراء كامل (شاشة + أوفلاين + مزامنة) — PO-6-MXYTYZGS-991.
- بنود المرتب (جزاء/مكافأة) + كشف لكل موظف + `/api/payroll`.
- دورة التحويل (إنشاء → موافقة → approved مع الوقت) + أزرار مقيّدة بالدور والفرع + شارة الوارد.
- مخزون الفروع في الكاشير («متوفر في: … (X)») + زرار طلب تحويل.
- الحسابات العامة: ميزان مراجعة/دليل/دفتر يومية (قراءة فقط).
- الرئيسية: اتشالت بطاقة «التطبيق كامل» وتصحيح عنوان «أقسام النظام».
- `formatPacks` + اختبارات (`lib/app/qty_format.dart`).

## ناقص (مرتب بالأولوية)
1. **الترجمة**: ~200 نص عربي لسه من غير `tr()` أو من غير مدخل في `strings_en.dart`.
   أكتر الملفات: `settings_screen` (161)، `pos_screen` (87)، `receipt` (74)، `insurance_screen` (62)، `reports_screen` (49)، `attendance_screen` (47)، `branches_screen` (45)، `employee_detail_screen` (44).
   ملاحظة: بعد أي wrap لازم const-strip loop (الـwrap بيكسر `const`).
2. **عرض «علب + شريط» في الجرد والتقارير** (اتعمل في الكاشير/المخزون/النواقص).
3. **جرد بكسر متجرب** (جرد حقيقي فيه كسور).
4. **سبب الرفض على السيرفر** — `/api/transfers` بيرجّع note فاضي للمرفوض؛ محتاج السيرفر يخزّنه.
5. **تقارير الحسابات الجديدة** (ledger/pnl/balance-sheet/cashbook/check) لما تنزل.
6. **`/api/branches-stock`**: بيرجّع أسماء من غير معرّفات + صفوف مكررة → المطابقة بالاسم دلوقتي.
7. **الوحدة الافتراضية «علبة» في الجرد/التحويلات** (الكاشير والأصناف اتعملوا).

## مهام لسه ما اتبدأتش
- إشعار حقيقي (مش شارة) للفرع المطلوب منه التحويل.
- القيد اليدوي للمالك في الحسابات.

## مفاتيح الاختبار
- السيرفر: `https://pharmacy-system.medicalstore-pharmacy.workers.dev` · tenant `test-pharmacy` · device `test-desk-1`
- `dev@test-pharmacy.com` (مدير) · كاشير 1004: `cashier2@test-pharmacy.com` — كلمات المرور في مدير الأسرار/ملاحظات المالك، مش هنا.
- فروع: 1003 (الرئيسي) و1004 (فرع اختبار التطبيق).
- أوامر: `flutter test integration/<file> --dart-define=PHARM_BASE=… --dart-define=PHARM_TENANT=test-pharmacy --dart-define=PHARM_DEVICE=test-desk-1 --dart-define=PHARM_EMAIL=dev@test-pharmacy.com --dart-define=PHARM_PASSWORD='<من مدير الأسرار>'`

## مرحلة الإشعارات (Push) — 1.10.0+15
- `lib/data/push_service.dart`: أندرويد FCM (`firebase_core` 5.3.0، `firebase_messaging` 17.2.0،
  `flutter_local_notifications` 22.0.0) + toast ويندوز (`local_notifier` 0.1.6).
- `lib/app/push_router.dart`: تحويل نوع التنبيه لشاشة (shortage/expiry/transfer → المخزون،
  shift_variance → الورديات، claim → التأمين، payroll، audit، telegram → الإعدادات).
- `appNavigatorKey` في `main.dart` — الضغط على الإشعار بيفتح شاشته من أي مكان.
- تسجيل التوكن: `POST /api/device-token` بـ`{token, platform, device_id}` — المسار لسه
  بانتظار تأكيد وكيل السيرفر (ثابت في `PushService.tokenPath`).
- `android/app/google-services.json` (project pharmacy-native، package
  `com.medicalstore.pharmacy_native`) + google-services plugin 4.4.2 + core library desugaring 2.1.4.
- **flutter_local_notifications مثبّتة على 22.x مش 23.x**: الإصدار 23 بيطلب compileSdk 37
  (Flutter default = 36). متطلعش إلا لو رفعنا compileSdk في نفس الوقت.
- ويندوز: `showWindowsToast` جاهزة، بس مصدر التنبيه لسه مش محدد (FCM مش بيوصل ويندوز) —
  محتاج endpoint للسيرفر يعرض التنبيهات المعلّقة، أو نكتفي بتنبيهات جوه التطبيق.
- **تحديث 1.10.0:** الرسائل **data-only** — `firebaseMessagingBackgroundHandler` (top-level)
  بيعرض إشعار محلي في الخلفية، والضغط بيوصل عن طريق `getNotificationAppLaunchDetails`
  (تطبيق مقفول) أو `onDidReceiveNotificationResponse` (مفتوح). العنوان/النص من `data.title`/`data.body`.
- **ويندوز polling:** `GET /api/push/pending?device_id=...` كل 5 دقايق (+ أول سؤال بعد 20 ثانية)،
  بيمنع التكرار بـ`_seen`، وأي فشل بيتجاهل. الثوابت: `PushService.pendingPath` و`windowsPollEvery`.

## عنوان السيرفر (مكان واحد) — 1.10.0
- `lib/app/app_config.dart`: `AppConfig.baseUrl = String.fromEnvironment('SERVER_URL', defaultValue: <الافتراضي>)`.
- `ApiClient.defaultBaseUrl` بقى بيقرا منه، ومفيش عنوان مكتوب في أي ملف تاني في `lib/`.
- `AppSettings.load()` بيعمل ترحيل: العنوان المحفوظ لو كان من `AppConfig.legacyBaseUrls` بيتحدّث
  للعنوان الحالي ويتحفظ؛ أي عنوان تاني (سيرفر عميل) بيتسيب زي ما هو.
- نقل السيرفر = `--dart-define=SERVER_URL=...` أو تغيير سطر واحد في `app_config.dart`.
- سكربتات `integration/` كلها بقت على `--dart-define=SERVER_URL=...` (و`PHARM_BASE` لسه شغالة
  كبديل للتوافق). مفيش أي عنوان سيرفر مكتوب في أي ملف Dart في المشروع.

## الترجمة — الجولة النهائية (1.10.0)
- الـ88 نص اللي كانوا في `Text/labelText/hintText/tooltip` اتلفّوا بـ`tr/trf` يدوي ملف-ملف،
  وحارس الترجمة بقى **صفر** بدل 90، وضفت `FieldLabel(` لنفس الفحص.
- كمان اتلفّ ~64 نص في مواضع تانية: عناوين أقسام، labels، رسائل SnackBar، أزرار،
  شاشة الطباعة، التقارير، الجرد، الإعدادات، الفروع، الحضور، الرواتب، التأمين، المخزون،
  الفواتير، العملاء، الكاشير، الورديات، حالة الترخيص، رسائل شاشة الدخول/التفعيل.
- `qty_format`: أسماء الوحدات الافتراضية (قرص/علبة/شريط) بقت بتتترجم مع اللغة.
- `models.dart`: رسائل الترخيص (gateReason) بقت بـ`tr`.
- اختبار جديد: مفيش قيمة إنجليزي فيها حروف عربي (بيمنع نسخ النص زي ما هو).
- **لسه ناقص (بيانات، مش شاشات):** رسائل الخطأ في طبقة البيانات (`*_repository.dart`،
  `sync_engine.dart`، `import_service.dart`، `product_models.dart`) لسه عربي، وقالب
  الإيصال المطبوع (`receipt.dart`) عربي بالقصد للعميل.

## عنوان السيرفر الجديد (1.11.0)
- الافتراضي بقى `https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev` في `lib/app/app_config.dart`،
  والعنوان القديم في `legacyBaseUrls` فالأجهزة المفعلّة عليه بتترحّل تلقائيًا عند التشغيل.
- البناء: `--dart-define=SERVER_URL=https://pharmacy-system.medicalstore-pharmacy-eg.workers.dev`.

## الترجمة الكاملة (1.11.0)
- كل نص عربي في `lib/` (ما عدا `receipt.dart` = الإيصال المطبوع للعميل، و`i18n.dart` = أسماء الشهور/الأرقام)
  بقى ملفوف بـ`tr/trf` وله ترجمة إنجليزي. ~430 نص.
- حارس الترجمة: صفر نصوص غير ملفوفة، صفر نصوص من غير ترجمة، صفر قيمة إنجليزي فيها عربي.
- اختبار جديد في golden: الواجهة بالإنجليزي مفيهاش أي نص عربي (شاشة التفعيل + شاشة ربط تليجرام).
- سطور بيانات نموذجية (قالب CSV) معلّمة بـ`// i18n-ignore`.

## مسار «مالك عام» (1.11.2)
- السيرفر بيعتبر النشر **owner/grandfathered** (`/api/license/status` بيرجّع `activated:true, plan:"owner",
  grandfather:true, install_id:"current-deployment"` لأي جهاز، ومفيش `device_activated`)، و
  `/api/license/activate` بيرفض أي حاجة من غير مفتاح PHARM2 سليم.
- `LicenseStatus.deviceReady` = `valid && !expired && !deviceActivationRequired &&
  (deviceActivated || grandfather || plan == 'owner')` — `StartupRouter` بيستخدمها.
- شاشة التفعيل: تاب «مالك عام» مفيهوش خانة مفتاح ولا فحص PHARM2، وبيستدعي `onOwnerContinue`
  (بيحفظ عنوان السيرفر + يسجّل حالة الترخيص من السيرفر) وبعدها شاشة الدخول.
- `hasLocalActivation` بقى `licenseJson != null` (المالك مالوش tenant slug).
- تاب «صيدلية» زي ما هو بالحرف: المفتاح إجباري + `/api/license/activate`.

## إصلاحات الكاشير (1.12.0)
- **سطر الفاتورة**: `sale_items` بقى سطر واحد لكل سطر سلة (مش لكل تشغيلة). الخصم من
  المخزون لسه لكل تشغيلة على حدة، لكن الكمية والإجمالي بيتكتبوا مرة واحدة.
  هجرة v19 بتلمّ سطور الفواتير القديمة المتكرّرة لنفس الصنف في سطر واحد.
- **السلة**: الصنف الواحد سطر واحد دايمًا — نفس الوحدة بتزوّد الكمية، ووحدة مختلفة
  بتتحوّل للوحدة الأصغر (علبة ← شريط ← قرص) وتتجمّع على نفس السطر (`Cart.mergeUnits`).
  تعديل الكمية بالكتابة اليدوية، وتحذير ومنع إتمام لو الكمية أكبر من المتاح.
- **الحفظ**: بعد كل فاتورة بيتم رفع الطابور فورًا (`SyncEngine.push`) وقراءة حالة
  السطر من `outbox`، فالرسالة بتقول: اتأكدت على السيرفر / لسه مستنية / السيرفر رفضها.
  الأوفلاين بقى بيتقال بس بعد فشل شبكة حقيقي.
- **الدفع**: آجل + دفع مقسّم (كاش/كارت/محفظة + الباقي آجل). التوزيع في `CashMath.split`
  ومجموعه = الإجمالي بالظبط. الآجل بيزوّد رصيد العميل محليًا.
- **الوردية**: `sales.paid_cash/card/wallet/credit` (هجرة v20). الدرج المتوقع =
  عهدة + كاش (بما فيه جزء الدفع المقسّم) − مرتجعات كاش − مصروفات كاش.
- **كود الصيدلية**: `PharmacyCode` — الفواتير والباركود `CODE-000123` من عدّاد محلي،
  والبادئة الاحتياطية `PH` لو السيرفر مش راجع كود.
- اختبارات جديدة: `test/pos_finance_test.dart` (٢١ اختبار للفحص المالي والوحدات).

### 1.12.1
- `barcode_prefix` من السيرفر (`/api/license/status` جوه `license`، و`/api/context` جوه `tenant`)
  بقى هو بادئة باركود الأصناف الجديدة: `7201` + ٦ أرقام محلية. لو مش موجود → `<CODE>-000001`.
- `code` (و`pharmacy_code`) بيتقروا من الاتنين، و`/api/context` بيتقرا مرة عند التشغيل.
- أسماء الوحدات المتطبعت للسيرفر `strip`/`box`/`unit` زي ما هو (متأكد بالاختبار).

### 1.13.0 (قيد العمل — مراجعة الحسابات)
- **فاتورة TT03-000075**: السبب الجذري إن `sales.total` كان بياخد `cart.total` (١٤٤) بدل
  إجمالي الفاتورة بعد العرض والتقريب (١٢٩.٥). دلوقتي `createSale` بياخد `CartTotals`
  (subtotal/خصم/ضريبة/تقريب/إجمالي) وبيخزّن الإجمالي الصح، والباقي = المدفوع − الإجمالي.
- **منع فاتورة بمدفوع أقل من الإجمالي** (`CashMath.shortfall`)، والباقي بيتحوّل آجل على عميل بس.
- **كسور المخزون**: `Batch.exactStrips` (double) للتخصيص والخصم — قبل كده قراءة
  `qty_strips` كـint كانت بتضيّع كسور الأقراص وتخلي المتاح يقل.
- **التخصيص بيفلتر بفرع الفاتورة** زي كارت الكاشير.
- رسالة النقص بقت فيها الأرقام: «المتاح X شريط وانت طالب Y».
- أسعار الوحدات المشتقة بتتقرب لقرشين، وإجمالي السطر بيتقرب لقرشين.
- سطور الخصم في الإيصال (لكل صنف) + إجمالي الخصم في شاشة الفاتورة القديمة.

### 1.13.0 — عقد السيرفر والوحدات (٢٢ ديسمبر)
- `_markDone`: فاتورة السيرفر بترجّع `total/subtotal/discount/offer_discount/rounding_amount`
  وبتتكتب فوق المحلي؛ المرتجع بياخد `amount` (price_after) من الرد.
- `/api/products`: `stock` (فرع المستخدم) + `stock_all` + `stock_expired` بقت بتتخزن
  (`stock_branch/stock_all/stock_expired`، هجرة v21).
- الكاشير: سعر العلبة الأول، «متوفر في فرع X بكمية Y» بخلفية تحذيرية،
  «غير متوفر في أي فرع»، و«المتاح في فرعك X وانت طالب Y» في السلة،
  و«السيرفر شايف X في فرعك — اعمل تحديث للأصناف» لو الرصيد المحلي صفر والسيرفر عنده.
- شاشة الأصناف وكارت الصنف بيعرضوا الكمية «علبة + شريط + قرص» (`formatPacks`).
- **لسه**: إدخال التحويلات بالعلب، وعرض `stock_all` في شاشة الأصناف مع توضيح «كل الفروع»،
  وتحويل خانة الكمية في شاشة التشغيلة للعلب افتراضيًا.

### 1.16.2 (مراجعة مالية — مش متسلّمة، تحت التجميد)
- فاتورة آجل اترفضت من السيرفر نهائيًا → رصيد العميل المحلي بيرجع (`_revertCredit`).
- مرتجع اترفض نهائيًا → الكميات بتترجع تتخصم من التشغيلات والمرتجع وسطوره بيتمسحوا (`_revertReturn`).
- اختبارات جديدة: `test/money_regression_test.dart` (٩ حالات: تراجع نقص المخزون، رقم الفاتورة، أجزاء الدفع، آجل مرفوض، مرتجع مرفوض، مرتجعين جزئيين، خصم كلي، ضريبة مضافة).

### 1.17.0+28 (عقد السيرفر النهائي — ٢٢ ديسمبر)
- **الحسابات العامة**: دليل الحسابات الفعلي (٢١ حساب) بيتعرض بأرصدة صفر حتى لو مفيش قيود،
  «إضافة حساب» (`POST /api/accounting/accounts`) و«قيد جديد» (`POST /api/accounting/entries`)
  بسطور مدين/دائن متوازنة، وسطور القيد بتتعرض جوه كل قيد. أي رفض من السيرفر بيظهر بنصه.
- **المرتجع**: طريقة الاسترداد `refund_method` = cash|card|wallet|credit (افتراضي كاش).
  الدرج بيتخصم بالكاش بس (`shift_repository.cashRefundsSince`)، والباقي مش بيخرج نقدية.
- **تكرار البيع**: رد `/api/checkout` بـ`duplicate:true` (من غير paid/change/items) بيتعالج
  كـ«اتسجل خلاص»: سطر الطابور done، والفاتورة بتاخد `id`/`code` من الرد وأرقامها المحلية بتفضل.
- **هجرة v22**: `returns.refund_method TEXT DEFAULT 'cash'`.
- اختبارات جديدة: `test/accounting_ui_test.dart` (٧)، `test/refund_duplicate_test.dart` (٦)،
  و`EmptyState` موحّد في المخزون/التحويلات/النواقص/الفواتير/العملاء/الموردين.
