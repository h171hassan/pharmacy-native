import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../data/settings_repository.dart';
import '../data/storage.dart';
import '../features/settings/telegram_link_screen.dart';

/// تنبيه ربط تليجرام في لوحة المؤشرات.
///
/// بيظهر **بس** لو الحساب لسه مش مربوط، وبيختفي أول ما يتربط، و«لاحقًا»
/// بيقفله لبقية اليوم. لو المستخدم ضغط «اربط تليجرام» من شاشة التفعيل،
/// شاشة الربط بتتفتح لوحدها أول ما يدخل.
class TelegramLinkPrompt extends StatefulWidget {
  const TelegramLinkPrompt({
    super.key,
    required this.role,
    required this.settings,
    this.repository,
  });

  final String role;
  final AppSettings settings;
  final SettingsRepository? repository;

  @override
  State<TelegramLinkPrompt> createState() => _TelegramLinkPromptState();
}

class _TelegramLinkPromptState extends State<TelegramLinkPrompt> {
  late final SettingsRepository _repo = widget.repository ?? SettingsRepository();

  bool _visible = false;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _check();
  }

  /// الحساب اللي مش مدير/مالك مش هيعرف يربط أصلًا، فالتنبيه مش بيظهر له.
  bool get _allowed => canManageSettings(widget.role);

  Future<void> _check() async {
    if (!_allowed) {
      if (mounted) setState(() => _checking = false);
      return;
    }
    // «اربط تليجرام» من شاشة التفعيل: نفتح شاشة الربط مرة واحدة بعد الدخول.
    if (widget.settings.telegramLinkPending) {
      await widget.settings.setTelegramLinkPending(false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open();
      });
    }
    if (widget.settings.telegramPromptDismissedToday) {
      if (mounted) setState(() => _checking = false);
      return;
    }
    try {
      final bundle = await _repo.fetch();
      if (!mounted) return;
      final linked = bundle.text('notify_telegram_chat_id').isNotEmpty;
      setState(() {
        _checking = false;
        _visible = !linked;
      });
    } catch (_) {
      // لو مفيش نت أو مفيش صلاحية: نسكت بدل ما نزعّج المستخدم.
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => TelegramLinkScreen(
        role: widget.role,
        repository: widget.repository,
        settings: widget.settings,
      ),
    ));
    if (!mounted) return;
    // بعد الرجوع بنعيد الفحص: لو اتربط التنبيه بيختفي.
    setState(() => _checking = true);
    await _check();
  }

  Future<void> _later() async {
    setState(() => _visible = false);
    await widget.settings.dismissTelegramPromptToday();
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed || _checking || !_visible) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: PharmColors.mintSoftOf(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: PharmColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: PharmColors.mintOf(context),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(Icons.send_rounded, color: PharmColors.primary, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('اربط تليجرام عشان توصلك التنبيهات'),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      const SizedBox(height: 4),
                      Text(
                        tr('نواقص، صلاحية، تحويلات، وفروق عهدة. كلها على تليجرام، والربط اختياري.'),
                        style: TextStyle(fontSize: 12, color: PharmColors.inkOf(context), height: 1.6),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                FilledButton.icon(
                  // الثيم بيعرّف minimumSize بعرض لا نهائي (زر بعرض الشاشة)،
                  // فجوه Row لازم نتجاوزه وإلا التخطيط يقع.
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  onPressed: _open,
                  icon: const Icon(Icons.link_rounded, size: 17),
                  label: Text(tr('اربط تليجرام'), style: const TextStyle(fontSize: 12.5)),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _later,
                  child: Text(tr('لاحقًا'), style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
