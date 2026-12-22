import 'package:flutter/material.dart';

import '../app/i18n.dart';
import '../app/theme.dart';
import '../data/auto_sync.dart';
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

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s.online && s.pending == 0 && (s.lastError == null || s.lastError!.isEmpty)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            const Icon(Icons.cloud_done_outlined, size: 15, color: PharmColors.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                s.lastSuccessAt == null
                    ? tr('متزامن مع السيرفر')
                    : '${tr('متزامن')} · ${tr('آخر مزامنة')} ${s.lastSuccessLabel}',
                style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
              ),
            ),
          ],
        ),
      );
    }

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
      if (s.pending > 0 && s.lastSuccessAt != null) '${tr('آخر مزامنة')} ${s.lastSuccessLabel}',
      if (s.lastError != null && s.lastError!.isNotEmpty && !offline) s.lastError!,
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
          else
            TextButton(
              onPressed: () => AutoSync.instance.syncNow(),
              style: TextButton.styleFrom(foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 8)),
              child: Text(tr('زامن دلوقتي'), style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
