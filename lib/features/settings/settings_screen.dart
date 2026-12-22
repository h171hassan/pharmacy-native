import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/settings_repository.dart';
import '../../widgets/common.dart';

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

const List<_Group> _schema = [
  _Group('بيانات الصيدلية', [
    _Field('pharmacy_name', 'اسم الصيدلية'),
    _Field('address', 'العنوان'),
    _Field('phone', 'التليفون'),
    _Field('commercial_register', 'السجل التجاري'),
    _Field('tax_number', 'الرقم الضريبي'),
    _Field('license_number', 'رقم ترخيص الصيدلية'),
    _Field('currency', 'العملة'),
  ]),
  _Group('الضرائب والفواتير', [
    _Field('tax_rate', 'نسبة الضريبة %', type: 'number'),
    _Field('tax_included', 'السعر شامل الضريبة', type: 'bool'),
    _Field('invoice_prefix', 'بادئة الفواتير'),
    _Field('next_invoice_number', 'رقم الفاتورة التالي', type: 'number'),
    _Field('invoice_number_padding', 'خانات الترقيم', type: 'number'),
    _Field('receipt_show_tax', 'إظهار الضريبة في الإيصال', type: 'bool'),
    _Field('receipt_footer', 'تذييل الإيصال'),
  ]),
  _Group('المخزون', [
    _Field('fefo_required', 'إجباري FEFO (الأقرب صلاحية أولًا)', type: 'bool'),
    _Field('expiry_alert_days', 'تنبيه الصلاحية قبل', type: 'select', options: [
      ['30', '٣٠ يوم'],
      ['60', '٦٠ يوم'],
      ['90', '٩٠ يوم'],
    ]),
    _Field('default_reorder_point', 'حد إعادة الطلب الافتراضي', type: 'number'),
    _Field('allow_zero_stock_sale', 'البيع لما المخزون صفر', type: 'select', options: [
      ['0', 'ممنوع'],
      ['1', 'مسموح'],
    ]),
    _Field('sell_by_box', 'بيع بالعلبة', type: 'bool'),
    _Field('sell_by_strip', 'بيع بالشريط', type: 'bool'),
    _Field('sell_by_tablet', 'بيع بالقرص', type: 'bool'),
    _Field('default_tablets_per_strip', 'أقراص/شريط افتراضي', type: 'number'),
  ]),
  _Group('الأسعار والخصومات', [
    _Field('default_price_source', 'سعر البيع الافتراضي', type: 'select', options: [
      ['strip', 'سعر الشريط'],
      ['box', 'سعر العلبة ÷ الشرائط'],
    ]),
    _Field('price_rounding', 'تقريب إجمالي الفاتورة', type: 'select', options: [
      ['0', 'بدون تقريب'],
      ['0.25', 'لأقرب ٠.٢٥'],
      ['0.5', 'لأقرب ٠.٥'],
      ['1', 'لأقرب جنيه'],
      ['5', 'لأقرب ٥ جنيه'],
    ]),
    _Field('delivery_fee', 'رسوم التوصيل', type: 'number'),
    _Field('cashier_pin_enabled', 'دخول الكاشير بـPIN سريع', type: 'bool'),
    _Field('max_discount_percent_cashier', 'أقصى خصم كاشير %', type: 'number'),
    _Field('max_discount_percent_pharmacist', 'أقصى خصم صيدلي %', type: 'number'),
    _Field('max_discount_percent_manager', 'أقصى خصم مدير %', type: 'number'),
  ]),
  _Group('الطباعة والأجهزة', [
    _Field('receipt_printer_name', 'طابعة الإيصالات (اسمها في النظام)'),
    _Field('receipt_width', 'مقاس ورق الإيصال', type: 'select', options: [
      ['58', '٥٨ مم'],
      ['80', '٨٠ مم'],
    ]),
    _Field('receipt_font', 'حجم خط الإيصال', type: 'number'),
    _Field('cash_drawer_enabled', 'درج نقود موصول', type: 'bool'),
    _Field('label_printer_name', 'طابعة الملصقات'),
    _Field('label_size', 'مقاس الملصق', type: 'select', options: [
      ['38x25', '٣٨×٢٥ مم'],
      ['50x25', '٥٠×٢٥ مم'],
      ['58x40', '٥٨×٤٠ مم'],
      ['40x30', '٤٠×٣٠ مم'],
      ['30x20', '٣٠×٢٠ مم'],
    ]),
    _Field('scanner_prefix', 'قارئ الباركود Prefix'),
    _Field('scanner_suffix', 'قارئ الباركود Suffix', type: 'select', options: [
      ['Enter', 'Enter'],
      ['Tab', 'Tab'],
    ]),
  ]),
  _Group('النسخ والإشعارات', [
    _Field('backup_auto', 'نسخة تلقائية يومية', type: 'bool'),
    _Field('backup_retention_days', 'الاحتفاظ بآخر (نسخة يومية)', type: 'number'),
    _Field('notify_channel', 'قناة التنبيهات', type: 'select', options: [
      ['internal', 'داخل السيستم'],
      ['telegram', 'تليجرام مباشرة بالبوت'],
      ['whatsapp', 'واتساب عبر مزود Webhook'],
    ]),
    _Field('notify_expiry', 'تنبيه صلاحية', type: 'bool'),
    _Field('notify_shortages', 'تنبيه نواقص', type: 'bool'),
    _Field('notify_daily_report', 'تقرير يومي تلقائي', type: 'bool'),
    _Field('notify_telegram_phone', 'رقم موبايل تليجرام المستلم'),
    _Field('notify_telegram_bot_token', 'توكن بوت تليجرام (سر، للمدير فقط)', type: 'password'),
    _Field('notify_telegram_chat_id', 'Telegram Chat ID (يتكتشف تلقائيًا)'),
    _Field('notify_branch_alerts', 'تنبيهات مجمّعة باسم الفرع', type: 'bool'),
    _Field('notify_branch_ids', 'فروع التنبيهات (فاضي = كل الفروع النشطة) — مثال: 1003,1004'),
    _Field('notify_shift_variance', 'تنبيه فروق عهدة الورديات', type: 'bool'),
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
        _applyBundle(cached, stale: true, note: 'مش قادر أجيب إعدادات جديدة (${_short(e)}). اللي تحت آخر نسخة محفوظة.');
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
      setState(() => _notice = 'مفيش تغييرات عشان تتحفظ.');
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
        _notice = 'اتحفظت الإعدادات ($changed تغيير).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'مش قادر أحفظ (${_short(e)}). التغييرات لسه في الشاشة، جرّب تاني.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: const Text('الإعدادات والفريق')),
          body: const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text('الإعدادات والفريق للمدير أو المالك فقط.',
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
          title: const Text('الإعدادات والفريق'),
          bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'الإعدادات'), Tab(text: 'الفريق')]),
          actions: [
            if (_tabs.index == 0)
              TextButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ'),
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
          ErrorBanner(_error ?? 'مفيش إعدادات'),
          const SizedBox(height: 8),
          Center(
            child: FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('حاول تاني'),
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
            child: Text('نسخة محفوظة: ${_bundle!.fetchedAt ?? ""}',
                style: const TextStyle(fontSize: 11, color: PharmColors.muted)),
          ),
        for (final group in _schema) _groupCard(group),
        _telegramCard(),
        _branchAlertsCard(),
        _roleLimitsCard(),
        _warehousesCard(),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: Text(changes == 0 ? 'حفظ' : 'حفظ ($changes تغيير)'),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('تحديث'),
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
            ? '✅ اتربط البوت @${result.botUsername} — Chat ID: ${result.chatId}'
                '${action == 'test' ? (result.sent ? ' — رسالة الاختبار وصلت ✅' : ' — الاختبار فشل: ${result.note}') : ''}'
            : 'تعذر الربط: ${result.error.isEmpty ? 'رد غير متوقع من السيرفر' : result.error}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _tgBusy = false;
        _tgNote = 'تعذر الربط (${_short(e)}). اتأكد إن النت شغال وإن التوكن صح.';
      });
    }
  }

  Widget _telegramCard() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ربط تليجرام', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            const Text('حط التوكن ورقم الموبايل، وبعدين اكتشف الـChat ID. التوكن بيتخزن على السيرفر ومش بيرجع للقراءة أبدًا.',
                style: TextStyle(fontSize: 11.5, color: PharmColors.muted)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _tgBusy ? null : () => _telegramTest('test'),
                    icon: _tgBusy
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.send_outlined, size: 16),
                    label: const Text('اكتشاف Chat ID وإرسال رسالة اختبار', style: TextStyle(fontSize: 12)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _tgBusy ? null : () => _telegramTest('discover'),
                  child: const Text('اكتشاف بس', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            if (_tgNote != null) ...[
              const SizedBox(height: 8),
              Text(_tgNote!, style: const TextStyle(fontSize: 12)),
            ],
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
              ? 'الرسالة اتبنت بس ما اتبعتتش: ${result.note}'
              : (result.error.isNotEmpty ? result.error : 'الرسالة اتبنت بس ما اتبعتتش.');
        } else if (result.text.isEmpty) {
          _alertsError = 'اتبعتت بس السيرفر مرجّعش نص الرسالة.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _alertsBusy = false;
        _alertsError = 'تعذر إرسال الاختبار (${_short(e)}).';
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
            const Text('تنبيهات الفروع', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            const Text('التنبيهات بتتجمع باسم الفرع في رسالة واحدة للمالك. حدد الفروع فوق أو سيبها فاضية لكل الفروع النشطة.',
                style: TextStyle(fontSize: 11.5, color: PharmColors.muted)),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _alertsBusy ? null : _alertsTest,
              icon: _alertsBusy
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.notifications_active_outlined, size: 16),
              label: const Text('ابعت اختبار', style: TextStyle(fontSize: 12)),
            ),
            if (_alertsText != null) ...[
              const SizedBox(height: 10),
              const Text('معاينة الرسالة:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: PharmColors.mintSoft,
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
          hintText: f.type == 'password' ? 'من BotFather — بيتخزن على السيرفر ومش بيرجع للقراءة' : null,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (v) => _draft[f.key] = v,
      ),
    );
  }

  Widget _roleLimitsCard() {
    final b = _bundle!;
    final rows = [
      ['أقصى خصم كاشير', '${b.number('max_discount_percent_cashier').toStringAsFixed(0)}%'],
      ['أقصى خصم صيدلي', '${b.number('max_discount_percent_pharmacist').toStringAsFixed(0)}%'],
      ['أقصى خصم مدير', '${b.number('max_discount_percent_manager').toStringAsFixed(0)}%'],
      ['إلغاء الفاتورة من دور', roleLabel(b.text('cancel_invoice_min_role'))],
      ['المرتجعات من دور', roleLabel(b.text('return_min_role'))],
      ['تغيير السعر يحتاج موافقة', b.flag('price_change_approval_required') ? 'نعم' : 'لا'],
      ['تجاوز الخصم بموافقة مدير', b.flag('discount_approval_required') ? 'نعم' : 'لا'],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('صلاحيات الأدوار (من الإعدادات)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: Text(r[0], style: const TextStyle(fontSize: 12, color: PharmColors.muted))),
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
            const Text('المخازن', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(height: 6),
            if (wh.isEmpty)
              const Text('مفيش مخازن مسجلة', style: TextStyle(fontSize: 12, color: PharmColors.muted))
            else
              for (final w in wh)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(child: Text(w.name, style: const TextStyle(fontSize: 13))),
                      Text('${w.branchName} · ${w.active ? "نشط" : "معطّل"}',
                          style: const TextStyle(fontSize: 11, color: PharmColors.muted)),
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
        children: [ErrorBanner(_error ?? 'مفيش بيانات فريق')],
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
                child: Text('${bundle.users.length} عضو في الفريق',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              FilledButton.icon(
                onPressed: () => _editUser(null),
                icon: const Icon(Icons.person_add_alt, size: 18),
                label: const Text('إضافة عضو'),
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
                        const Padding(
                          padding: EdgeInsetsDirectional.only(start: 6),
                          child: Text('موقوف', style: TextStyle(fontSize: 11, color: PharmColors.danger)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(u.email, style: const TextStyle(fontSize: 12, color: PharmColors.muted)),
                  Text(
                    [
                      if (u.branchName.isNotEmpty) u.branchName,
                      if (u.phone.isNotEmpty) u.phone,
                      u.hasPin ? 'PIN مضبوط' : 'مفيش PIN',
                      if (u.salary > 0) 'راتب ${u.salary.toStringAsFixed(0)}',
                      if (u.commissionPercent > 0) 'عمولة ${u.commissionPercent.toStringAsFixed(0)}%',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 11, color: PharmColors.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => _editUser(u),
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: 'تعديل',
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
        _notice = member == null ? 'اتضاف عضو جديد: ${result['name']}' : 'اتعدّلت بيانات ${result['name']}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'مش قادر أحفظ العضو (${_short(e)}).';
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
      setState(() => _error = 'الاسم مطلوب');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'البريد مطلوب وصحيح');
      return;
    }
    final isNew = widget.member == null;
    if (isNew && password.length < 10) {
      setState(() => _error = 'كلمة المرور لازم ١٠ حروف على الأقل');
      return;
    }
    if (password.isNotEmpty && password.length < 10) {
      setState(() => _error = 'كلمة المرور لازم ١٠ حروف على الأقل');
      return;
    }
    if (pin.isNotEmpty && (pin.length < 4 || pin.length > 8 || int.tryParse(pin) == null)) {
      setState(() => _error = 'الـPIN من ٤ لـ٨ أرقام');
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
              Text(isNew ? 'عضو فريق جديد' : 'تعديل ${widget.member!.name}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              const SizedBox(height: 12),
              _field('name', 'الاسم'),
              _field('email', 'البريد', keyboard: TextInputType.emailAddress),
              _field('phone', 'الهاتف', keyboard: TextInputType.phone),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'الدور', isDense: true, border: OutlineInputBorder()),
                items: [
                  for (final entry in kRoles.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _role = v ?? 'cashier'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int?>(
                initialValue: _branchId,
                decoration: const InputDecoration(labelText: 'الفرع الأساسي', isDense: true, border: OutlineInputBorder()),
                items: [
                  for (final b in widget.branches) DropdownMenuItem(value: b.id, child: Text(b.name)),
                ],
                onChanged: (v) => setState(() => _branchId = v),
              ),
              const SizedBox(height: 8),
              _field('job_title', 'المسمى الوظيفي'),
              Row(
                children: [
                  Expanded(child: _field('salary', 'الراتب الشهري', keyboard: TextInputType.number)),
                  const SizedBox(width: 8),
                  Expanded(child: _field('commission_percent', 'عمولة %', keyboard: TextInputType.number)),
                ],
              ),
              _field('password', isNew ? 'كلمة المرور (١٠+ حروف)' : 'كلمة مرور جديدة (اختياري)', obscure: true),
              _field('pin', 'PIN سريع ٤-٨ أرقام (اختياري)', keyboard: TextInputType.number),
              if (!isNew)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('نشط', style: TextStyle(fontSize: 13)),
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
                      child: Text(isNew ? 'إضافة' : 'حفظ'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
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
