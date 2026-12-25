import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/settings_repository.dart';
import '../../data/storage.dart';
import '../../widgets/common.dart';

/// إعداد ربط حساب المستخدم الحالي ببوت تليجرام الموحد للتطبيق.
class TelegramLinkScreen extends StatefulWidget {
  const TelegramLinkScreen({
    super.key,
    required this.role,
    this.repository,
    this.settings,
  });

  final String role;
  final SettingsRepository? repository;
  final AppSettings? settings;

  @override
  State<TelegramLinkScreen> createState() => _TelegramLinkScreenState();
}

class _TelegramLinkScreenState extends State<TelegramLinkScreen> {
  late final SettingsRepository _repo = widget.repository ?? SettingsRepository();

  TelegramLinkStatus _status = const TelegramLinkStatus(linked: false);
  TelegramLinkCode? _code;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _note;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  String _short(Object error) {
    final text = error.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  Future<void> _loadStatus() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final status = await _repo.telegramLinkStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _loading = false;
        if (status.linked) _code = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = trf('مش قادر أجيب حالة الربط ({error}). اتأكد إن النت شغال وحاول تاني.',
            {'error': _short(error)});
      });
    }
  }

  Future<void> _createCode() async {
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
      _code = null;
    });
    try {
      final code = await _repo.createTelegramLinkCode();
      if (!mounted) return;
      if (widget.settings?.telegramLinkPending == true) {
        try {
          await widget.settings!.setTelegramLinkPending(false);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _code = code;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('تعذر إنشاء كود الربط ({error}).', {'error': _short(error)});
      });
    }
  }

  Future<void> _openTelegram() async {
    final link = _code?.startUrl;
    if (link == null || link.isEmpty) return;
    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme != 'https' || uri.host != 't.me') {
      setState(() => _error = tr('رابط بوت تليجرام غير صالح.'));
      return;
    }
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) setState(() => _error = tr('مش قادر أفتح تليجرام. انسخ الكود وافتح البوت يدويًا.'));
    } catch (error) {
      if (mounted) setState(() => _error = trf('مش قادر أفتح تليجرام ({error}).', {'error': _short(error)}));
    }
  }

  Future<void> _copyCode() async {
    final value = _code?.code;
    if (value == null) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    setState(() => _note = tr('اتنسخ الكود. افتح البوت واضغط Start.'));
  }

  Future<void> _unlink() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('فصل تليجرام')),
        content: Text(tr('بعد الفصل، مش هتوصلك تنبيهات على تليجرام لحد ما تربط حسابك تاني.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(tr('افصل الربط'))),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      await _repo.unlinkTelegramAccount();
      if (!mounted) return;
      setState(() {
        _status = TelegramLinkStatus(
          linked: false,
          botUsername: _status.botUsername,
          botConfigured: _status.botConfigured,
        );
        _busy = false;
        _code = null;
        _note = tr('اتشال ربط حساب تليجرام.');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('تعذر فصل الربط ({error}).', {'error': _short(error)});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('إعدادات ربط تليجرام')),
          actions: [
            IconButton(
              tooltip: tr('تحديث الحالة'),
              onPressed: _loading || _busy ? null : _loadStatus,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _statusCard(context),
                  const SizedBox(height: 12),
                  if (_status.linked) ...[
                    _linkedCard(context),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _unlink,
                      icon: const Icon(Icons.link_off_rounded),
                      label: Text(tr('افصل حساب تليجرام')),
                    ),
                  ] else ...[
                    _instructionsCard(context),
                    const SizedBox(height: 12),
                    if (_code != null) ...[
                      _codeCard(context),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy ? null : _openTelegram,
                        icon: const Icon(Icons.send_rounded),
                        label: Text(tr('افتح البوت في تليجرام')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _copyCode,
                        icon: const Icon(Icons.copy_rounded),
                        label: Text(tr('انسخ كود الربط')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _busy || _loading ? null : _loadStatus,
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: Text(tr('بدأت البوت؟ تحقق من الربط')),
                      ),
                      TextButton.icon(
                        onPressed: _busy || !_status.botConfigured ? null : _createCode,
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(tr('أنشئ كودًا جديدًا')),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('فحص الحالة يدوي فقط. مفيش متابعة دورية في الخلفية.'),
                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                      ),
                    ] else
                      FilledButton.icon(
                        onPressed: _busy || !_status.botConfigured ? null : _createCode,
                        icon: _busy
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.qr_code_2_rounded),
                        label: Text(tr('أنشئ كود ربط مؤقت')),
                      ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    ErrorBanner(_error!),
                  ],
                  if (_note != null) ...[
                    const SizedBox(height: 10),
                    PharmCard(child: Text(_note!, style: const TextStyle(fontSize: 12.5))),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _statusCard(BuildContext context) {
    final linked = _status.linked;
    return PharmCard(
      child: Row(
        children: [
          Icon(linked ? Icons.check_circle_rounded : Icons.send_rounded, color: linked ? PharmColors.primaryOf(context) : PharmColors.warnOf(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(linked ? tr('حسابك مربوط') : tr('حسابك مش مربوط'),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                  _status.botUsername.isEmpty
                      ? tr('بوت تليجرام واحد لكل مستخدمي التطبيق')
                      : trf('بوت التطبيق: @{bot}', {'bot': _status.botUsername}),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _linkedCard(BuildContext context) => PharmCard(
        child: Text(
          tr('تنبيهات حسابك هتوصلك في المحادثة الخاصة مع بوت التطبيق.'),
          style: const TextStyle(fontSize: 12.5, height: 1.6),
        ),
      );

  Widget _instructionsCard(BuildContext context) => PharmCard(
        child: Text(
          _status.botConfigured
              ? tr('اعمل كود مؤقت، افتح البوت من الزر، واضغط Start. الربط هيكون لحسابك أنت فقط.')
              : tr('ربط البوت لسه مش مفعّل على السيرفر. جرّب تاني بعد ما يكتمل إعداد البوت.'),
          style: TextStyle(fontSize: 12.5, color: PharmColors.inkOf(context), height: 1.65),
        ),
      );

  Widget _codeCard(BuildContext context) {
    final code = _code!;
    return PharmCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('كودك المؤقت'), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          SelectableText(
            code.code,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: 2),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            tr('الكود صالح لمدة 10 دقائق، ويستخدم مرة واحدة.'),
            style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context), height: 1.5),
          ),
        ],
      ),
    );
  }
}
