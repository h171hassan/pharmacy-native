import 'dart:async';

import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../data/update_service.dart';

/// شريط «يتوفر تحديث جديد» — بيظهر مرة واحدة لكل إصدار، وبيختفي بعد
/// التنزيل أو «لاحقًا».
class UpdateBar extends StatefulWidget {
  const UpdateBar({super.key, this.service});

  final UpdateService? service;

  @override
  State<UpdateBar> createState() => _UpdateBarState();
}

class _UpdateBarState extends State<UpdateBar> {
  late final UpdateService _service = widget.service ?? UpdateService();
  UpdateInfo? _info;
  bool _busy = false;
  String? _notice;
  Timer? _timer;

  /// الفحص مش كل ثانية — أول ما التطبيق يفتح وكل ٦ ساعات.
  static const _every = Duration(hours: 6);

  @override
  void initState() {
    super.initState();
    _check();
    _timer = Timer.periodic(_every, (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    // لو مفيش نت أو الطلب فشل، check بترجّع null — مفيش شريط ومفيش رسالة خطأ.
    final info = await _service.check();
    if (!mounted) return;
    setState(() => _info = info);
  }

  Future<void> _download() async {
    final info = _info;
    if (info == null) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    // أندرويد: لازم إذن «تثبيت تطبيقات غير معروفة» قبل ما المثبّت يفتح.
    if (!await AppUpdater.canInstall()) {
      await AppUpdater.openSettings();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _notice = tr('فعّل «تثبيت تطبيقات غير معروفة» للتطبيق ده، وبعدين اضغط تنزيل تاني');
      });
      return;
    }
    final message = await _service.download(info);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = message;
    });
    if (message.contains(tr('بيتنزل'))) await _service.dismiss(info);
  }

  Future<void> _later() async {
    final info = _info;
    if (info != null) await _service.dismiss(info);
    if (!mounted) return;
    setState(() => _info = null);
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    if (info == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: PharmColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PharmColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.system_update_alt_rounded, size: 18, color: PharmColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${tr('نسخة جديدة')} ${info.label} ${tr('متاحة')}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PharmColors.primary),
                ),
              ),
            ],
          ),
          if (info.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(info.notes, style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
            ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(_notice!, style: const TextStyle(fontSize: 11.5, color: PharmColors.warn)),
            ),
          Row(
            children: [
              FilledButton(
                onPressed: _busy ? null : _download,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                child: Text(
                  _busy
                      ? tr('بيتنزل…')
                      : (AppUpdater.isWindows ? tr('تنزيل') : tr('تنزيل التحديث')),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(width: 8),
              if (!info.mandatory)
                TextButton(
                  onPressed: _busy ? null : _later,
                  child: Text(tr('لاحقًا'), style: const TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
