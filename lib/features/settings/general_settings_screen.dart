import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_prefs.dart';
import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/account_repository.dart';
import '../../data/notification_permissions.dart';
import '../../data/settings_repository.dart';
import '../../data/storage.dart';
import '../../widgets/common.dart';
import 'app_settings_screen.dart';
import 'barcode_settings_screen.dart';
import 'printer_settings_screen.dart';

/// «الإعدادات العامة» — مكان واحد فيه إعدادات التطبيق والطابعة والباركود
/// وإشعارات النظام، لكل الحسابات (من السايدبار).
class GeneralSettingsScreen extends StatefulWidget {
  const GeneralSettingsScreen({
    super.key,
    required this.prefs,
    required this.settings,
    this.role = 'owner',
    this.userName = '',
    this.repository,
    this.accountRepository,
  });

  final AppPrefs prefs;
  final AppSettings settings;
  final String role;
  final String userName;
  final SettingsRepository? repository;
  final AccountRepository? accountRepository;

  @override
  State<GeneralSettingsScreen> createState() => _GeneralSettingsScreenState();
}

class _GeneralSettingsScreenState extends State<GeneralSettingsScreen> {
  bool _requesting = false;

  Future<void> _toggleNotifications(bool value) async {
    if (value) {
      setState(() => _requesting = true);
      final granted = await NotificationPermissions.requestNow();
      if (!mounted) return;
      setState(() => _requesting = false);
      if (!granted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('إذن الإشعارات مرفوض من إعدادات النظام.'))),
        );
        return;
      }
    }
    await widget.prefs.setNotifications(value);
    if (!mounted) return;
    setState(() {});
  }

  void _push(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('الإعدادات العامة'))),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _section(tr('إعدادات التطبيق'), [
            _tile(
              icon: Icons.palette_outlined,
              title: tr('اللون واللغة والوضع'),
              subtitle: tr('غيّر لون البرنامج واللغة والوضع الفاتح/الغامق'),
              onTap: () => _push(AppSettingsScreen(
                prefs: widget.prefs,
                role: widget.role,
                repository: widget.repository,
                accountRepository: widget.accountRepository,
              )),
            ),
          ]),
          _section(tr('الإشعارات'), [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.notifications_active_outlined, color: PharmColors.primaryOf(context)),
              title: Text(tr('إشعارات النظام')),
              subtitle: Text(
                widget.prefs.notificationsEnabled
                    ? tr('مفعّلة — التنبيهات بتوصل على الجهاز')
                    : tr('متوقفة — مش هتوصلك تنبيهات على الجهاز'),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
              ),
              value: widget.prefs.notificationsEnabled,
              onChanged: _requesting ? null : _toggleNotifications,
            ),
            if (_requesting)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: LinearProgressIndicator(minHeight: 2),
              ),
          ]),
          _section(tr('الطباعة والباركود'), [
            _tile(
              icon: Icons.print_outlined,
              title: tr('إعدادات الطباعة'),
              subtitle: tr('طابعة الفواتير ومقاس الورق'),
              onTap: () => _push(PrinterSettingsScreen(
                settings: widget.settings,
                onSystemText: (text) async {
                  await Clipboard.setData(ClipboardData(text: text));
                },
              )),
            ),
            _tile(
              icon: Icons.qr_code_scanner_rounded,
              title: tr('إعدادات الباركود'),
              subtitle: tr('قارئ الباركود وطريقة القراءة'),
              onTap: () => _push(BarcodeSettingsScreen(settings: widget.settings)),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: PharmCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: PharmColors.mutedOf(context))),
            const SizedBox(height: 4),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: PharmColors.primaryOf(context)),
      title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
      trailing: Icon(Icons.chevron_left, color: PharmColors.mutedOf(context)),
      onTap: onTap,
    );
  }
}
