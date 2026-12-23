import 'package:flutter/material.dart';
import '../app/i18n.dart';

import '../app/theme.dart';
import '../data/api_client.dart';
import '../data/local_db.dart';
import '../data/license_key.dart';
import '../data/models.dart';
import '../data/pharmacy_directory.dart';
import '../data/pharmacy_search_controller.dart';
import '../data/storage.dart';
import '../widgets/common.dart';

/// نوع الترخيص: صيدلية معيّنة، أو ترخيص جهاز المالك (مالك عام).
enum LicenseTarget { pharmacy, owner }

/// شاشة التفعيل — اختيار الصيدلية من دليل + مفتاح PHARM2 + اسم الجهاز.
///
/// الصيدلية بتتختار مرة واحدة بس: بعد التفعيل بيتخزن مسارها (slug) مع الترخيص،
/// والتطبيق بيستخدمه في كل مرة من غير ما يسأل تاني.
class ActivationScreen extends StatefulWidget {
  const ActivationScreen({
    super.key,
    required this.settings,
    required this.reason,
    required this.onActivate,
    required this.onOwnerContinue,
  });

  final AppSettings settings;
  final String? reason;

  /// «مالك عام»: مفيش مفتاح ترخيص — بنحفظ عنوان السيرفر وبنسجّل حالة الترخيص
  /// (السيرفر بيعتبر النشر owner/grandfathered) وبعدها الدخول بحساب المالك.
  final Future<void> Function({
    required String serverUrl,
    required String deviceName,
  }) onOwnerContinue;

  /// بيرجع الترخيص بعد التفعيل. لو السيرفر رفض الصيدلية (404) لازم يرمي ApiException.
  final Future<LicenseStatus> Function({
    required String licenseKey,
    required String deviceName,
    required String serverUrl,
    required String tenantSlug,
    required bool ownerLicense,
  }) onActivate;

  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  final _key = TextEditingController();
  late final _device = TextEditingController(text: widget.settings.deviceName);
  late final _server = TextEditingController(text: widget.settings.serverUrl);
  final _search = TextEditingController();

  late final PharmacyDirectory _directory =
      PharmacyDirectory(baseUrl: widget.settings.serverUrl);
  late final PharmacySearchController _searchCtl =
      PharmacySearchController(directory: _directory);

  LicenseTarget _target = LicenseTarget.pharmacy;
  PharmacyOption? _selected;
  List<PharmacyOption> _results = const [];
  bool _searching = false;
  String? _searchNote;
  bool _busy = false;
  bool _showAdvanced = false;
  bool _manualSlug = false;
  bool _obscureKey = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // لو الجهاز كان مفعّل قبل كده، بنعرض الصيدلية المحفوظة.
    final saved = widget.settings.tenantSlug;
    if (saved.isNotEmpty) {
      _selected = PharmacyOption(slug: saved, name: saved);
    }
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    _key.dispose();
    _device.dispose();
    _server.dispose();
    _search.dispose();
    _directory.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    // debounce + إسقاط الردود القديمة + حالات واضحة (need_more / empty / 429 / شبكة)
    _searchCtl.onChanged(value, (state) {
      if (!mounted) return;
      setState(() {
        _searching = state.isBusy;
        _results = state.items;
        _searchNote = state.message;
      });
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    // المالك العام: مفيش مفتاح خالص — بس عنوان السيرفر واسم الجهاز.
    if (_target == LicenseTarget.owner) {
      if (_device.text.trim().isEmpty) {
        setState(() => _error = tr('أدخل اسم الجهاز/المكان'));
        return;
      }
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await widget.onOwnerContinue(
          serverUrl: _server.text.trim(),
          deviceName: _device.text.trim(),
        );
        // لو الشاشة لسه موجودة (النداء مرجّعش تنقّل) بنفكّ الزرار بدل ما يفضل لافف.
        if (mounted) setState(() => _busy = false);
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = e is ApiException ? e.message : trf('حصل خطأ غير متوقع: {error}', {'error': e});
        });
      }
      return;
    }
    final keyError = LicenseKeyParser.validate(_key.text);
    if (keyError != null) {
      setState(() => _error = keyError);
      return;
    }
    if (_device.text.trim().isEmpty) {
      setState(() => _error = tr('أدخل اسم الجهاز/المكان'));
      return;
    }
    final slug = _target == LicenseTarget.owner ? '' : (_selected?.slug ?? '');
    if (_target == LicenseTarget.pharmacy && slug.isEmpty) {
      setState(() => _error = tr('اختار الصيدلية الأول'));
      return;
    }
    // الصيدلية اللي كانت على الجهاز قبل التفعيل (لو فيه) — للمقارنة بعد النجاح.
    final previousSlug = widget.settings.tenantSlug;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lic = await widget.onActivate(
        licenseKey: _key.text,
        deviceName: _device.text.trim(),
        serverUrl: _server.text,
        tenantSlug: slug,
        ownerLicense: _target == LicenseTarget.owner,
      );
      if (!mounted) return;
      final devices = (lic.activations != null && lic.maxDevices != null)
          ? ' · ${trf('الأجهزة {used} من {max}', {'used': '${lic.activations}', 'max': '${lic.maxDevices}'})}'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${trf('✅ تم تفعيل الجهاز: {name}', {
                'name': lic.clientName.isEmpty ? tr('الصيدلية') : lic.clientName,
              })}$devices'),
        ),
      );
      // الصيدلية اتغيرت والجهاز فيه بيانات صيدلية تانية: بنسأل قبل ما نكمل،
      // عشان فواتير وعملاء صيدلية مايتلخبطوش بصيدلية تانية.
      final newSlug = lic.slug.isNotEmpty ? lic.slug : slug;
      if (previousSlug.isNotEmpty && newSlug.isNotEmpty && previousSlug != newSlug) {
        await _offerLocalWipe(previousSlug, newSlug);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.status == 404) {
          // كود الصيدلية غلط — نرجع لشاشة الاختيار ومفيش أي تفعيل بيتخزن.
          _selected = null;
          _target = LicenseTarget.pharmacy;
          _error = tr('كود الصيدلية غير صحيح — اختار الصيدلية من القائمة تاني.');
        } else {
          _error = e.message;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = trf('حصل خطأ غير متوقع: {error}', {'error': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// تحذير تغيير الصيدلية على جهاز فيه بيانات: مسح البيانات المحلية اختياري
  /// وصريح (الافتراضي: يسيبها).
  Future<void> _offerLocalWipe(String previousSlug, String newSlug) async {
    final wipe = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('الصيدلية اتغيرت')),
        content: Text(
          '${trf('الجهاز كان مفعّل على صيدلية {old}، ودلوقتي على {new}.', {'old': previousSlug, 'new': newSlug})}\n'
          '${tr('البيانات المحلية اللي على الجهاز (فواتير، عملاء، أصناف) لسه بتاعة الصيدلية القديمة. تحب تمسحها؟')}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('سيبها'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('امسح البيانات المحلية')),
          ),
        ],
      ),
    );
    if (wipe != true || !mounted) return;
    try {
      await LocalDb.resetLocalData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('اتمسحت البيانات المحلية — هتتسحب من السيرفر من جديد.'))));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trf('تعذر مسح البيانات: {error}', {'error': '$e'}))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final parsed = LicenseKeyParser.parse(_key.text);
    return Scaffold(
      body: AuthBackground(
        child: Column(
          children: [
            const BrandMark(size: 76),
            const SizedBox(height: 16),
            Text(tr('نظام الصيدلية'),
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
            const SizedBox(height: 4),
            Text(tr('تفعيل الجهاز — مرة واحدة بس'),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 13.5)),
            const SizedBox(height: 22),
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: PharmColors.mint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.key_rounded, color: PharmColors.primary, size: 20),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(tr('تفعيل السيستم'),
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  SizedBox(height: 12),
                  Text(
                    widget.reason ??
                        (_target == LicenseTarget.owner
                            ? tr('الوضع ده للمالك العام: مفيش مفتاح ترخيص، هتدخل بحسابك على السيرفر بعد كده.')
                            : tr('اختار الصيدلية، وأدخل مفتاح الترخيص واسم الجهاز عشان تفعّل السيستم.')),
                    style: TextStyle(color: PharmColors.mutedOf(context), height: 1.6, fontSize: 13.5),
                  ),
                  const SizedBox(height: 16),
                  _targetSwitch(),
                  const SizedBox(height: 16),
                  if (_target == LicenseTarget.pharmacy) ...[
                    _pharmacyPicker(),
                    const SizedBox(height: 16),
                  ],
                  if (_target == LicenseTarget.pharmacy) ...[
                  FieldLabel(tr('مفتاح الترخيص'), hint: tr('يبدأ بـ PHARM2')),
                  TextField(
                    controller: _key,
                    minLines: 3,
                    maxLines: 5,
                    obscureText: _obscureKey,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.5),
                    decoration: InputDecoration(
                      hintText: 'PHARM2.xxxxxxxx.xxxxxxxx',
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? tr('إظهار') : tr('إخفاء'),
                        icon: Icon(_obscureKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            color: PharmColors.mutedOf(context)),
                        onPressed: () => setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (parsed.isOfficial && (parsed.clientName ?? '').trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline, size: 16, color: PharmColors.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(trf('المفتاح لصيدلية: {name}', {'name': parsed.clientName}),
                                style: const TextStyle(color: PharmColors.primary, fontSize: 12.5)),
                          ),
                        ],
                      ),
                    ),
                  ] else
                    Text(
                      tr('المالك العام بيدخل بحسابه من غير مفتاح ترخيص. اضغط «متابعة للدخول» وبعدها سجّل دخولك.'),
                      style: TextStyle(color: PharmColors.mutedOf(context), height: 1.6, fontSize: 13),
                    ),
                  const SizedBox(height: 16),
                  FieldLabel(tr('اسم الجهاز/المكان'), hint: tr('مثال: كاشير الفرع الرئيسي')),
                  TextField(
                    controller: _device,
                    decoration: InputDecoration(hintText: tr('كاشير الفرع الرئيسي')),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(_showAdvanced ? Icons.expand_less : Icons.expand_more,
                              color: PharmColors.mutedOf(context), size: 20),
                          const SizedBox(width: 6),
                          Text(tr('إعدادات متقدمة'),
                              style: TextStyle(color: PharmColors.mutedOf(context), fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  if (_showAdvanced) ...[
                    FieldLabel(tr('عنوان الخادم')),
                    TextField(
                      controller: _server,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(hintText: ApiClient.defaultBaseUrl),
                    ),
                  ],
                  if (_error != null) ErrorBanner(_error!),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: _target == LicenseTarget.owner
                        ? tr('متابعة للدخول')
                        : tr('تفعيل السيستم'),
                    icon: Icons.verified_user_outlined,
                    busy: _busy,
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.fingerprint, size: 15, color: PharmColors.mutedOf(context)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          trf('معرّف التثبيت: {id}', {'id': widget.settings.installId}),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _telegramNote(context),
            const SizedBox(height: 14),
            Text(tr('التفعيل مرة واحدة على كل جهاز، وبيتفضل محفوظ عليه.'),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12)),
          ],
        ),
      ),
    );
  }

  /// سطر ربط تليجرام في شاشة التفعيل — الربط نفسه بعد الدخول (محتاج حساب).
  Widget _telegramNote(BuildContext context) {
    return PharmCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: PharmColors.mint,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.send_rounded, color: PharmColors.primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('اربط تليجرام بعد الدخول عشان توصلك التنبيهات (نواقص، صلاحية، تحويلات)'),
                  style: TextStyle(fontSize: 12.5, height: 1.6, color: PharmColors.inkOf(context)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              await widget.settings.setTelegramLinkPending(true);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(tr('تمام. أول ما تدخل هيفتح لك شاشة ربط تليجرام.'))),
              );
            },
            icon: const Icon(Icons.link_rounded, size: 17),
            label: Text(tr('اربط تليجرام'), style: const TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _targetSwitch() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PharmColors.mintSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PharmColors.line),
      ),
      child: Row(
        children: [
          _targetTab(tr('صيدلية'), Icons.local_pharmacy_outlined, LicenseTarget.pharmacy),
          _targetTab(tr('مالك عام'), Icons.admin_panel_settings_outlined, LicenseTarget.owner),
        ],
      ),
    );
  }

  Widget _targetTab(String label, IconData icon, LicenseTarget value) {
    final active = _target == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          _target = value;
          _error = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: active
                ? [BoxShadow(color: PharmColors.primary.withValues(alpha: 0.12), blurRadius: 8)]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: active ? PharmColors.primary : PharmColors.mutedOf(context)),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      color: active ? PharmColors.primaryDark : PharmColors.mutedOf(context),
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 13.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pharmacyPicker() {
    if (_selected != null && !_manualSlug) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: PharmColors.mint,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PharmColors.line),
        ),
        child: Row(
          children: [
            const Icon(Icons.storefront_rounded, color: PharmColors.primary, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_selected!.name.isEmpty ? _selected!.slug : _selected!.name,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  Text(_selected!.slug,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
                ],
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                _selected = null;
                _results = const [];
                _searchNote = null;
                _search.clear();
              }),
              child: Text(tr('تغيير')),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FieldLabel(tr('الصيدلية'), hint: tr('ابحث بالاسم')),
        TextField(
          controller: _search,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: tr('اسم الصيدلية…'),
            prefixIcon: Icon(Icons.search_rounded, color: PharmColors.mutedOf(context)),
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                        height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                : null,
          ),
        ),
        if (_searchNote != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_searchNote!,
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
          ),
        if (_results.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PharmColors.line),
            ),
            child: Column(
              children: [
                for (final p in _results)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.local_pharmacy_outlined, color: PharmColors.primary),
                    title: Text(p.name.isEmpty ? p.slug : p.name,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                    subtitle: Text(p.slug,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontSize: 11)),
                    onTap: () => setState(() {
                      _selected = p;
                      _searchNote = null;
                      _error = null;
                    }),
                  ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => setState(() => _manualSlug = !_manualSlug),
            child: Text(_manualSlug ? tr('إلغاء الإدخال اليدوي') : tr('إدخال كود الصيدلية يدويًا')),
          ),
        ),
        if (_manualSlug) ...[
          FieldLabel(tr('كود الصيدلية'), hint: 'slug'),
          TextField(
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(hintText: 'test-pharmacy'),
            onChanged: (v) => setState(() {
              _selected = v.trim().isEmpty ? null : PharmacyOption(slug: v.trim(), name: '');
            }),
          ),
        ],
      ],
    );
  }
}
