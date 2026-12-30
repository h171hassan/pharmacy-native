import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../app/i18n.dart';

import '../app/theme.dart';
import '../data/api_client.dart';
import '../data/input_rules.dart';
import '../data/models.dart';
import '../widgets/common.dart';

/// شاشة الدخول — نفس بيانات دخول النظام (بريد + كلمة مرور، أو PIN سريع).
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.license,
    required this.onLogin,
    required this.offlineNote,
    this.initialEmail = '',
    this.sessionExpired = false,
    this.onOwnerLogin,
    this.initialOwnerMode = false,
    this.initialServerUrl = '',
    this.onChangePharmacy,
    this.ownerPending = false,
  });

  final LicenseStatus? license;
  final Future<void> Function({required String email, required String password, required String pin}) onLogin;
  final String? offlineNote;

  /// آخر بريد دخل بيه — بيتحط جاهز في الخانة.
  final String initialEmail;

  /// الجلسة كانت موجودة وانتهت (مش أول تشغيل).
  final bool sessionExpired;

  /// دخول المالك العام: عنوان السيرفر + بريد + كلمة مرور، من غير تفعيل جهاز
  /// ومن غير حساب مربوط بصيدلية. بعد الخروج بترجع صفحة دخول صيدلية عادية.
  final Future<void> Function({
    required String serverUrl,
    required String email,
    required String password,
    required String pin,
  })? onOwnerLogin;

  final bool initialOwnerMode;

  /// عنوان السيرفر المحفوظ على الجهاز — بيتحط جاهز في خانة دخول المالك.
  /// (كانت بتبدأ بالعنوان الافتراضي دايمًا، فالعنوان المحفوظ يبان إنه رجع لوحده.)
  final String initialServerUrl;

  /// الرجوع لاختيار صيدلية تانية — من غير ما المستخدم يفضل محبوس على شاشة
  /// الدخول (وضع المالك مثلًا).
  final VoidCallback? onChangePharmacy;

  /// وضع المالك قبل أي تسجيل دخول: مفيش تفعيل ولا شارة «مفعّل».
  final bool ownerPending;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  final _pin = TextEditingController();

  bool _busy = false;
  bool _usePin = false;
  bool _obscure = true;
  String? _error;
  late bool _ownerMode = widget.initialOwnerMode;

  /// نسخة التطبيق — باينة في شاشة الدخول كمان، مش في التفعيل والتشخيص بس.
  String _appVersion = '';
  late final _server = TextEditingController(
      text: widget.initialServerUrl.trim().isEmpty ? _defaultServer : widget.initialServerUrl.trim());

  /// عنوان السيرفر الرسمي من مكان واحد (AppConfig) — مفيش عنوان مكتوب هنا.
  String get _defaultServer => ApiClient.defaultBaseUrl;

  @override
  void initState() {
    super.initState();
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
    _server.dispose();
    _email.dispose();
    _password.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    // تحقق محلي قبل أي طلب: البريد شكله صح، والـPIN ٤-٨ أرقام.
    final emailError = InputRules.emailError(_email.text);
    if (emailError != null) {
      setState(() => _error = emailError);
      return;
    }
    if (_usePin) {
      final pinError = InputRules.pinError(_pin.text);
      if (pinError != null) {
        setState(() => _error = pinError);
        return;
      }
    } else if (_password.text.isEmpty) {
      setState(() => _error = tr('أدخل كلمة المرور'));
      return;
    }
    if (_ownerMode) {
      // خانة فاضية = العنوان الافتراضي، وبنملأها عشان المعروض = المبعوت.
      if (_server.text.trim().isEmpty) _server.text = _defaultServer;
      final urlError = InputRules.serverUrlError(_server.text);
      if (urlError != null) {
        setState(() => _error = urlError);
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_ownerMode) {
        final ownerLogin = widget.onOwnerLogin;
        if (ownerLogin == null) {
          setState(() => _error = tr('دخول المالك مش متاح في النسخة دي.'));
          return;
        }
        await ownerLogin(
          serverUrl: _server.text.trim(),
          email: _email.text.trim(),
          // في وضع PIN الخانة الظاهرة هي PIN: بنبعت PIN ومفيش كلمة مرور خالص،
          // بدل ما نبعت كلمة مرور فاضية والـPIN يتجاهل.
          password: _usePin ? '' : _password.text,
          pin: _usePin ? _pin.text.trim() : '',
        );
      } else {
        await widget.onLogin(
          email: _email.text,
          password: _usePin ? '' : _password.text,
          pin: _usePin ? _pin.text : '',
        );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = trf('حصل خطأ غير متوقع: {error}', {'error': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lic = widget.license;
    return Scaffold(
      body: AuthBackground(
        child: Column(
          children: [
            const BrandMark(size: 72),
            const SizedBox(height: 14),
            Text(
              lic?.clientName.isNotEmpty == true ? lic!.clientName : tr('نظام الصيدلية'),
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w700, color: PharmColors.primaryOf(context)),
            ),
            const SizedBox(height: 4),
            Text(_ownerMode ? tr('دخول المالك العام') : tr('دخول فريق الصيدلية'),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 13.5)),
            if (lic != null && !_ownerMode)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    InfoPill(text: lic.statusLabel, icon: Icons.verified_rounded),
                    InfoPill(
                      text: trf('خطة: {plan}', {'plan': lic.planLabel}),
                      icon: Icons.workspace_premium_outlined,
                      color: PharmColors.primaryOf(context),
                    ),
                    if (lic.expiresAt.isNotEmpty)
                      InfoPill(
                        text: lic.expiryLabel,
                        icon: Icons.event_available_outlined,
                        color: PharmColors.warnOf(context),
                      ),
                  ],
                ),
              ),
            // وضع المالك قبل الدخول: مفيش شارة «مفعّل» — الجهاز مش متفعل.
            if (_ownerMode && widget.ownerPending)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: InfoPill(
                  text: tr('وضع مالك — لسه ما سجلتش دخول'),
                  icon: Icons.admin_panel_settings_outlined,
                  color: PharmColors.warnOf(context),
                ),
              ),
            if (widget.offlineNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF6E5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFF0D9A8)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.wifi_off_rounded, size: 18, color: PharmColors.warnOf(context)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(widget.offlineNote!,
                            style: TextStyle(color: PharmColors.warnOf(context), fontSize: 12.5)),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_ownerMode) ...[
                    FieldLabel(tr('عنوان السيرفر')),
                    TextField(
                      controller: _server,
                      keyboardType: TextInputType.url,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(hintText: 'https://…'),
                    ),
                    const SizedBox(height: 14),
                  ],
                  FieldLabel(tr('البريد')),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [LengthLimitingTextInputFormatter(InputRules.emailMax)],
                    autofillHints: const [AutofillHints.username],
                    // خطأ المحاولة السابقة بيتشال أول ما المستخدم يعدّل النص.
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: const InputDecoration(hintText: 'name@pharmacy.com'),
                  ),
                  const SizedBox(height: 14),
                  if (!_usePin) ...[
                    FieldLabel(tr('كلمة المرور')),
                    TextField(
                      controller: _password,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      // خطأ المحاولة السابقة بيتشال أول ما المستخدم يعدّل النص.
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      decoration: InputDecoration(
                        hintText: '••••••••',
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                              color: PharmColors.mutedOf(context)),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ] else ...[
                    FieldLabel(tr('PIN السريع'), hint: tr('4-8 أرقام')),
                    TextField(
                      controller: _pin,
                      keyboardType: TextInputType.number,
                      obscureText: true,
                      maxLength: 8,
                      // شريط الخطأ القصير كان بيفضل ظاهر بعد ما المستخدم يصحّح
                      // الـPIN — بيتشال دلوقتي مع أول تعديل زي خانة البريد.
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(8),
                      ],
                      decoration: const InputDecoration(hintText: '••••', counterText: ''),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  if (_error != null) ErrorBanner(_error!),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: _ownerMode ? tr('دخول المالك') : tr('تسجيل الدخول'),
                    icon: Icons.login_rounded,
                    busy: _busy,
                    onPressed: _submit,
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => setState(() {
                      _usePin = !_usePin;
                      _error = null;
                    }),
                    child: Text(_usePin ? tr('الدخول بكلمة المرور بدل الـPIN') : tr('الدخول بـPIN سريع')),
                  ),
                  // زرار صغير يحوّل الصفحة لدخول المالك — ومن غير تفعيل جهاز.
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _ownerMode = !_ownerMode;
                              _usePin = false;
                              _error = null;
                            }),
                    icon: Icon(_ownerMode ? Icons.local_pharmacy_outlined : Icons.admin_panel_settings_outlined,
                        size: 18),
                    label: Text(_ownerMode ? tr('رجوع لدخول الصيدلية') : tr('دخول المالك')),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            // المخرج موجود في وضع المالك كمان — من غيره المستخدم بيتحبس على
            // شاشة دخول المالك (نفس الفخ اللي اتصلح قبل كده).
            if (widget.onChangePharmacy != null)
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        // تغيير الصيدلية بيمسح ترخيص الجهاز — لازم تأكيد.
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(tr('تغيير الصيدلية؟')),
                            content: Text(tr(
                                'هيتم مسح ترخيص الصيدلية المحفوظ على الجهاز، وهترجع لشاشة اختيار الصيدلية والتفعيل من جديد.')),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: Text(tr('رجوع'))),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(tr('تغيير الصيدلية'))),
                            ],
                          ),
                        );
                        if (ok == true) widget.onChangePharmacy?.call();
                      },
                icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                label: Text(tr('تغيير الصيدلية')),
              ),
            const SizedBox(height: 16),
            if (_appVersion.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  // الأرقام معزولة LTR جوه جملة عربية — تثبيت اتجاه السطر
                  // كله LTR كان بيعكس ترتيب كلمات الجملة على ويندوز/أندرويد.
                  trf('نسخة التطبيق: {v}', {'v': '\u2066$_appVersion\u2069'}),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 10.5),
                ),
              ),
            Text(
                _ownerMode
                    ? tr('دخول المالك العام — من غير تفعيل جهاز')
                    // «مفعّل» بتتقال لما الجهاز فعلًا مفعّل — مش على طول.
                    : (lic?.deviceActivated == true
                        ? trf('الجهاز مفعّل · {name}', {'name': lic?.clientName ?? ''})
                        : tr('الجهاز لسه مش مفعّل')),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
