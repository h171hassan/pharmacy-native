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


  @override
  void initState() {
    super.initState();
    // مفيش سؤال دوري: السيرفر بيعلن التحديث في هيدرز أي رد، وبنسمع عليه هنا.
    // رقم نسختنا الحالي — بيتبعت في كل طلب وبيتحسب عليه «إجباري».
    // رقم النسخة الحقيقي من الحزمة المثبتة (buildNumber من الـCI).
    UpdateService.ensureCurrentCode(force: true).then((_) {
      if (mounted) setState(() {});
    });
    UpdateService.latest.addListener(_onLatest);
    _onLatest();
    // فحص مرة واحدة عند الفتح كخطة بديلة لو السيرفر مش بيبعت الهيدرز.
    _checkOnce();
  }

  Future<void> _checkOnce() async {
    await UpdateService.ensureCurrentCode();
    if (UpdateService.latest.value != null) return;
    final info = await _service.check();
    if (!mounted || info == null) return;
    setState(() => _info = info);
  }

  void _onLatest() {
    final announced = UpdateService.latest.value;
    if (!mounted) return;
    if (announced == null) return;
    // مش بنعرض حاجة إلا لو رقم السيرفر أكبر من نسختنا فعلاً.
    if (!UpdateService.shouldAnnounce(announced.build, UpdateService.currentCode)) return;
    setState(() => _info = announced);
  }

  @override
  void dispose() {
    UpdateService.latest.removeListener(_onLatest);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _download() async {
    final info = _info;
    if (info == null) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    // التنزيل بقى في المتصفح: تقدم حقيقي، ورسالة فشل من المتصفح نفسه.
    final message = await _service.download(info);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notice = message;
    });
    if (message.contains(tr('اتفتح لينك التنزيل'))) await _service.dismiss(info);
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
    // آخر تحديث؟ مفيش شريط خالص — ولا حتى بعد إعلان قديم متخزن.
    if (!UpdateService.shouldAnnounce(info.build, UpdateService.currentCode)) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: PharmColors.primaryOf(context).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: PharmColors.primaryOf(context).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.system_update_alt_rounded, size: 18, color: PharmColors.primaryOf(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${tr('تحديث جديد متاح')} ${info.label}',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PharmColors.primaryOf(context)),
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
              child: Text(_notice!, style: TextStyle(fontSize: 11.5, color: PharmColors.warnOf(context))),
            ),
          Row(
            children: [
              FilledButton(
                onPressed: _busy ? null : _download,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                child: Text(
                  _busy ? tr('بيفتح المتصفح…') : tr('تنزيل التحديث'),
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
