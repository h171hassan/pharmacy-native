import 'dart:async';

import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/api_client.dart';
import '../data/license_key.dart';
import '../data/models.dart';
import '../data/pharmacy_directory.dart';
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
  });

  final AppSettings settings;
  final String? reason;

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

  LicenseTarget _target = LicenseTarget.pharmacy;
  PharmacyOption? _selected;
  List<PharmacyOption> _results = const [];
  Timer? _debounce;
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
    _debounce?.cancel();
    _key.dispose();
    _device.dispose();
    _server.dispose();
    _search.dispose();
    _directory.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final q = PharmacyDirectory.normalizeQuery(value);
    if (q.length < PharmacyDirectory.minQueryLength) {
      setState(() {
        _results = const [];
        _searching = false;
        _searchNote = q.isEmpty ? null : 'اكتب ${PharmacyDirectory.minQueryLength} حروف على الأقل';
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 400), () => _runSearch(q));
  }

  Future<void> _runSearch(String q) async {
    final result = await _directory.search(q);
    if (!mounted) return;
    setState(() {
      _searching = false;
      _results = result.items;
      _searchNote = result.error ??
          (result.items.isEmpty ? 'مفيش صيدلية بالاسم ده. جرّب اسم تاني أو أدخل الكود يدويًا.' : null);
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final keyError = LicenseKeyParser.validate(_key.text);
    if (keyError != null) {
      setState(() => _error = keyError);
      return;
    }
    if (_device.text.trim().isEmpty) {
      setState(() => _error = 'أدخل اسم الجهاز/المكان');
      return;
    }
    final slug = _target == LicenseTarget.owner ? '' : (_selected?.slug ?? '');
    if (_target == LicenseTarget.pharmacy && slug.isEmpty) {
      setState(() => _error = 'اختار الصيدلية الأول');
      return;
    }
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('✅ تم تفعيل الجهاز — ${lic.clientName.isEmpty ? 'الصيدلية' : lic.clientName}')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.status == 404) {
          // كود الصيدلية غلط — نرجع لشاشة الاختيار ومفيش أي تفعيل بيتخزن.
          _selected = null;
          _target = LicenseTarget.pharmacy;
          _error = 'كود الصيدلية غير صحيح — اختار الصيدلية من القائمة تاني.';
        } else {
          _error = e.message;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'حصل خطأ غير متوقع: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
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
            const Text('نظام الصيدلية',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: PharmColors.primaryDark)),
            const SizedBox(height: 4),
            const Text('تفعيل الجهاز — مرة واحدة بس',
                style: TextStyle(color: PharmColors.muted, fontSize: 13.5)),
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
                      const Expanded(
                        child: Text('تفعيل السيستم',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    widget.reason ?? 'اختار الصيدلية، وأدخل مفتاح الترخيص واسم الجهاز عشان تفعّل السيستم.',
                    style: const TextStyle(color: PharmColors.muted, height: 1.6, fontSize: 13.5),
                  ),
                  const SizedBox(height: 16),
                  _targetSwitch(),
                  const SizedBox(height: 16),
                  if (_target == LicenseTarget.pharmacy) ...[
                    _pharmacyPicker(),
                    const SizedBox(height: 16),
                  ],
                  const FieldLabel('مفتاح الترخيص', hint: 'يبدأ بـ PHARM2'),
                  TextField(
                    controller: _key,
                    minLines: 3,
                    maxLines: 5,
                    obscureText: _obscureKey,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.5),
                    decoration: InputDecoration(
                      hintText: 'PHARM2.xxxxxxxx.xxxxxxxx',
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? 'إظهار' : 'إخفاء',
                        icon: Icon(_obscureKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            color: PharmColors.muted),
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
                            child: Text('المفتاح لصيدلية: ${parsed.clientName}',
                                style: const TextStyle(color: PharmColors.primary, fontSize: 12.5)),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  const FieldLabel('اسم الجهاز/المكان', hint: 'مثال: كاشير الفرع الرئيسي'),
                  TextField(
                    controller: _device,
                    decoration: const InputDecoration(hintText: 'كاشير الفرع الرئيسي'),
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
                              color: PharmColors.muted, size: 20),
                          const SizedBox(width: 6),
                          const Text('إعدادات متقدمة',
                              style: TextStyle(color: PharmColors.muted, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                  if (_showAdvanced) ...[
                    const FieldLabel('عنوان الخادم'),
                    TextField(
                      controller: _server,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: const InputDecoration(hintText: ApiClient.defaultBaseUrl),
                    ),
                  ],
                  if (_error != null) ErrorBanner(_error!),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: 'تفعيل السيستم',
                    icon: Icons.verified_user_outlined,
                    busy: _busy,
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.fingerprint, size: 15, color: PharmColors.muted),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'معرّف التثبيت: ${widget.settings.installId}',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(color: PharmColors.muted, fontSize: 11),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text('التفعيل مرة واحدة على كل جهاز، وبيتفضل محفوظ عليه.',
                style: TextStyle(color: PharmColors.muted, fontSize: 12)),
          ],
        ),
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
          _targetTab('صيدلية', Icons.local_pharmacy_outlined, LicenseTarget.pharmacy),
          _targetTab('مالك عام', Icons.admin_panel_settings_outlined, LicenseTarget.owner),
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
              Icon(icon, size: 17, color: active ? PharmColors.primary : PharmColors.muted),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      color: active ? PharmColors.primaryDark : PharmColors.muted,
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
                      style: const TextStyle(color: PharmColors.muted, fontSize: 11.5)),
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
              child: const Text('تغيير'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FieldLabel('الصيدلية', hint: 'ابحث بالاسم'),
        TextField(
          controller: _search,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            hintText: 'اسم الصيدلية…',
            prefixIcon: const Icon(Icons.search_rounded, color: PharmColors.muted),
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
                style: const TextStyle(color: PharmColors.muted, fontSize: 12.5)),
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
            child: Text(_manualSlug ? 'إلغاء الإدخال اليدوي' : 'إدخال كود الصيدلية يدويًا'),
          ),
        ),
        if (_manualSlug) ...[
          const FieldLabel('كود الصيدلية', hint: 'slug'),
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
