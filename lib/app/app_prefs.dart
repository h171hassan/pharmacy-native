import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ألوان الواجهة الجاهزة (أكثر من ثيم يختار منه المستخدم).
class PharmPalette {
  const PharmPalette({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.primary,
    required this.primaryDark,
    required this.accent,
    required this.mint,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final Color primary;
  final Color primaryDark;
  final Color accent;
  final Color mint;

  static const List<PharmPalette> all = [
    PharmPalette(
      id: 'green',
      nameAr: 'أخضر صيدلية',
      nameEn: 'Pharmacy green',
      primary: Color(0xFF0A7C5C),
      primaryDark: Color(0xFF075F47),
      accent: Color(0xFF12A37C),
      mint: Color(0xFFE6F4EF),
    ),
    PharmPalette(
      id: 'blue',
      nameAr: 'أزرق طبي',
      nameEn: 'Medical blue',
      primary: Color(0xFF1565C0),
      primaryDark: Color(0xFF0D47A1),
      accent: Color(0xFF1E88E5),
      mint: Color(0xFFE3F0FB),
    ),
    PharmPalette(
      id: 'purple',
      nameAr: 'بنفسجي هادئ',
      nameEn: 'Calm purple',
      primary: Color(0xFF6A3FA0),
      primaryDark: Color(0xFF4B2B75),
      accent: Color(0xFF8E5BC7),
      mint: Color(0xFFF0E9F8),
    ),
    PharmPalette(
      id: 'orange',
      nameAr: 'برتقالي دافئ',
      nameEn: 'Warm orange',
      primary: Color(0xFFB05200),
      primaryDark: Color(0xFF8F4200),
      accent: Color(0xFFE07B1F),
      mint: Color(0xFFFDEFE1),
    ),
  ];

  static PharmPalette byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => all.first);
}

/// إعدادات التطبيق نفسه (مش إعدادات الصيدلية) — بتتحفظ على الجهاز.
class AppPrefs extends ChangeNotifier {
  AppPrefs._(this._prefs);

  final SharedPreferences _prefs;

  static const _kTheme = 'app_theme_mode';
  static const _kLocale = 'app_locale';
  static const _kPalette = 'app_palette';
  static const _kNotifications = 'app_notifications';

  static Future<AppPrefs> load() async => AppPrefs._(await SharedPreferences.getInstance());

  ThemeMode get themeMode {
    switch (_prefs.getString(_kTheme) ?? 'system') {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  String get themeModeId => _prefs.getString(_kTheme) ?? 'system';

  /// 'ar' أو 'en'.
  String get languageId => _prefs.getString(_kLocale) ?? 'ar';

  Locale get locale => Locale(languageId);

  TextDirection get direction => languageId == 'en' ? TextDirection.ltr : TextDirection.rtl;

  PharmPalette get palette => PharmPalette.byId(_prefs.getString(_kPalette) ?? 'green');

  bool get notificationsEnabled => _prefs.getBool(_kNotifications) ?? false;

  Future<void> setThemeModeId(String id) async {
    await _prefs.setString(_kTheme, id);
    notifyListeners();
  }

  Future<void> setLanguage(String id) async {
    await _prefs.setString(_kLocale, id);
    notifyListeners();
  }

  Future<void> setPalette(String id) async {
    await _prefs.setString(_kPalette, id);
    notifyListeners();
  }

  Future<void> setNotifications(bool enabled) async {
    await _prefs.setBool(_kNotifications, enabled);
    notifyListeners();
  }
}
