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
