import 'package:flutter/material.dart';
import '../app/i18n.dart';

import '../app/theme.dart';
import '../data/api_client.dart';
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
  });

  final LicenseStatus? license;
  final Future<void> Function({required String email, required String password, required String pin}) onLogin;
  final String? offlineNote;

  /// آخر بريد دخل بيه — بيتحط جاهز في الخانة.
  final String initialEmail;

  /// الجلسة كانت موجودة وانتهت (مش أول تشغيل).
  final bool sessionExpired;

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

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_email.text.trim().isEmpty) {
      setState(() => _error = tr('أدخل البريد'));
      return;
    }
    if (_usePin ? _pin.text.trim().isEmpty : _password.text.isEmpty) {
      setState(() => _error = _usePin ? tr('أدخل الـPIN') : tr('أدخل كلمة المرور'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onLogin(
        email: _email.text,
        password: _usePin ? '' : _password.text,
        pin: _usePin ? _pin.text : '',
      );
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
              style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700, color: PharmColors.primaryDark),
            ),
            const SizedBox(height: 4),
            Text(tr('دخول فريق الصيدلية'),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 13.5)),
            if (lic != null)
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
                      color: PharmColors.primaryDark,
                    ),
                    if (lic.expiresAt.isNotEmpty)
                      InfoPill(
                        text: lic.expiryLabel,
                        icon: Icons.event_available_outlined,
                        color: PharmColors.warn,
                      ),
                  ],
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
                      const Icon(Icons.wifi_off_rounded, size: 18, color: PharmColors.warn),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(widget.offlineNote!,
                            style: const TextStyle(color: PharmColors.warn, fontSize: 12.5)),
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
                  FieldLabel(tr('البريد')),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    autofillHints: const [AutofillHints.username],
                    decoration: const InputDecoration(hintText: 'name@pharmacy.com'),
                  ),
                  const SizedBox(height: 14),
                  if (!_usePin) ...[
                    FieldLabel(tr('كلمة المرور')),
                    TextField(
                      controller: _password,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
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
                      decoration: const InputDecoration(hintText: '••••'),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  if (_error != null) ErrorBanner(_error!),
                  const SizedBox(height: 18),
                  PrimaryButton(
                    label: tr('تسجيل الدخول'),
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
                ],
              ),
            ),
            SizedBox(height: 16),
            Text(trf('الجهاز مفعّل · {name}', {'name': lic?.clientName ?? ''}),
                style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
