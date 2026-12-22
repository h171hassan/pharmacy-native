import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../data/auto_sync.dart';
import '../data/local_db.dart';
import '../data/sync_status.dart';

/// شريط حالة المزامنة في الشاشة الرئيسية.
///
/// بيوضّح: فيه نت ولا لأ، كام عملية مستنية المزامنة، وآخر مزامنة ناجحة
/// كانت امتى، وفيه زرار «زامن دلوقتي».
class SyncBar extends StatefulWidget {
  const SyncBar({super.key});

  @override
  State<SyncBar> createState() => _SyncBarState();
}

class _SyncBarState extends State<SyncBar> {
  final _status = SyncStatus.instance;

  @override
  void initState() {
    super.initState();
    _status.addListener(_onChange);
    _status.refresh();
  }

  @override
  void dispose() {
    _status.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  /// «زامن دلوقتي» / «حاول تاني» — بيحاول يرفع الفاشل الأول، وبعدها سحب،
  /// وبعد ما يخلص بيقول للمستخدم إيه اللي حصل بدل ما الزرار يبان كأنه مابيعملش حاجة.
  Future<void> _syncNow() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_status.failed > 0) await LocalDb.requeueFailed();
    final result = await AutoSync.instance.syncNow();
    if (!mounted) return;
    await _status.refresh();
    final parts = <String>[];
    if ((result?.pushed ?? 0) > 0) parts.add(trf('اتزامن {count}', {'count': '${result!.pushed}'}));
    if ((result?.pulled ?? 0) > 0) parts.add(trf('اتسحب {count} صنف', {'count': '${result!.pulled}'}));
    if ((result?.failed ?? 0) > 0) parts.add(trf('{count} فشل', {'count': '${result!.failed}'}));
    final text = parts.isEmpty
        ? (result?.error ?? tr('مفيش حاجة مستنية مزامنة'))
        : parts.join(' · ');
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _showFailures() async {
    final failures = await LocalDb.outboxFailures();
    if (!mounted) return;
    // ignore: use_build_context_synchronously
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('عمليات فشلت في المزامنة')),
        content: SizedBox(
          width: 360,
          child: failures.isEmpty
              ? Text(tr('مفيش تفاصيل محفوظة'))
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final f in failures)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text('#${f.id} · ${f.entity}: ${f.error}',
                                  style: const TextStyle(fontSize: 12)),
                            ),
                            IconButton(
                              tooltip: tr('احذف العملية'),
                              icon: const Icon(Icons.delete_outline_rounded, size: 18),
                              onPressed: () async {
                                final ok = await showDialog<bool>(
                                  context: ctx,
                                  builder: (c) => AlertDialog(
                                    title: Text(tr('احذف العملية؟')),
                                    content: Text(tr('العملية هتتشال من الطابور نهائيًا ومش هتترفع للسيرفر.')),
                                    actions: [
                                      TextButton(
                                          onPressed: () => Navigator.pop(c, false),
                                          child: Text(tr('رجوع'))),
                                      FilledButton(
                                          onPressed: () => Navigator.pop(c, true),
                                          child: Text(tr('احذف'))),
                                    ],
                                  ),
                                );
                                if (ok != true) return;
                                await LocalDb.deleteOutbox(f.id);
                                await _status.refresh();
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) await _showFailures();
                              },
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('تمام'))),
          FilledButton(
            onPressed: () async {
              final navigator = Navigator.of(ctx);
              await LocalDb.requeueFailed();
              navigator.pop();
              if (mounted) await _syncNow();
            },
            child: Text(tr('حاول تاني')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    // مفيش مستني ومفيش فشل → الشريط يختفي تمامًا بدل ما يفضل معلّق على الشاشة.
    if (s.online && s.pending == 0 && s.failed == 0) return const SizedBox.shrink();

    final offline = !s.online;
    final color = offline ? PharmColors.danger : (s.pending > 0 ? PharmColors.warn : PharmColors.mutedOf(context));
    final icon = offline
        ? Icons.cloud_off_rounded
        : s.pending > 0
            ? Icons.cloud_upload_outlined
            : Icons.sync_problem_rounded;

    final lines = <String>[
      if (offline)
        tr('مفيش اتصال — الشغل شغال محلي وهيتزامن أول ما النت يرجع')
      else if (s.pending > 0)
        '${s.pending} ${tr('عملية مستنية المزامنة')}',
      if (s.failed > 0 && !offline)
        trf('{count} عملية فشلت — محتاجة مراجعة', {'count': '${s.failed}'}),
      if ((s.pending > 0 || s.failed > 0) && s.lastSuccessAt != null)
        '${tr('آخر مزامنة')} ${s.lastSuccessLabel}',
      if (s.lastError != null && s.lastError!.isNotEmpty && !offline)
        trf('فشلت: {error}', {'error': s.lastError!}),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in lines)
                  Text(
                    line,
                    style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (s.busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else ...[
            if (s.failed > 0)
              TextButton(
                onPressed: _showFailures,
                style: TextButton.styleFrom(foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 6)),
                child: Text(tr('شوف التفاصيل'), style: const TextStyle(fontSize: 12)),
              ),
            TextButton(
              onPressed: _syncNow,
              style: TextButton.styleFrom(foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 6)),
              child: Text(s.failed > 0 ? tr('حاول تاني') : tr('زامن دلوقتي'),
                  style: const TextStyle(fontSize: 12)),
            ),
          ],
        ],
      ),
    );
  }
}
