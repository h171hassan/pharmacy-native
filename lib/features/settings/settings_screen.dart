import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/settings_repository.dart';
import '../../data/sync_status.dart';
import '../../data/api_client.dart';
import '../../data/catalog_sync.dart';
import '../../data/local_db.dart';
import '../../data/update_service.dart';
import '../../data/storage.dart';
import '../../app/root_gate.dart';
import '../../widgets/common.dart';
import 'telegram_link_screen.dart';

/// وصف حقل إعدادات: مفتاحه على السيرفر، عنوانه، ونوعه.
class _Field {
  const _Field(this.key, this.label, {this.type = 'text', this.options});
  final String key;
  final String label;
  final String type; // text | number | bool | select
  final List<List<String>>? options;
}

class _Group {
  const _Group(this.title, this.fields);
  final String title;
  final List<_Field> fields;
}

List<_Group> _schema = [
  _Group(tr('بيانات الصيدلية'), [
    _Field('pharmacy_name', tr('اسم الصيدلية')),
    _Field('address', tr('العنوان')),
    _Field('phone', tr('التليفون')),
    _Field('commercial_register', tr('السجل التجاري')),
    _Field('tax_number', tr('الرقم الضريبي')),
    _Field('license_number', tr('رقم ترخيص الصيدلية')),
    _Field('currency', tr('العملة')),
  ]),
  _Group(tr('الضرائب والفواتير'), [
    _Field('tax_rate', tr('نسبة الضريبة %'), type: 'number'),
    _Field('tax_included', tr('السعر شامل الضريبة'), type: 'bool'),
    _Field('invoice_prefix', tr('بادئة الفواتير')),
    _Field('next_invoice_number', tr('رقم الفاتورة التالي'), type: 'number'),
    _Field('invoice_number_padding', tr('خانات الترقيم'), type: 'number'),
    // بادئة الباركود اللي السيرفر بيولّد بيها باركود الأصناف الجديدة.
    _Field('barcode_prefix', tr('بادئة الباركود (بيتولّد تلقائيًا)')),
    _Field('receipt_show_tax', tr('إظهار الضريبة في الإيصال'), type: 'bool'),
    _Field('receipt_footer', tr('تذييل الإيصال')),
  ]),
  _Group(tr('المخزون'), [
    _Field('fefo_required', tr('إجباري FEFO (الأقرب صلاحية أولًا)'), type: 'bool'),
    _Field('expiry_alert_days', tr('تنبيه الصلاحية قبل'), type: 'select', options: [
      ['30', tr('٣٠ يوم')],
      ['60', tr('٦٠ يوم')],
      ['90', tr('٩٠ يوم')],
    ]),
    _Field('default_reorder_point', tr('حد إعادة الطلب الافتراضي'), type: 'number'),
    _Field('allow_zero_stock_sale', tr('البيع لما المخزون صفر'), type: 'select', options: [
      ['0', tr('ممنوع')],
      ['1', tr('مسموح')],
    ]),
    _Field('sell_by_box', tr('بيع بالعلبة'), type: 'bool'),
    _Field('sell_by_strip', tr('بيع بالشريط'), type: 'bool'),
    _Field('sell_by_tablet', tr('بيع بالقرص'), type: 'bool'),
    _Field('default_tablets_per_strip', tr('أقراص/شريط افتراضي'), type: 'number'),
  ]),
  _Group(tr('الأسعار والخصومات'), [
    _Field('default_price_source', tr('سعر البيع الافتراضي'), type: 'select', options: [
      ['strip', tr('سعر الشريط')],
      ['box', tr('سعر العلبة ÷ الشرائط')],
    ]),
    _Field('price_rounding', tr('تقريب إجمالي الفاتورة'), type: 'select', options: [
      ['0', tr('بدون تقريب')],
      ['0.25', tr('لأقرب ٠.٢٥')],
      ['0.5', tr('لأقرب ٠.٥')],
      ['1', tr('لأقرب جنيه')],
      ['5', tr('لأقرب ٥ جنيه')],
    ]),
    _Field('delivery_fee', tr('رسوم التوصيل'), type: 'number'),
    _Field('cashier_pin_enabled', tr('دخول الكاشير بـPIN سريع'), type: 'bool'),
    _Field('max_discount_percent_cashier', tr('أقصى خصم كاشير %'), type: 'number'),
    _Field('max_discount_percent_pharmacist', tr('أقصى خصم صيدلي %'), type: 'number'),
    _Field('max_discount_percent_manager', tr('أقصى خصم مدير %'), type: 'number'),
  ]),
  _Group(tr('الطباعة والأجهزة'), [
    _Field('receipt_printer_name', tr('طابعة الإيصالات (اسمها في النظام)')),
    _Field('receipt_width', tr('مقاس ورق الإيصال'), type: 'select', options: [
      ['58', tr('٥٨ مم')],
      ['80', tr('٨٠ مم')],
    ]),
    _Field('receipt_font', tr('حجم خط الإيصال'), type: 'number'),
    _Field('cash_drawer_enabled', tr('درج نقود موصول'), type: 'bool'),
    _Field('label_printer_name', tr('طابعة الملصقات')),
    _Field('label_size', tr('مقاس الملصق'), type: 'select', options: [
      ['38x25', tr('٣٨×٢٥ مم')],
      ['50x25', tr('٥٠×٢٥ مم')],
      ['58x40', tr('٥٨×٤٠ مم')],
      ['40x30', tr('٤٠×٣٠ مم')],
      ['30x20', tr('٣٠×٢٠ مم')],
    ]),
    _Field('scanner_prefix', tr('قارئ الباركود Prefix')),
    _Field('scanner_suffix', tr('قارئ الباركود Suffix'), type: 'select', options: [
      ['Enter', 'Enter'],
      ['Tab', 'Tab'],
    ]),
  ]),
  _Group(tr('النسخ والإشعارات'), [
    _Field('backup_auto', tr('نسخة تلقائية يومية'), type: 'bool'),
    _Field('backup_retention_days', tr('الاحتفاظ بآخر (نسخة يومية)'), type: 'number'),
    _Field('notify_channel', tr('قناة التنبيهات'), type: 'select', options: [
      ['internal', tr('داخل السيستم')],
      ['telegram', tr('تليجرام مباشرة بالبوت')],
      ['whatsapp', tr('واتساب عبر مزود Webhook')],
    ]),
    _Field('notify_expiry', tr('تنبيه صلاحية'), type: 'bool'),
    _Field('notify_shortages', tr('تنبيه نواقص'), type: 'bool'),
    _Field('notify_daily_report', tr('تقرير يومي تلقائي'), type: 'bool'),
    _Field('notify_telegram_phone', tr('رقم موبايل تليجرام المستلم')),
    _Field('notify_telegram_bot_token', tr('توكن بوت تليجرام (سر، للمدير فقط)'), type: 'password'),
    _Field('notify_telegram_chat_id', tr('Telegram Chat ID (يتكتشف تلقائيًا)')),
    _Field('notify_branch_alerts', tr('تنبيهات مجمّعة باسم الفرع'), type: 'bool'),
    _Field('notify_branch_ids', tr('فروع التنبيهات (فاضي = كل الفروع النشطة) — مثال: 1003,1004')),
    _Field('notify_shift_variance', tr('تنبيه فروق عهدة الورديات'), type: 'bool'),
  ]),
];

/// المرحلة ١٠: الإعدادات والفريق والصلاحيات.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.role,
    required this.userName,
    this.repository,
  });

  final String role;
  final String userName;
  final SettingsRepository? repository;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  late final SettingsRepository _repo = widget.repository ?? SettingsRepository();

  SettingsBundle? _bundle;
  final Map<String, String> _draft = {};
  bool _loading = true;
  bool _saving = false;
  bool _stale = false;
  String? _error;
  String? _notice;

  bool get _allowed => canManageSettings(widget.role);

  @override
  void initState() {
    super.initState();
    if (_allowed) _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final bundle = await _repo.fetch();
      if (!mounted) return;
      _applyBundle(bundle, stale: false);
    } catch (e) {
      final cached = await _repo.cached();
      if (!mounted) return;
      if (cached != null) {
        _applyBundle(cached,
            stale: true,
            note: trf('مش قادر أجيب إعدادات جديدة ({error}). اللي تحت آخر نسخة محفوظة.',
                {'error': _short(e)}));
      } else {
        setState(() {
          _loading = false;
          _error = _short(e);
        });
      }
    }
  }

  void _applyBundle(SettingsBundle bundle, {required bool stale, String? note}) {
    _draft.clear();
    for (final group in _schema) {
      for (final f in group.fields) {
        _draft[f.key] = _rawValue(bundle, f);
      }
    }
    setState(() {
      _bundle = bundle;
      _loading = false;
      _stale = stale;
      _error = note;
    });
  }

  String _rawValue(SettingsBundle bundle, _Field f) {
    final value = bundle.settings[f.key];
    if (value == null) return '';
    if (f.type == 'bool') return _numStr(value) == 0 ? '0' : '1';
    return value.toString();
  }

  int _numStr(dynamic v) {
    if (v is num) return v.toInt();
    if (v is bool) return v ? 1 : 0;
    return double.tryParse(v.toString().trim())?.toInt() ?? 0;
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  Map<String, dynamic> _changes() {
    final bundle = _bundle;
    if (bundle == null) return const {};
    final out = <String, dynamic>{};
    for (final group in _schema) {
      for (final f in group.fields) {
        final oldValue = _rawValue(bundle, f);
        final newValue = _draft[f.key] ?? '';
        if (oldValue == newValue) continue;
        out[f.key] = newValue;
      }
    }
    return out;
  }

  Future<void> _save() async {
    final changes = _changes();
    if (changes.isEmpty) {
      setState(() => _notice = tr('مفيش تغييرات عشان تتحفظ.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final changed = await _repo.save(changes);
      final bundle = await _repo.fetch();
      if (!mounted) return;
      _applyBundle(bundle, stale: false);
      setState(() {
        _saving = false;
        _notice = trf('اتحفظت الإعدادات ({count} تغيير).', {'count': changed});
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = trf('مش قادر أحفظ ({error}). التغييرات لسه في الشاشة، جرّب تاني.',
            {'error': _short(e)});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('الإعدادات والفريق'))),
          body: Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text(tr('الإعدادات والفريق للمدير أو المالك فقط.'),
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14)),
            ),
          ),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('الإعدادات والفريق')),
          bottom: TabBar(controller: _tabs, tabs: [Tab(text: tr('الإعدادات')), Tab(text: tr('الفريق'))]),
          actions: [
            if (_tabs.index == 0)
              TextButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(tr('حفظ')),
              ),
          ],
        ),
        body: TabBarView(
          controller: _tabs,
          children: [_settingsTab(), _teamTab()],
        ),
      ),
    );
  }

  Widget _settingsTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_bundle == null) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [
          ErrorBanner(_error ?? tr('مفيش إعدادات')),
          const SizedBox(height: 8),
          Center(
            child: FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: Text(tr('حاول تاني')),
            ),
          ),
        ],
      );
    }
    final changes = _changes().length;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_error != null) ...[
          ErrorBanner(_error!),
          const SizedBox(height: 8),
        ],
        if (_notice != null) ...[
          _noticeCard(_notice!),
          const SizedBox(height: 8),
        ],
        if (_stale)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
                trf('نسخة محفوظة: {date}', {'date': _bundle!.fetchedAt ?? ''}),
                style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
          ),
        _versionCard(),
        for (final group in _schema) _groupCard(group),
        _telegramCard(),
        _branchAlertsCard(),
        _roleLimitsCard(),
        _warehousesCard(),
        _reconcileCard(),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(changes == 0
                    ? tr('حفظ')
                    : trf('حفظ ({count} تغيير)', {'count': changes})),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(tr('تحديث')),
            ),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  // ===== تليجرام =====
  bool _tgBusy = false;
  String? _tgNote;

  Future<void> _telegramTest(String action) async {
    setState(() {
      _tgBusy = true;
      _tgNote = null;
    });
    try {
      // السر المخفي (••••) مش بيتبعت — السيرفر بيرفضه أصلًا وبيرجع المحفوظ.
      final rawToken = _draft['notify_telegram_bot_token'] ?? '';
      final result = await _repo.telegramTest(
        action: action,
        token: rawToken.contains('•') ? '' : rawToken,
        phone: _draft['notify_telegram_phone'] ?? '',
        chatId: _draft['notify_telegram_chat_id'] ?? '',
      );
      if (!mounted) return;
      if (result.settings.isNotEmpty) {
        _draft['notify_telegram_chat_id'] = result.chatId.isNotEmpty
            ? result.chatId
            : '${result.settings['notify_telegram_chat_id'] ?? _draft['notify_telegram_chat_id'] ?? ''}';
      }
      setState(() {
        _tgBusy = false;
        _tgNote = result.ok
            ? trf('✅ اتربط البوت @{bot} · Chat ID: {chat}', {
                'bot': result.botUsername,
                'chat': result.chatId,
              }) +
                (action == 'test'
                    ? (result.sent
                        ? tr(' · رسالة الاختبار وصلت ✅')
                        : trf(' · الاختبار فشل: {note}', {'note': result.note}))
                    : '')
            : trf('تعذر الربط: {error}', {
                'error': result.error.isEmpty ? tr('رد غير متوقع من السيرفر') : result.error,
              });
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tgBusy = false;
        _tgNote = trf('تعذر الربط ({error}). اتأكد إن النت شغال وإن التوكن صح.',
            {'error': _short(e)});
      });
    }
  }

  /// النسخة الحالية (من الحزمة المثبتة) وآخر نسخة على السيرفر — للتشخيص السريع.
  Widget _versionCard() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        child: FutureBuilder<List<String>>(
          future: _versionLines(),
          builder: (context, snap) {
            final lines = snap.data ?? const ['…'];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('النسخة'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                for (final line in lines)
                  Text(line, style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<List<String>> _versionLines() async {
    await UpdateService.ensureCurrentCode(force: true);
    final current = await UpdateService.currentLabel();
    final latest = UpdateService.latest.value;
    final latestLabel = latest == null
        ? tr('مفيش إعلان تحديث من السيرفر')
        : '${latest.label} (${latest.build ?? 0})';
    return [
      trf('النسخة الحالية: {version}', {'version': current}),
      trf('آخر نسخة على السيرفر: {version}', {'version': latestLabel}),
      trf('رقم النسخة المستخدم في المقارنة: {code}', {'code': '${UpdateService.currentCode}'}),
    ];
  }

  Widget _telegramCard() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('ربط تليجرام'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            Text(tr('حط التوكن ورقم الموبايل، وبعدين اكتشف الـChat ID. التوكن بيتخزن على السيرفر ومش بيرجع للقراءة أبدًا.'),
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _tgBusy ? null : () => _telegramTest('test'),
                    icon: _tgBusy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_outlined, size: 16),
                    label: Text(tr('اكتشاف Chat ID وإرسال رسالة اختبار'), style: TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _tgBusy ? null : () => _telegramTest('discover'),
                  child: Text(tr('اكتشاف بس'), style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            if (_tgNote != null) ...[
              const SizedBox(height: 8),
              Text(_tgNote!, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(
                      builder: (_) => TelegramLinkScreen(role: widget.role, repository: _repo),
                    ))
                    .then((_) {
                  if (mounted) _load();
                }),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(tr('شاشة الربط'), style: const TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===== تنبيهات الفروع =====
  bool _alertsBusy = false;
  String? _alertsText;
  String? _alertsError;

  Future<void> _alertsTest() async {
    setState(() {
      _alertsBusy = true;
      _alertsText = null;
      _alertsError = null;
    });
    try {
      final result = await _repo.alertsTest();
      if (!mounted) return;
      setState(() {
        _alertsBusy = false;
        // المعاينة بتتعرض دايمًا (حتى لو الإرسال مش ممكن)، والسبب في سطر تحتها.
        _alertsText = result.text.isEmpty ? null : result.text;
        if (!result.sent) {
          _alertsError = result.note.isNotEmpty
              ? trf('الرسالة اتبنت بس ما اتبعتتش: {note}', {'note': result.note})
              : (result.error.isNotEmpty ? result.error : tr('الرسالة اتبنت بس ما اتبعتتش.'));
        } else if (result.text.isEmpty) {
          _alertsError = tr('اتبعتت بس السيرفر مرجّعش نص الرسالة.');
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _alertsBusy = false;
        _alertsError = trf('تعذر إرسال الاختبار ({error}).', {'error': _short(e)});
      });
    }
  }

  Widget _branchAlertsCard() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('تنبيهات الفروع'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            Text(tr('التنبيهات بتتجمع باسم الفرع في رسالة واحدة للمالك. حدد الفروع فوق أو سيبها فاضية لكل الفروع النشطة.'),
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _alertsBusy ? null : _alertsTest,
              icon: _alertsBusy
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.notifications_active_outlined, size: 16),
              label: Text(tr('ابعت اختبار'), style: TextStyle(fontSize: 12)),
            ),
            if (_alertsText != null) ...[
              const SizedBox(height: 10),
              Text(tr('معاينة الرسالة:'), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: PharmColors.mintSoftOf(context),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: PharmColors.line),
                ),
                child: Text(_alertsText!, style: const TextStyle(fontSize: 12, height: 1.5)),
              ),
            ],
            if (_alertsError != null) ...[
              const SizedBox(height: 8),
              Text(_alertsError!, style: const TextStyle(fontSize: 12, color: Colors.red)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _noticeCard(String text) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Icons.check_circle_outline, color: PharmColors.primary, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }

  Widget _groupCard(_Group group) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(group.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 8),
            for (final f in group.fields) _fieldWidget(f),
          ],
        ),
      ),
    );
  }

  Widget _fieldWidget(_Field f) {
    final value = _draft[f.key] ?? '';
    if (f.type == 'bool') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(f.label, style: const TextStyle(fontSize: 13))),
            Switch(
              value: value == '1',
              onChanged: (v) => setState(() => _draft[f.key] = v ? '1' : '0'),
            ),
          ],
        ),
      );
    }
    if (f.type == 'select') {
      final options = f.options ?? const [];
      final hasValue = options.any((o) => o[0] == value);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: DropdownButtonFormField<String>(
          initialValue: hasValue ? value : (options.isEmpty ? null : options.first[0]),
          decoration: InputDecoration(labelText: f.label, isDense: true, border: const OutlineInputBorder()),
          items: [
            for (final o in options)
              DropdownMenuItem(value: o[0], child: Text(o[1], style: const TextStyle(fontSize: 13))),
          ],
          onChanged: (v) => setState(() => _draft[f.key] = v ?? ''),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextFormField(
        key: ValueKey('field-${f.key}'),
        initialValue: value,
        obscureText: f.type == 'password',
        enableSuggestions: f.type != 'password',
        autocorrect: f.type != 'password',
        keyboardType: f.type == 'number' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        decoration: InputDecoration(
          labelText: f.label,
          hintText: f.type == 'password' ? tr('من BotFather — بيتخزن على السيرفر ومش بيرجع للقراءة') : null,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) => _draft[f.key] = v,
      ),
    );
  }

  /// مصالحة مع السيرفر — بتضيف الناقص وتصحح الأرقام من غير ما تمسح شغل الجهاز.
  Widget _reconcileCard() {
    if (!canManageSettings(widget.role)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('مصالحة مع السيرفر'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 4),
            Text(
                tr('بتقارن الأصناف والأسعار والرصيد والتشغيلات والعملاء مع السيرفر: بتضيف الناقص، بتصحح الأرقام، وبتشيل اللي اتشال من السيرفر — من غير ما تمسح العمليات اللي لسه ما اترفعتش.'),
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            if (_reconcileResult != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_reconcileResult!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _resetting ? null : _reconcile,
                  icon: _resetting
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.sync_rounded, size: 18),
                  label: Text(tr('صالِح دلوقتي'), style: const TextStyle(fontSize: 12.5)),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _resetting ? null : () => setState(() => _showAdvanced = !_showAdvanced),
                  child: Text(_showAdvanced ? tr('إخفاء المتقدم') : tr('متقدم'),
                      style: const TextStyle(fontSize: 12)),
                ),
              ],
            ),
            if (_showAdvanced) ...[
              const Divider(height: 18),
              Text(tr('مسح كل البيانات المحلية'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: PharmColors.danger)),
              const SizedBox(height: 3),
              Text(
                  tr('بتمسح الفواتير والمرتجعات والورديات والطابور من الجهاز. الأصناف والعملاء هيتسحبوا من السيرفر من جديد.'),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _resetting ? null : _resetLocal,
                style: OutlinedButton.styleFrom(foregroundColor: PharmColors.danger),
                icon: const Icon(Icons.delete_forever_rounded, size: 18),
                label: Text(tr('امسح كل البيانات'), style: const TextStyle(fontSize: 12)),
              ),
              const SizedBox(height: 14),
              Text(tr('إعادة التفعيل (تغيير الصيدلية)'),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: PharmColors.danger)),
              const SizedBox(height: 3),
              Text(
                  tr('بتمسح ترخيص الجهاز والصيدلية والجلسة من الجهاز، والتطبيق بيرجع لشاشة التفعيل زي أول مرة. الفواتير والأصناف مش بتتمسح.'),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: _resetting ? null : _reActivate,
                style: OutlinedButton.styleFrom(foregroundColor: PharmColors.danger),
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: Text(tr('إعادة التفعيل'), style: const TextStyle(fontSize: 12)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool _resetting = false;
  bool _showAdvanced = false;
  String? _reconcileResult;

  Future<void> _reconcile() async {
    setState(() {
      _resetting = true;
      _reconcileResult = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final api = await ApiClient.fromSettings();
      final report = await CatalogSync(api: api).reconcile();
      await SyncStatus.instance.refresh();
      if (!mounted) return;
      setState(() => _reconcileResult = report.summary);
      messenger.showSnackBar(SnackBar(content: Text(report.summary)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(trf('تعذرت المصالحة: {error}', {'error': e}))));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  /// إعادة التفعيل: بتمسح الترخيص والصيدلية والجلسة وترجّع شاشة التفعيل.
  /// بتأكيد مكتوب لأنها بتخرج المستخدم من الحساب.
  Future<void> _reActivate() async {
    final word = TextEditingController();
    String? wordError;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('إعادة التفعيل؟')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('هتخرج من الحساب، والصيدلية والترخيص هيتمسحوا من الجهاز، وهتحتاج مفتاح الترخيص تاني (أو «مالك عام»). الفواتير والأصناف مش بتتمسح.')),
              const SizedBox(height: 6),
              Text(tr('اسم الجهاز وكود الصيدلية هيفضلوا زي ما هم، فمش هتحتاج تدخلهم تاني.'),
                  style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(ctx))),
              const SizedBox(height: 10),
              TextField(
                controller: word,
                decoration: InputDecoration(
                  hintText: tr('اكتب «تفعيل» للتأكيد'),
                  isDense: true,
                  errorText: wordError,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(
              onPressed: () {
                final typed = word.text.trim();
                final match = typed == tr('تفعيل') || typed.toLowerCase() == 'activate';
                if (!match) {
                  // قبل كده الديالوج كان بيقفل من غير أي رسالة — الزرار يبان ميت.
                  setLocal(() => wordError = tr('اكتب كلمة «تفعيل» زي ما هي عشان نكمل'));
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: Text(tr('إعادة التفعيل')),
            ),
          ],
        ),
      ),
    );
    word.dispose();
    if (ok != true || !mounted) return;
    setState(() => _resetting = true);
    try {
      final settings = await AppSettings.load();
      await settings.clearActivation();
      // المسار بيرجع يقرا الإعدادات ويوديه لشاشة التفعيل.
      RootGate.restartSignal.value++;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('اتمسح التفعيل من الجهاز - جاري الرجوع لشاشة التفعيل'))));
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(trf('تعذرت إعادة التفعيل: {error}', {'error': '$e'}))));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  /// مسح كل البيانات — تحت «متقدم» بتأكيد مزدوج وكتابة كلمة التأكيد.
  Future<void> _resetLocal() async {
    final first = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('مسح كل البيانات المحلية؟')),
        content: Text(tr('ده مش مصالحة: الفواتير والمرتجعات والورديات والطابور هيتمسحوا من الجهاز.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('متابعة'))),
        ],
      ),
    );
    if (first != true || !mounted) return;
    final word = TextEditingController();
    final second = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('اكتب «مسح» للتأكيد')),
        content: TextField(
          controller: word,
          decoration: InputDecoration(hintText: tr('مسح'), isDense: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(
            onPressed: () {
              final typed = word.text.trim().toLowerCase();
              Navigator.pop(ctx, typed == 'wipe' || typed == tr('مسح'));
            },
            child: Text(tr('امسح')),
          ),
        ],
      ),
    );
    if (second != true || !mounted) return;
    setState(() => _resetting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await LocalDb.resetLocalData();
      final api = await ApiClient.fromSettings();
      final report = await CatalogSync(api: api).reconcile();
      await SyncStatus.instance.refresh();
      messenger.showSnackBar(SnackBar(content: Text(report.summary)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(trf('تعذر السحب: {error}', {'error': e}))));
    } finally {
      if (mounted) setState(() => _resetting = false);
    }
  }

  Widget _roleLimitsCard() {
    final b = _bundle!;
    final rows = [
      [tr('أقصى خصم كاشير'), '${b.number('max_discount_percent_cashier').toStringAsFixed(0)}%'],
      [tr('أقصى خصم صيدلي'), '${b.number('max_discount_percent_pharmacist').toStringAsFixed(0)}%'],
      [tr('أقصى خصم مدير'), '${b.number('max_discount_percent_manager').toStringAsFixed(0)}%'],
      [tr('إلغاء الفاتورة من دور'), roleLabel(b.text('cancel_invoice_min_role'))],
      [tr('المرتجعات من دور'), roleLabel(b.text('return_min_role'))],
      [tr('تغيير السعر يحتاج موافقة'), b.flag('price_change_approval_required') ? tr('نعم') : tr('لا')],
      [tr('تجاوز الخصم بموافقة مدير'), b.flag('discount_approval_required') ? tr('نعم') : tr('لا')],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('صلاحيات الأدوار (من الإعدادات)'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: Text(r[0], style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)))),
                    Text(r[1], style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _warehousesCard() {
    final wh = _bundle!.warehouses;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('المخازن'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            if (wh.isEmpty)
              Text(tr('مفيش مخازن مسجلة'), style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)))
            else
              for (final w in wh)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(child: Text(w.name, style: const TextStyle(fontSize: 13))),
                      Text(
                          trf('{branch} · {state}', {
                            'branch': w.branchName,
                            'state': w.active ? tr('نشط') : tr('معطّل'),
                          }),
                          style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                    ],
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _teamTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final bundle = _bundle;
    if (bundle == null) {
      return ListView(
        padding: const EdgeInsets.all(14),
        children: [ErrorBanner(_error ?? tr('مفيش بيانات فريق'))],
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(trf('{count} عضو في الفريق', {'count': bundle.users.length}),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              FilledButton.icon(
                onPressed: () => _editUser(null),
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: Text(tr('إضافة عضو')),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final u in bundle.users) _userCard(u),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _userCard(TeamMember u) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(u.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: PharmColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(roleLabel(u.role),
                            style: const TextStyle(fontSize: 11, color: PharmColors.primary, fontWeight: FontWeight.w700)),
                      ),
                      if (!u.active)
                        Padding(
                          padding: EdgeInsetsDirectional.only(start: 6),
                          child: Text(tr('موقوف'), style: TextStyle(fontSize: 11, color: PharmColors.danger)),
                        ),
                    ],
                  ),
                  SizedBox(height: 3),
                  Text(u.email, style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
                  Text(
                    [
                      if (u.branchName.isNotEmpty) u.branchName,
                      if (u.phone.isNotEmpty) u.phone,
                      u.hasPin ? tr('PIN مضبوط') : tr('مفيش PIN'),
                      if (u.salary > 0)
                        trf('راتب {amount}', {'amount': u.salary.toStringAsFixed(0)}),
                      if (u.commissionPercent > 0)
                        trf('عمولة {percent}%', {'percent': u.commissionPercent.toStringAsFixed(0)}),
                    ].join(' · '),
                    style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context)),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => _editUser(u),
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: tr('تعديل'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editUser(TeamMember? member) async {
    final bundle = _bundle;
    if (bundle == null) return;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _UserSheet(member: member, branches: bundle.branches),
    );
    if (result == null) return;
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      if (member == null) {
        await _repo.createUser(result);
      } else {
        await _repo.updateUser(member.id, result);
      }
      final fresh = await _repo.fetch();
      if (!mounted) return;
      _applyBundle(fresh, stale: false);
      setState(() {
        _saving = false;
        _notice = member == null
            ? trf('اتضاف عضو جديد: {name}', {'name': result['name']})
            : trf('اتعدّلت بيانات {name}', {'name': result['name']});
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = trf('مش قادر أحفظ العضو ({error}).', {'error': _short(e)});
      });
    }
  }
}

/// شيت إضافة/تعديل عضو فريق.
class _UserSheet extends StatefulWidget {
  const _UserSheet({required this.member, required this.branches});

  final TeamMember? member;
  final List<BranchRef> branches;

  @override
  State<_UserSheet> createState() => _UserSheetState();
}

class _UserSheetState extends State<_UserSheet> {
  late final Map<String, TextEditingController> _c = {
    'name': TextEditingController(text: widget.member?.name ?? ''),
    'email': TextEditingController(text: widget.member?.email ?? ''),
    'phone': TextEditingController(text: widget.member?.phone ?? ''),
    'job_title': TextEditingController(text: widget.member?.jobTitle ?? ''),
    'salary': TextEditingController(text: widget.member == null ? '' : widget.member!.salary.toStringAsFixed(0)),
    'commission_percent': TextEditingController(
        text: widget.member == null ? '' : widget.member!.commissionPercent.toStringAsFixed(0)),
    'password': TextEditingController(),
    'pin': TextEditingController(),
  };
  late String _role = widget.member?.role ?? 'cashier';
  late int? _branchId = widget.member?.branchId ?? (widget.branches.isEmpty ? null : widget.branches.first.id);
  late bool _active = widget.member?.active ?? true;
  String? _error;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final name = _c['name']!.text.trim();
    final email = _c['email']!.text.trim();
    final password = _c['password']!.text.trim();
    final pin = _c['pin']!.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('الاسم مطلوب'));
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = tr('البريد مطلوب وصحيح'));
      return;
    }
    final isNew = widget.member == null;
    if (isNew && password.length < 10) {
      setState(() => _error = tr('كلمة المرور لازم ١٠ حروف على الأقل'));
      return;
    }
    if (password.isNotEmpty && password.length < 10) {
      setState(() => _error = tr('كلمة المرور لازم ١٠ حروف على الأقل'));
      return;
    }
    if (pin.isNotEmpty && (pin.length < 4 || pin.length > 8 || int.tryParse(pin) == null)) {
      setState(() => _error = tr('الـPIN من ٤ لـ٨ أرقام'));
      return;
    }
    final body = <String, dynamic>{
      'name': name,
      'email': email,
      'role': _role,
      'phone': _c['phone']!.text.trim(),
      'branch_id': _branchId,
      'job_title': _c['job_title']!.text.trim(),
      'salary': double.tryParse(_c['salary']!.text.trim()) ?? 0,
      'commission_percent': double.tryParse(_c['commission_percent']!.text.trim()) ?? 0,
    };
    if (password.isNotEmpty) body['password'] = password;
    if (pin.isNotEmpty) body['pin'] = pin;
    if (!isNew) body['active'] = _active ? 1 : 0;
    Navigator.pop(context, body);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.member == null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isNew
                  ? tr('عضو فريق جديد')
                  : trf('تعديل {name}', {'name': widget.member!.name}),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 12),
              _field('name', tr('الاسم')),
              _field('email', tr('البريد'), keyboard: TextInputType.emailAddress),
              _field('phone', tr('الهاتف'), keyboard: TextInputType.phone),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: InputDecoration(labelText: tr('الدور'), isDense: true, border: OutlineInputBorder()),
                items: [
                  for (final entry in kRoles.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _role = v ?? 'cashier'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int?>(
                initialValue: _branchId,
                decoration: InputDecoration(labelText: tr('الفرع الأساسي'), isDense: true, border: OutlineInputBorder()),
                items: [
                  for (final b in widget.branches) DropdownMenuItem(value: b.id, child: Text(b.name)),
                ],
                onChanged: (v) => setState(() => _branchId = v),
              ),
              const SizedBox(height: 8),
              _field('job_title', tr('المسمى الوظيفي')),
              Row(
                children: [
                  Expanded(child: _field('salary', tr('الراتب الشهري'), keyboard: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: _field('commission_percent', tr('عمولة %'), keyboard: TextInputType.number)),
                ],
              ),
              _field('password', isNew ? tr('كلمة المرور (١٠+ حروف)') : tr('كلمة مرور جديدة (اختياري)'), obscure: true),
              _field('pin', tr('PIN سريع ٤-٨ أرقام (اختياري)'), keyboard: TextInputType.number),
              if (!isNew)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('نشط'), style: TextStyle(fontSize: 13)),
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                ErrorBanner(_error!),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _submit,
                      child: Text(isNew ? tr('إضافة') : tr('حفظ')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('إلغاء'))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(String key, String label, {TextInputType? keyboard, bool obscure = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _c[key],
        keyboardType: keyboard,
        obscureText: obscure,
        decoration: InputDecoration(labelText: label, isDense: true, border: const OutlineInputBorder()),
      ),
    );
  }
}
