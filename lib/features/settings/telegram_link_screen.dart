import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/settings_repository.dart';
import '../../data/storage.dart';
import '../../widgets/common.dart';

/// شاشة ربط تليجرام — **اختيارية**.
///
/// التنبيهات (نواقص، صلاحية، تحويلات، فروق عهدة) بتوصل على تليجرام، والتطبيق
/// شغال عادي من غير الربط. الربط = رقم الموبايل + توكن البوت، والسيرفر بيكتشف
/// الـChat ID لوحده ويحفظه.
class TelegramLinkScreen extends StatefulWidget {
  const TelegramLinkScreen({
    super.key,
    required this.role,
    this.repository,
    this.settings,
  });

  final String role;
  final SettingsRepository? repository;

  /// لو موجودة، بنشيل علم «افتح شاشة الربط بعد الدخول».
  final AppSettings? settings;

  @override
  State<TelegramLinkScreen> createState() => _TelegramLinkScreenState();
}

class _TelegramLinkScreenState extends State<TelegramLinkScreen> {
  static const _mask = '••••••••';

  late final SettingsRepository _repo = widget.repository ?? SettingsRepository();
  final _phone = TextEditingController();
  final _token = TextEditingController();

  bool _loading = true;
  bool _busy = false;
  bool _hasSavedToken = false;
  String _chatId = '';
  String _botUsername = '';
  String _channel = '';
  String? _error;
  String? _note;

  bool get _linked => _chatId.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _phone.dispose();
    _token.dispose();
    super.dispose();
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bundle = await _repo.fetch();
      if (!mounted) return;
      final savedToken = bundle.text('notify_telegram_bot_token');
      setState(() {
        _loading = false;
        _phone.text = bundle.text('notify_telegram_phone');
        _chatId = bundle.text('notify_telegram_chat_id');
        _channel = bundle.text('notify_channel');
        _hasSavedToken = savedToken.isNotEmpty;
        _token.text = _hasSavedToken ? _mask : '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = trf('مش قادر أجيب حالة الربط ({error}). اتأكد إن النت شغال.',
            {'error': _short(e)});
      });
    }
  }

  /// القناة الافتراضية بقت تليجرام (الإشعارات داخل التطبيق اتلغت).
  /// بنغيّرها بس لو لسه «داخل السيستم» أو فاضية — الواتساب اختيار صاحبه.
  Future<void> _ensureTelegramChannel() async {
    if (_channel == 'telegram' || _channel == 'whatsapp') return;
    try {
      await _repo.save({'notify_channel': 'telegram'});
      _channel = 'telegram';
    } catch (_) {
      // مش حرج: الربط نفسه نجح، والقناة تتظبط من الإعدادات.
    }
  }

  Future<void> _link({required bool sendTest}) async {
    FocusScope.of(context).unfocus();
    final typedToken = _token.text.trim();
    final token = typedToken.contains('•') ? '' : typedToken;
    final phone = _phone.text.trim();
    if (phone.isEmpty && token.isEmpty && !_hasSavedToken) {
      setState(() => _error = tr('اكتب رقم موبايل تليجرام الأول (والتوكن لو البوت لسه مش متسجّل).'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      // بنحفظ الرقم/التوكن قبل الاكتشاف عشان السيرفر يستخدمهم في المرة الجاية.
      final changes = <String, dynamic>{
        if (phone.isNotEmpty) 'notify_telegram_phone': phone,
        if (token.isNotEmpty) 'notify_telegram_bot_token': token,
      };
      if (changes.isNotEmpty) await _repo.save(changes);
      final res = await _repo.telegramTest(
        action: sendTest ? 'test' : 'discover',
        token: token,
        phone: phone,
        chatId: _chatId,
      );
      if (!mounted) return;
      final chatId = res.chatId.isNotEmpty ? res.chatId : _chatId;
      setState(() {
        _busy = false;
        _chatId = chatId;
        if (res.botUsername.isNotEmpty) _botUsername = res.botUsername;
        if (token.isNotEmpty) {
          _hasSavedToken = true;
          _token.text = _mask;
        }
        if (!res.ok) {
          _error = trf('تعذر الربط: {error}', {
            'error': res.error.isEmpty ? tr('رد غير متوقع من السيرفر') : res.error,
          });
        } else if (chatId.isEmpty) {
          _error = tr('السيرفر مردّش Chat ID. اتأكد إنك بعت رسالة للبوت من نفس الرقم وجرّب تاني.');
        } else {
          _note = sendTest
              ? (res.sent
                  ? tr('✅ اتربط، ورسالة الاختبار وصلت على تليجرام.')
                  : trf('✅ اتربط، بس رسالة الاختبار ما وصلتش: {note}', {'note': res.note}))
              : tr('✅ اتربط. اتعرّف على Chat ID، جرّب رسالة اختبار عشان تتأكد.');
        }
      });
      if (res.ok && chatId.isNotEmpty) {
        await _ensureTelegramChannel();
        await widget.settings?.setTelegramLinkPending(false);
        if (mounted) setState(() {});
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('تعذر الربط ({error}). اتأكد إن النت شغال وإن التوكن صح.',
            {'error': _short(e)});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('ربط تليجرام')),
          actions: [
            IconButton(
              tooltip: tr('تحديث'),
              onPressed: _loading || _busy ? null : _load,
              icon: const Icon(Icons.refresh),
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
                  _howCard(context),
                  const SizedBox(height: 12),
                  _formCard(context),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    ErrorBanner(_error!),
                  ],
                  if (_note != null) ...[
                    const SizedBox(height: 10),
                    _noteCard(context, _note!),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    tr('الربط اختياري. التطبيق شغال عادي من غيره، بس التنبيهات مش هتوصلك على تليجرام.'),
                    style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context), height: 1.6),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _statusCard(BuildContext context) {
    final linked = _linked;
    final color = linked ? PharmColors.primary : PharmColors.warn;
    return PharmCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(linked ? Icons.check_circle_rounded : Icons.send_rounded, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(linked ? tr('مربوط') : tr('لسه مش مربوط'),
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: color)),
                const SizedBox(height: 3),
                Text(
                  linked
                      ? '${_botUsername.isNotEmpty ? '@$_botUsername · ' : ''}Chat ID: $_chatId'
                      : tr('اربط رقمك عشان التنبيهات توصل على تليجرام.'),
                  textDirection: TextDirection.rtl,
                  style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _howCard(BuildContext context) {
    final steps = [
      tr('افتح @BotFather على تليجرام واعمل بوت، وخد التوكن بتاعه.'),
      tr('ابعت أي رسالة للبوت من رقمك (عشان السيرفر يلاقي الـChat ID).'),
      tr('اكتب رقمك والتوكن تحت واضغط «اربط دلوقتي».'),
    ];
    return PharmCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('خطوات الربط'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 8),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i + 1}. ',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                  Expanded(
                    child: Text(steps[i],
                        style: TextStyle(fontSize: 12.5, color: PharmColors.inkOf(context), height: 1.6)),
                  ),
                ],
              ),
            ),
          if (_hasSavedToken)
            Text(tr('فيه توكن بوت محفوظ على السيرفر. سيب خانته زي ما هي لو مش عايز تغيّره.'),
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
        ],
      ),
    );
  }

  Widget _formCard(BuildContext context) {
    return PharmCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldLabel(tr('رقم موبايل تليجرام'), hint: tr('مثال: 201012345678')),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(hintText: tr('مثال: 201012345678')),
          ),
          const SizedBox(height: 12),
          FieldLabel(tr('توكن بوت تليجرام'), hint: tr('من @BotFather')),
          TextField(
            controller: _token,
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(hintText: _hasSavedToken ? _mask : '123456:ABC-DEF...'),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: tr('اربط دلوقتي'),
            icon: Icons.send_rounded,
            busy: _busy,
            onPressed: () => _link(sendTest: true),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _link(sendTest: false),
            icon: const Icon(Icons.search_rounded, size: 18),
            label: Text(tr('اكتشاف Chat ID بس')),
          ),
        ],
      ),
    );
  }

  Widget _noteCard(BuildContext context, String text) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PharmColors.mintOf(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PharmColors.line),
      ),
      child: Text(text,
          style: const TextStyle(fontSize: 12.5, color: PharmColors.primaryDark, height: 1.6)),
    );
  }
}
