import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/account_repository.dart';
import '../../data/api_client.dart';
import '../../data/models.dart';
import '../../widgets/common.dart';

class MyAccountScreen extends StatefulWidget {
  const MyAccountScreen({
    super.key,
    this.repository,
    this.initialUser,
    this.onProfileUpdated,
    this.pickImageBytes,
  });

  final AccountRepository? repository;
  final SessionUser? initialUser;
  final ValueChanged<AccountProfile>? onProfileUpdated;
  final Future<Uint8List?> Function()? pickImageBytes;

  @override
  State<MyAccountScreen> createState() => _MyAccountScreenState();
}

class _MyAccountScreenState extends State<MyAccountScreen> {
  AccountProfile? _profile;
  bool _loading = true;
  bool _saving = false;
  bool _changingPassword = false;
  bool _waitingForApi = false;
  bool _obscureCurrent = true;
  bool _obscureNew = true;
  String? _error;
  String? _notice;
  String? _passwordError;
  String? _avatarDraft;

  final _profileFormKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _currentPasswordForEmail = TextEditingController();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  AccountRepository? get _repo => widget.repository;
  bool get _emailChanged =>
      _email.text.trim().toLowerCase() !=
      (_profile?.email ?? '').trim().toLowerCase();
  String? get _avatar => _avatarDraft ?? _profile?.avatar;
  Uint8List? get _avatarBytes => AccountProfile(
    id: _profile?.id ?? 0,
    name: _profile?.name ?? '',
    email: _profile?.email ?? '',
    phone: _profile?.phone ?? '',
    role: _profile?.role ?? '',
    tenantId: _profile?.tenantId,
    isSuper: _profile?.isSuper ?? false,
    avatar: _avatar ?? '',
  ).avatarBytes;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialUser;
    if (initial != null) _setProfile(AccountProfile.fromSessionUser(initial));
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _currentPasswordForEmail.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _setProfile(AccountProfile profile) {
    _profile = profile;
    _name.text = profile.name;
    _phone.text = profile.phone;
    _email.text = profile.email;
  }

  Future<void> _load() async {
    final repo = _repo;
    if (repo == null) {
      if (mounted)
        setState(() {
          _loading = false;
          _waitingForApi = true;
        });
      return;
    }
    try {
      final profile = await repo.fetchCurrent();
      if (!mounted) return;
      setState(() {
        _setProfile(profile);
        _loading = false;
        _waitingForApi = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _waitingForApi =
            e.status == 404 || e.status == 501 || e.code == 'profile_not_ready';
        _error = _waitingForApi ? null : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr('تعذر تحميل بيانات الحساب. حاول مرة أخرى.');
      });
    }
  }

  Future<void> _pickAvatar() async {
    try {
      Uint8List? bytes;
      if (widget.pickImageBytes != null) {
        bytes = await widget.pickImageBytes!();
      } else {
        final files = await FilePicker.pickFiles(type: FileType.image);
        if (files.isEmpty) return;
        bytes = await files.first.readAsBytes();
      }
      if (bytes == null) {
        setState(
          () => _error = tr('مش قادر أقرأ الصورة المختارة. جرّب صورة ثانية.'),
        );
        return;
      }
      final dataUri = ProfileAvatarProcessor.toDataUri(bytes);
      if (!mounted) return;
      setState(() {
        _avatarDraft = dataUri;
        _error = null;
        _notice = tr('الصورة جاهزة للحفظ.');
      });
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted)
        setState(() => _error = tr('تعذر اختيار الصورة. حاول مرة أخرى.'));
    }
  }

  Future<void> _saveProfile() async {
    if (_profileFormKey.currentState?.validate() != true || _profile == null)
      return;
    if (_emailChanged && _currentPasswordForEmail.text.isEmpty) {
      setState(
        () => _error = tr(
          'اكتب كلمة المرور الحالية لتأكيد تغيير البريد الإلكتروني.',
        ),
      );
      return;
    }
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final email = _email.text.trim();
    final profile = _profile!;
    final hasTextChanges =
        name != profile.name ||
        phone != profile.phone ||
        email != profile.email;
    if (!hasTextChanges && _avatarDraft == null) {
      setState(() => _notice = tr('مفيش تغييرات جديدة للحفظ.'));
      return;
    }
    final repo = _repo;
    if (repo == null) {
      setState(() => _waitingForApi = true);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _notice = null;
    });
    try {
      final sentAvatar = _avatarDraft;
      final updated = await repo.updateProfile(
        name: name == profile.name ? null : name,
        phone: phone == profile.phone ? null : phone,
        email: email == profile.email ? null : email,
        currentPassword: _emailChanged ? _currentPasswordForEmail.text : null,
        avatar: sentAvatar,
      );
      if (!mounted) return;
      // لو السيرفر رد من غير الصورة (بيحصل لو الحقل اتقص أو اتجاهل)، بنحتفظ
      // بالصورة اللي المستخدم اختارها محليًا بدل ما تختفي من الواجهة.
      final saved = sentAvatar != null && updated.avatar.isEmpty
          ? AccountProfile(
              id: updated.id,
              name: updated.name,
              email: updated.email,
              phone: updated.phone,
              role: updated.role,
              tenantId: updated.tenantId,
              isSuper: updated.isSuper,
              avatar: sentAvatar,
            )
          : updated;
      setState(() {
        _setProfile(saved);
        _avatarDraft = null;
        _currentPasswordForEmail.clear();
        _saving = false;
        _waitingForApi = false;
        _notice = tr('تم حفظ بيانات حسابك.');
      });
      widget.onProfileUpdated?.call(saved);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _waitingForApi =
            e.status == 404 || e.status == 501 || e.code == 'profile_not_ready';
        _error = _waitingForApi ? null : e.message;
        _notice = _waitingForApi
            ? tr('حفظ البيانات هيتاح بعد تحديث واجهة الحساب على السيرفر.')
            : null;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = tr('تعذر حفظ البيانات. حاول مرة أخرى.');
        });
    }
  }

  Future<void> _changePassword() async {
    setState(() {
      _passwordError = null;
      _notice = null;
    });
    if (_currentPassword.text.isEmpty) {
      setState(() => _passwordError = tr('اكتب كلمة المرور الحالية.'));
      return;
    }
    if (_newPassword.text.length < 10) {
      setState(
        () => _passwordError = tr(
          'كلمة المرور الجديدة لازم تكون 10 أحرف على الأقل.',
        ),
      );
      return;
    }
    if (_newPassword.text != _confirmPassword.text) {
      setState(() => _passwordError = tr('تأكيد كلمة المرور مش مطابق.'));
      return;
    }
    final repo = _repo;
    if (repo == null) {
      setState(() => _waitingForApi = true);
      return;
    }
    setState(() => _changingPassword = true);
    try {
      await repo.changePassword(
        current: _currentPassword.text,
        next: _newPassword.text,
      );
      if (!mounted) return;
      setState(() {
        _changingPassword = false;
        _currentPassword.clear();
        _newPassword.clear();
        _confirmPassword.clear();
        _notice = tr('تم تغيير كلمة المرور.');
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _changingPassword = false;
        _waitingForApi = e.status == 404 || e.status == 501;
        _passwordError = _waitingForApi ? null : e.message;
        if (_waitingForApi)
          _notice = tr(
            'تغيير كلمة المرور هيتاح بعد تحديث واجهة الحساب على السيرفر.',
          );
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _changingPassword = false;
          _passwordError = tr('تعذر تغيير كلمة المرور. حاول مرة أخرى.');
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: I18n.direction,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('حسابي')),
          actions: [
            IconButton(
              tooltip: tr('تحديث'),
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading && _profile == null
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 1000;
                  final profileCard = _profileCard(context);
                  final passwordCard = _passwordCard(context);
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1250),
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (_waitingForApi) _waitingBanner(context),
                          if (_error != null) ErrorBanner(_error!),
                          if (_notice != null) _noticeBanner(context, _notice!),
                          if (wide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: profileCard),
                                const SizedBox(width: 16),
                                Expanded(child: passwordCard),
                              ],
                            )
                          else ...[
                            profileCard,
                            const SizedBox(height: 14),
                            passwordCard,
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _waitingBanner(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PharmColors.mintSoftOf(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_sync_outlined, color: PharmColors.primaryOf(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr(
                'واجهة حفظ الحساب لسه تحت الإعداد على السيرفر. بياناتك الحالية ظاهرة، والتغييرات هتتحفظ لما الـAPI يجهز.',
              ),
              style: TextStyle(
                fontSize: 12.5,
                color: PharmColors.inkOf(context),
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _noticeBanner(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PharmColors.mintSoftOf(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            color: PharmColors.primaryOf(context),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: PharmColors.inkOf(context),
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _profileCard(BuildContext context) {
    final profile = _profile;
    final bytes = _avatarBytes;
    return PharmCard(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _profileFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('البيانات الشخصية'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Center(
              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 42,
                        backgroundColor: PharmColors.mint,
                        backgroundImage: bytes == null
                            ? null
                            : MemoryImage(bytes),
                        child: bytes == null
                            ? Text(
                                profile?.initials ?? '?',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: PharmColors.primaryOf(context),
                                ),
                              )
                            : null,
                      ),
                      Material(
                        color: PharmColors.primaryOf(context),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _saving ? null : _pickAvatar,
                          child: const Padding(
                            padding: EdgeInsets.all(7),
                            child: Icon(
                              Icons.photo_camera_outlined,
                              color: Colors.white,
                              size: 17,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: _saving ? null : _pickAvatar,
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(tr('تغيير الصورة')),
                  ),
                  Text(
                    tr('صورة مربعة حتى 256×256'),
                    style: TextStyle(
                      color: PharmColors.mutedOf(context),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: tr('الاسم'),
                prefixIcon: const Icon(Icons.person_outline_rounded),
              ),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? tr('اكتب الاسم.') : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: tr('رقم الموبايل'),
                prefixIcon: const Icon(Icons.phone_outlined),
              ),
              validator: (value) {
                final valueText = (value ?? '').trim();
                if (valueText.isEmpty) return null;
                final compact = valueText.replaceAll(RegExp(r'[\s()-]'), '');
                if (!RegExp(r'^\+?[0-9]{7,15}$').hasMatch(compact))
                  return tr('اكتب رقم موبايل صحيح.');
                return null;
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _email,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.emailAddress,
              textInputAction: _emailChanged
                  ? TextInputAction.next
                  : TextInputAction.done,
              decoration: InputDecoration(
                labelText: tr('البريد الإلكتروني'),
                prefixIcon: const Icon(Icons.alternate_email_rounded),
              ),
              validator: (value) {
                final valueText = (value ?? '').trim();
                if (valueText.isEmpty ||
                    !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                        .hasMatch(valueText)) {
                  return tr('اكتب بريدًا إلكترونيًا صحيحًا.');
                }
                return null;
              },
            ),
            if (_emailChanged) ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: _currentPasswordForEmail,
                obscureText: _obscureCurrent,
                decoration: InputDecoration(
                  labelText: tr('كلمة المرور الحالية لتغيير البريد'),
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscureCurrent = !_obscureCurrent),
                    icon: Icon(
                      _obscureCurrent
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _saveProfile,
                icon: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? tr('جارٍ الحفظ…') : tr('حفظ البيانات')),
              ),
            ),
            if (profile != null) ...[
              const SizedBox(height: 10),
              Text(
                profile.isSuper
                    ? tr('حساب مالك المنصة')
                    : trf('الدور: {role}', {'role': _roleLabel(profile.role)}),
                style: TextStyle(
                  color: PharmColors.mutedOf(context),
                  fontSize: 11.5,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _roleLabel(String role) => switch (role) {
    'owner' => tr('مالك الصيدلية'),
    'manager' => tr('مدير'),
    'pharmacist' => tr('صيدلي'),
    'cashier' => tr('كاشير'),
    _ => role.isEmpty ? tr('مستخدم') : role,
  };

  Widget _passwordCard(BuildContext context) => PharmCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('تغيير كلمة المرور'),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          tr(
            'استخدم كلمة المرور الحالية، واختار واحدة جديدة لا تقل عن 10 أحرف.',
          ),
          style: TextStyle(
            color: PharmColors.mutedOf(context),
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _currentPassword,
          obscureText: _obscureCurrent,
          decoration: InputDecoration(
            labelText: tr('كلمة المرور الحالية'),
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscureCurrent = !_obscureCurrent),
              icon: Icon(
                _obscureCurrent
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _newPassword,
          obscureText: _obscureNew,
          decoration: InputDecoration(
            labelText: tr('كلمة المرور الجديدة'),
            prefixIcon: const Icon(Icons.lock_reset_rounded),
            suffixIcon: IconButton(
              onPressed: () => setState(() => _obscureNew = !_obscureNew),
              icon: Icon(
                _obscureNew
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _confirmPassword,
          obscureText: _obscureNew,
          decoration: InputDecoration(
            labelText: tr('تأكيد كلمة المرور الجديدة'),
            prefixIcon: const Icon(Icons.verified_user_outlined),
          ),
        ),
        if (_passwordError != null) ...[
          const SizedBox(height: 8),
          Text(
            _passwordError!,
            style: TextStyle(color: PharmColors.dangerOf(context), fontSize: 12),
          ),
        ],
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _changingPassword ? null : _changePassword,
            icon: _changingPassword
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.key_rounded),
            label: Text(
              _changingPassword
                  ? tr('جارٍ تغيير كلمة المرور…')
                  : tr('تغيير كلمة المرور'),
            ),
          ),
        ),
      ],
    ),
  );
}
