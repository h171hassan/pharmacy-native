import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/app_prefs.dart';
import 'app/i18n.dart';
import 'app/push_router.dart';
import 'app/root_gate.dart';
import 'app/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await AppPrefs.load();
  runApp(PharmacyApp(prefs: prefs));
}

/// نظام الصيدلية — تطبيق أصلي (Flutter) للأندرويد وويندوز.
///
/// إعدادات التطبيق (الوضع الليلي، اللغة، الثيم اللوني) بتتحفظ على الجهاز
/// وبتتطبق فورًا من غير إعادة تشغيل.
class PharmacyApp extends StatelessWidget {
  const PharmacyApp({super.key, required this.prefs});

  final AppPrefs prefs;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: prefs,
      builder: (context, _) {
        final palette = prefs.palette;
        final isEnglish = prefs.languageId == 'en';
        return MaterialApp(
          title: isEnglish ? 'Pharmacy Management' : tr('نظام الصيدلية'),
          // مفتاح عام: الضغط على إشعار بيفتح شاشته من أي مكان في التطبيق.
          navigatorKey: appNavigatorKey,
          debugShowCheckedModeBanner: false,
          theme: buildPharmacyTheme(palette: palette),
          darkTheme: buildPharmacyTheme(palette: palette, brightness: Brightness.dark),
          themeMode: prefs.themeMode,
          locale: prefs.locale,
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            // اللغة الحالية للترجمة — بتتغير مع الإعدادات فورًا.
            I18n.setFromCode(prefs.languageId);
            return Directionality(
              textDirection: prefs.direction,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: RootGate(prefs: prefs),
        );
      },
    );
  }
}
