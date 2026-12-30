import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../app/i18n.dart';

import '../app/theme.dart';
import '../data/api_client.dart';
import '../data/local_db.dart';
import '../data/input_rules.dart';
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
  /// كود الصيدلية اليدوي — controller ثابت عشان الكتابة ماتضيعش لما الشاشة
  /// تتبني تاني (تغيير عنوان الخادم أو فتح الإعدادات المتقدمة).
  final _manualSlugCtl = TextEditingController();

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
  bool _obscureKey = true;

  /// طلب ربط تليجرام اتسجل من شاشة التفعيل (الربط نفسه بعد الدخول).
  bool _telegramPending = false;

  /// رسالة السبب الجاية من البوابة بتتعرض لحد ما المستخدم يتفاعل، وبعدها
  /// بترجع إرشادات الشاشة العادية. سبب جاي مع بناء الشاشة نفسه (من الترخيص
  /// المحفوظ عند التشغيل) ما يبقاش العنوان الفرعي: بعد إعادة التشغيل الشاشة
  /// بتفتح على الإرشادات بس — السبب يظهر لما المحاولة تفشل، مش قبلها.
  late bool _reasonDismissed = widget.reason != null;

  /// نسخة التطبيق ورقم البيلد — بتظهر قبل الدخول وفي التشخيص.
  String _appVersion = '';
  String? _error;

  /// آخر محاولة في **الجلسة دي** — بتظهر تحت الزرار وفي «تفاصيل التشخيص».
  /// (المحفوظ على الجهاز من جلسة فاتت مايتعرضش بعد إعادة التشغيل: كان بيطلع
  /// «آخر محاولة» قديمة قبل أي محاولة جديدة. التشخيص لسه بيقراه من الإعدادات.)
  String _lastAttempt = '';

  @override
  void initState() {
    super.initState();
    // لو الجهاز كان مفعّل قبل كده، بنعرض الصيدلية المحفوظة.
    final saved = widget.settings.tenantSlug;
    if (saved.isNotEmpty) {
      _selected = PharmacyOption(slug: saved, name: saved);
    }
    // حالة «ربط تليجرام» بتتحفظ على الجهاز — كانت بتتصفر مع كل إعادة تشغيل.
    _telegramPending = widget.settings.telegramLinkPending;
    unawaited(_loadVersion());
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      final build = info.buildNumber.trim();
      setState(() => _appVersion = build.isEmpty ? info.version : '${info.version}+$build');
    } catch (_) {
      // من غير معلومات الحزمة بنسيب السطر فاضي.
    }
  }

  @override
  void dispose() {
    _searchCtl.dispose();
    _key.dispose();
    _device.dispose();
    _server.dispose();
    _search.dispose();
    _manualSlugCtl.dispose();
    _directory.dispose();
    super.dispose();
  }

  /// تصحيح أي حقل بيشيل شريط الخطأ والسنيك بار فورًا — كان السنيك بار بيفضل
  /// ظاهر ٧ ثواني بعد ما المستخدم يصحح القيمة.
  void _clearErrors() {
    if (_error == null && _lastAttempt.isEmpty) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      return;
    }
    setState(() {
      _error = null;
    });
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
  }

  /// فشل محلي أو من السيرفر: رسالة واضحة في الشاشة + سنيك بار (مش بيتغطى
  /// بالكيبورد) + تسجيل المحاولة عشان تفضل معروضة بعد أي إعادة تشغيل.
  void _fail(String message, {required String attempt}) {
    setState(() {
      _error = message;
      _lastAttempt = attempt;
    });
    unawaited(widget.settings.saveActivationAttempt(attempt));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 7)),
    );
  }

  /// محاولة محلية ما وصلتش للسيرفر خالص.
  String _localAttempt(String why) =>
      '${tr('محلي')}: $why (${tr('مفيش طلب اتبعت للسيرفر')})';

  Future<void> _showDiagnostics() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _DiagnosticsDialog(
        serverUrl: _server.text.trim(),
        slug: _target == LicenseTarget.pharmacy ? (_selected?.slug ?? '') : '',
        deviceName: _device.text.trim(),
        installId: widget.settings.installId,
        keyLength: LicenseKeyParser.normalize(_key.text).length,
        appVersion: _appVersion,
        hasLicense: widget.settings.licenseJson != null,
        hasSession: (widget.settings.sessionCookie ?? '').isNotEmpty,
        lastAttempt: _lastAttempt.isNotEmpty ? _lastAttempt : widget.settings.lastActivationAttempt,
      ),
    );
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

  /// فحص سريع لعنوان الخادم قبل ما يتحفظ: عنوان غلط مايتخزنش أصلًا.
  /// مهلة قصيرة (٨ ثواني) عشان الشاشة ماتعلّقش زي ما حصل مع example.com.
  Future<bool> _probeServer(String url) async {
    final api = ApiClient(baseUrl: url, deviceId: widget.settings.installId, tenantSlug: '');
    try {
      await api.raw('GET', '/api/health', timeout: const Duration(seconds: 8));
      return true;
    } on ApiException catch (e) {
      // 404 على /api/health معناه السيرفر موجود وبيرد — كفاية كفحص.
      return e.status > 0 && e.status != 0;
    } catch (_) {
      return false;
    } finally {
      api.dispose();
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    // الخانة الفاضية معناها «استخدم العنوان الافتراضي» — بنملأها فعليًا عشان
    // اللي معروض يبقى هو اللي بيتبعت (كانت بتفضل فاضية وترفض بشكل متكرر).
    if (_server.text.trim().isEmpty) {
      _server.text = widget.settings.serverUrl.trim().isEmpty
          ? ApiClient.defaultBaseUrl
          : widget.settings.serverUrl.trim();
    }
    // التحقق المحلي الأول: العنوان واسم الجهاز قبل أي طلب للسيرفر.
    final urlError = InputRules.serverUrlError(_server.text);
    if (urlError != null) {
      _fail(urlError, attempt: _localAttempt(urlError));
      return;
    }
    final nameError = InputRules.deviceNameError(_device.text);
    if (nameError != null) {
      _fail(nameError, attempt: _localAttempt(nameError));
      return;
    }
    // العنوان لازم يرد قبل ما يتحفظ — وإلا التطبيق بيفضل يحاول عليه في كل فتح.
    final url = _server.text.trim();
    final savedUrl = widget.settings.serverUrl.trim();
    if (url != savedUrl) {
      setState(() => _busy = true);
      final reachable = await _probeServer(url);
      if (!mounted) return;
      setState(() => _busy = false);
      if (!reachable) {
        _server.text = savedUrl.isEmpty ? ApiClient.defaultBaseUrl : savedUrl;
        _fail(
          tr('عنوان الخادم مش بيرد — رجعناه للعنوان المحفوظ. اتأكد من العنوان والإنترنت.'),
          attempt: _localAttempt(tr('عنوان الخادم مش بيرد')),
        );
        return;
      }
    }
    // محاولة جديدة: النص القديم بتاع «آخر محاولة» مايفضلش معلّق من مرة فاتت.
    if (_lastAttempt.isNotEmpty) {
      setState(() => _lastAttempt = '');
      unawaited(widget.settings.saveActivationAttempt(''));
    }
    // المالك العام: مفيش مفتاح خالص — بس عنوان السيرفر واسم الجهاز.
    if (_target == LicenseTarget.owner) {
      if (_device.text.trim().isEmpty) {
        _fail(tr('أدخل اسم الجهاز/المكان'),
            attempt: _localAttempt(tr('اسم الجهاز فاضي')));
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
        setState(() => _busy = false);
        if (e is ApiException) {
          final status = e.status == 0 ? tr('مفيش اتصال') : '${e.status}';
          // «السيرفر رفض» و«مفيش اتصال» متناقضين — كل حالة ليها رسالة واحدة.
          final message = e.status == 0
              ? trf('تعذر الاتصال بالسيرفر: {error}', {'error': e.message})
              : '${tr('السيرفر رفض التفعيل')} ($status): ${e.message}';
          _fail(message, attempt: 'GET /api/license/status → $status: ${e.message}');
        } else {
          _fail(trf('حصل خطأ غير متوقع: {error}', {'error': e}),
              attempt: _localAttempt('$e'));
        }
      }
      return;
    }
    final keyError = LicenseKeyParser.validate(_key.text);
    if (keyError != null) {
      _fail(keyError, attempt: _localAttempt(tr('مفتاح الترخيص مرفوض محليًا')));
      return;
    }
    if (_device.text.trim().isEmpty) {
      _fail(tr('أدخل اسم الجهاز/المكان'),
          attempt: _localAttempt(tr('اسم الجهاز فاضي')));
      return;
    }
    final slug = _target == LicenseTarget.owner ? '' : (_selected?.slug ?? '');
    if (_target == LicenseTarget.pharmacy && slug.isEmpty) {
      _fail(tr('اختار الصيدلية الأول'),
          attempt: _localAttempt(tr('مفيش صيدلية مختارة')));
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
      final okAttempt = 'POST /api/license/activate → 200 OK · '
          '${tr('كود الصيدلية')}: ${lic.slug.isNotEmpty ? lic.slug : slug} · '
          '${tr('الجهاز مفعّل')}: ${lic.deviceActivated ? tr('نعم') : tr('لا')}';
      unawaited(widget.settings.saveActivationAttempt(okAttempt));
      setState(() => _lastAttempt = okAttempt);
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
      final status = e.status == 0 ? tr('مفيش اتصال') : '${e.status}';
      final attempt = 'POST /api/license/activate → $status: ${e.message}';
      setState(() {
        if (e.status == 404) {
          // كود الصيدلية غلط — نرجع لشاشة الاختيار ومفيش أي تفعيل بيتخزن.
          _selected = null;
          _target = LicenseTarget.pharmacy;
        }
        _lastAttempt = attempt;
      });
      unawaited(widget.settings.saveActivationAttempt(attempt));
      _fail(
        e.status == 404
            ? tr('كود الصيدلية غير صحيح — اختار الصيدلية من القائمة تاني.')
            : e.status == 0
                ? trf('تعذر الاتصال بالسيرفر: {error}', {'error': e.message})
                : '${tr('السيرفر رفض التفعيل')} ($status): ${e.message}',
        attempt: attempt,
      );
    } catch (e) {
      if (!mounted) return;
      final msg = trf('حصل خطأ غير متوقع: {error}', {'error': e});
      _fail(msg, attempt: _localAttempt('$e'));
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
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: PharmColors.primaryOf(context))),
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
                          color: PharmColors.mintOf(context),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.key_rounded, color: PharmColors.primaryOf(context), size: 20),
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
                    (!_reasonDismissed ? widget.reason : null) ??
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
                    // سطر واحد في الحالتين: Flutter بيرفض obscure على متعدد
                    // السطور، وتغيير عدد السطور بين الحالتين كان بيخلي الحقل
                    // يكبر/يتقص فبيبان فاضي على ويندوز. المفتاح الطويل بيتحرّك
                    // أفقيًا جوه السطر.
                    minLines: 1,
                    maxLines: 1,
                    obscureText: _obscureKey,
                    obscuringCharacter: '•',
                    // مفيش `fontFamily` خالص: خط «monospace» مش موجود على
                    // ويندوز، والبديل كان بيرسم فراغ — فالحقل يبان فاضي وهو
                    // مقنّع أو مكشوف. التباعد بالحروف بدل الخط.
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      letterSpacing: 1.2,
                    ),
                    decoration: InputDecoration(
                      hintText: 'PHARM2.xxxxxxxx.xxxxxxxx',
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? tr('إظهار') : tr('إخفاء'),
                        icon: Icon(_obscureKey ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                            color: PharmColors.mutedOf(context)),
                        onPressed: () => setState(() => _obscureKey = !_obscureKey),
                      ),
                    ),
                    onChanged: (_) {
                      _clearErrors();
                      setState(() {});
                    },
                  ),
                  if (parsed.isOfficial && (parsed.clientName ?? '').trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(Icons.check_circle_outline, size: 16, color: PharmColors.primaryOf(context)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(trf('المفتاح لصيدلية: {name}', {'name': parsed.clientName}),
                                style: TextStyle(color: PharmColors.primaryOf(context), fontSize: 12.5)),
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
                    onChanged: (_) => _clearErrors(),
                    inputFormatters: [
                      LengthLimitingTextInputFormatter(InputRules.deviceNameMax),
                    ],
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
                      onChanged: (_) => _clearErrors(),
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(hintText: ApiClient.defaultBaseUrl),
                    ),
                  ],
                  if (_error != null) ErrorBanner(_error!),
                  if (_lastAttempt.isNotEmpty && _target == LicenseTarget.pharmacy)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        trf('آخر محاولة: {text}', {'text': _lastAttempt}),
                        style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11),
                      ),
                    ),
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
                  if (_appVersion.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Center(
                        child: Text(
                          // الأرقام معزولة LTR جوه جملة عربية — تثبيت اتجاه السطر
                          // كله LTR كان بيعكس ترتيب كلمات الجملة.
                          trf('نسخة التطبيق: {v}', {'v': '\u2066$_appVersion\u2069'}),
                          style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 10.5),
                        ),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.fingerprint, size: 15, color: PharmColors.mutedOf(context)),
                      const SizedBox(width: 6),
                      Flexible(
                        // التسمية والقيمة منفصلين: النص المخلوط في سطر واحد
                        // كان بيتشوّه في RTL. القيمة لوحدها في اتجاه LTR.
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('معرّف التثبيت'),
                                style: TextStyle(
                                    color: PharmColors.mutedOf(context), fontSize: 10.5)),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                widget.settings.installId,
                                softWrap: true,
                                style: TextStyle(
                                    color: PharmColors.mutedOf(context),
                                    fontSize: 10.5,
                                    height: 1.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: TextButton.icon(
                onPressed: _showDiagnostics,
                icon: const Icon(Icons.bug_report_outlined, size: 17),
                label: Text(tr('تفاصيل التشخيص'), style: const TextStyle(fontSize: 12.5)),
              ),
            ),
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
                  color: PharmColors.mintOf(context),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.send_rounded, color: PharmColors.primaryOf(context), size: 18),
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
              setState(() => _telegramPending = true);
            },
            icon: Icon(_telegramPending ? Icons.check_circle_outline : Icons.link_rounded, size: 17),
            label: Text(
                _telegramPending
                    ? tr('متسجل — هيفتح لك بعد الدخول')
                    : tr('اربط تليجرام'),
                style: const TextStyle(fontSize: 12.5)),
          ),
          if (_telegramPending)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr('طلب الربط اتسجل على الجهاز. أول ما تسجّل الدخول هتفتح لك شاشة ربط تليجرام.'),
                style: TextStyle(fontSize: 11.5, color: PharmColors.primaryOf(context)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _targetSwitch() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PharmColors.mintSoftOf(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PharmColors.lineOf(context)),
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
          // كل تبويب بيعرض حالته هو: خطأ/محاولة/سبب التبويب التاني مايفضلوش
          // معلّقين، والشاشة ترجع لإرشاداتها.
          _error = null;
          _lastAttempt = '';
          _reasonDismissed = true;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: active
                ? [BoxShadow(color: PharmColors.primaryOf(context).withValues(alpha: 0.12), blurRadius: 8)]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: active ? PharmColors.primaryOf(context) : PharmColors.mutedOf(context)),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      color: active ? PharmColors.primaryOf(context) : PharmColors.mutedOf(context),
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
          color: PharmColors.mintOf(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: PharmColors.lineOf(context)),
        ),
        child: Row(
          children: [
            Icon(Icons.storefront_rounded, color: PharmColors.primaryOf(context), size: 20),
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
          inputFormatters: [LengthLimitingTextInputFormatter(InputRules.searchMax)],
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
              border: Border.all(color: PharmColors.lineOf(context)),
            ),
            child: Column(
              children: [
                for (final p in _results)
                  ListTile(
                    dense: true,
                    leading: Icon(Icons.local_pharmacy_outlined, color: PharmColors.primaryOf(context)),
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
            onPressed: () => setState(() {
              _manualSlug = !_manualSlug;
              // فتح الإدخال اليدوي: بيملا الكود المختار الحالي بدل ما يبدأ فاضي.
              if (_manualSlug && _manualSlugCtl.text.trim().isEmpty) {
                final slug = _selected?.slug ?? '';
                if (slug.isNotEmpty) _manualSlugCtl.text = slug;
              }
            }),
            child: Text(_manualSlug ? tr('إلغاء الإدخال اليدوي') : tr('إدخال كود الصيدلية يدويًا')),
          ),
        ),
        if (_manualSlug) ...[
          FieldLabel(tr('كود الصيدلية'), hint: 'slug'),
          TextField(
            controller: _manualSlugCtl,
            textDirection: TextDirection.ltr,
            inputFormatters: [LengthLimitingTextInputFormatter(InputRules.slugMax)],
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

/// «تفاصيل التشخيص»: كل اللي التطبيق شايفه وقت التفعيل، وفحص اتصال مباشر
/// بالسيرفر. الهدف: أي فشل يبقى له سبب مقروء (محلي ولا رد سيرفر) بدل ما
/// المستخدم يقول «مش شغالة» من غير تفاصيل.
class _DiagnosticsDialog extends StatefulWidget {
  const _DiagnosticsDialog({
    required this.serverUrl,
    required this.slug,
    required this.deviceName,
    required this.installId,
    required this.keyLength,
    required this.appVersion,
    required this.hasLicense,
    required this.hasSession,
    required this.lastAttempt,
  });

  final String serverUrl;
  final String slug;
  final String deviceName;
  final String installId;
  final int keyLength;
  final String appVersion;
  final bool hasLicense;
  final bool hasSession;
  final String lastAttempt;

  @override
  State<_DiagnosticsDialog> createState() => _DiagnosticsDialogState();
}

class _DiagnosticsDialogState extends State<_DiagnosticsDialog> {
  bool _busy = false;
  String? _probe;

  String _yn(bool v) => v ? tr('نعم') : tr('لا');
  String _orEmpty(String v) => v.isEmpty ? tr('مش محدد') : v;

  Map<String, String> get _rows => {
        tr('عنوان الخادم'): _orEmpty(widget.serverUrl),
        tr('كود الصيدلية'): _orEmpty(widget.slug),
        tr('اسم الجهاز/المكان'): _orEmpty(widget.deviceName),
        tr('معرّف التثبيت'): _orEmpty(widget.installId),
        tr('نسخة التطبيق'): widget.appVersion.isEmpty ? tr('مش معروف') : widget.appVersion,
        tr('مفتاح الترخيص في الخانة'): widget.keyLength == 0
            ? tr('مش محدد')
            : trf('موجود (طول {n})', {'n': '${widget.keyLength}'}),
        tr('ترخيص محفوظ على الجهاز'): _yn(widget.hasLicense),
        tr('جلسة محفوظة'): _yn(widget.hasSession),
        tr('آخر محاولة'): widget.lastAttempt.isEmpty ? tr('مفيش محاولة لسه') : widget.lastAttempt,
      };

  Future<void> _probeConnection() async {
    setState(() {
      _busy = true;
      _probe = null;
    });
    final api = ApiClient(
      baseUrl: widget.serverUrl,
      deviceId: widget.installId,
      tenantSlug: widget.slug,
    );
    try {
      final lic = await api.licenseStatus();
      if (!mounted) return;
      setState(() => _probe = 'GET /api/license/status → 200 · '
          '${tr('الجهاز مفعّل')}: ${_yn(lic.deviceActivated)} · '
          // «سليم» بمعنى «سليم ومفعّل» — الترخيص السليم على جهاز مش مفعّل
          // كان بيطلع «سليم: نعم» وده اللي لخبط حسن.
          '${tr('الترخيص سليم')}: ${_yn(lic.valid && lic.deviceActivated)} · '
          // «محتاج تفعيل» بتتحسب من حالة الجهاز نفسه مش من علم السيرفر،
          // عشان مايطلعش «محتاج تفعيل: لا» على جهاز مش مفعّل.
          '${tr('محتاج تفعيل')}: ${_yn(!lic.deviceActivated)}');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _probe =
          'GET /api/license/status → ${e.status == 0 ? tr('مفيش اتصال') : e.status}: ${e.message}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _probe = 'GET /api/license/status → $e');
    } finally {
      api.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    final text = <String>[
      for (final e in _rows.entries) '${e.key}: ${e.value}',
      if (_probe != null) '${tr('نتيجة الفحص')}: $_probe',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(tr('اتنسخت التفاصيل'))));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return AlertDialog(
      title: Text(tr('تفاصيل التشخيص')),
      content: SizedBox(
        width: 430,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final e in rows.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.key,
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: PharmColors.mutedOf(context))),
                      SelectableText(e.value,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ),
              if (_probe != null) ...[
                const SizedBox(height: 4),
                Text(tr('نتيجة الفحص'),
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: PharmColors.mutedOf(context))),
                SelectableText(_probe!,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 12.5)),
              ],
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _probeConnection,
                icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                label: Text(_busy ? tr('بيتم الفحص…') : tr('افحص الاتصال بالسيرفر'),
                    style: const TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('إغلاق'))),
        FilledButton.icon(
          onPressed: _copy,
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: Text(tr('انسخ')),
        ),
      ],
    );
  }
}
