import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/models.dart';
import '../../widgets/common.dart';

/// حالة التفعيل والدخول: الترخيص، الجهاز، والمستخدم الحالي.
class LicenseStatusScreen extends StatelessWidget {
  const LicenseStatusScreen({super.key, required this.user, required this.license, required this.version});

  final SessionUser user;
  final LicenseStatus? license;
  final String version;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      (tr('الصيدلية'), user.pharmacyName.isEmpty ? '—' : user.pharmacyName),
      (tr('الخطة'), license?.planLabel ?? '—'),
      (tr('حالة الترخيص'), license?.statusLabel ?? '—'),
      (tr('ينتهي في'), license?.expiresAt ?? '—'),
      (tr('الجهاز'),
          license?.activations == null
              ? '—'
              : trf('{count} تفعيل', {'count': license!.activations})),
      (tr('المستخدم'), '${user.name} (${user.email})'),
      (tr('الدور'), user.role),
      (tr('الفرع'), user.branchList.where((b) => b.id == user.branchId).map((b) => b.name).join().isEmpty
          ? '—'
          : user.branchList.where((b) => b.id == user.branchId).map((b) => b.name).join()),
      (tr('إصدار التطبيق'), version),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('التفعيل والدخول'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PharmCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(license?.valid == true ? Icons.verified_rounded : Icons.error_outline_rounded,
                        color: license?.valid == true ? PharmColors.primaryOf(context) : PharmColors.dangerOf(context)),
                    const SizedBox(width: 8),
                    Text(license?.valid == true ? tr('الجهاز مفعّل والترخيص سليم') : tr('الترخيص محتاج مراجعة'),
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                  ],
                ),
                const SizedBox(height: 12),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 120,
                          child: Text(row.$1,
                              style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
                        ),
                        Expanded(
                          child: Text(row.$2,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            tr('الجهاز مربوط بالصيدلية بمفتاح التفعيل. لتغيير الجهاز أو الصيدلية، سجّل خروج وابدأ التفعيل من جديد.'),
            style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context).withValues(alpha: 0.9), height: 1.6),
          ),
        ],
      ),
    );
  }
}
