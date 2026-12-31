import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../data/update_service.dart';

/// شاشة التحديث الإجباري: بتقفل التطبيق لحد ما المستخدم ينزّل الإصدار الجديد.
///
/// التطبيق القديم بيشتغل بسلوك قديم، فلازم يمنع الاستخدام قبل التحديث. مفيش
/// زر رجوع ومفيش تخطي — بس «نزّل التحديث» و«جرّب تاني» (لو النت رجع).
class ForceUpdateScreen extends StatefulWidget {
  const ForceUpdateScreen({
    super.key,
    required this.info,
    required this.onRetry,
    this.currentLabel = '',
    this.downloader,
  });

  final UpdateInfo info;

  /// إعادة فحص الإصدار — لو المستخدم حدّث وبرجع، أو النت رجع.
  final Future<void> Function() onRetry;

  /// نسخة الجهاز الحالية للعرض.
  final String currentLabel;

  /// قابل للحقن في الاختبارات (بدل فتح المتصفح).
  final Future<String> Function(UpdateInfo info)? downloader;

  @override
  State<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends State<ForceUpdateScreen> {
  bool _busy = false;
  String? _note;

  Future<void> _download() async {
    setState(() => _busy = true);
    final runner = widget.downloader ?? UpdateService().download;
    final message = await runner(widget.info);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = message;
    });
  }

  Future<void> _retry() async {
    setState(() => _busy = true);
    await widget.onRetry();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      // مفيش رجوع: التطبيق مقفول لحد التحديث.
      canPop: false,
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.system_update_alt, size: 64, color: PharmColors.primaryOf(context)),
                    const SizedBox(height: 16),
                    Text(
                      tr('لازم تحديث التطبيق'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr('النسخة اللي على الجهاز قديمة — لازم تحدّث قبل ما تكمل الشغل عشان ما تشتغلش بسلوك قديم.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, height: 1.5, color: PharmColors.mutedOf(context)),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: PharmColors.lineOf(context).withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          _row(context, tr('النسخة الجديدة'), widget.info.label),
                          if (widget.currentLabel.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            _row(context, tr('نسخة جهازك'), widget.currentLabel),
                          ],
                          if (widget.info.notes.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            _row(context, tr('التغييرات'), widget.info.notes),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _busy ? null : _download,
                      icon: const Icon(Icons.download),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(tr('نزّل التحديث'), style: const TextStyle(fontSize: 16)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _retry,
                      icon: const Icon(Icons.refresh),
                      label: Text(tr('ثبّت التحديث وجرّب تاني')),
                    ),
                    if (_note != null) ...[
                      const SizedBox(height: 14),
                      Text(_note!, textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label: ',
              style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
          Expanded(
            child: Text(value,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      );
}
