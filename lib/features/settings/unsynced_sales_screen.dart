import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../data/sale_repository.dart';
import '../../data/sync_engine.dart';

/// «الفواتير اللي ما اتزامنتش»: كل فاتورة لسه ما وصلتش السيرفر، وسببها من
/// طابور المزامنة، وزرار إعادة محاولة لكل واحدة.
///
/// قبل كده المستخدم كان بيشوف «الفاتورة لسه ما اتزامنتش» ومش عارف السبب ولا
/// يعمل إيه — الفاتورة تفضل معلّقة والمرتجع عليها ممنوع.
class UnsyncedSalesScreen extends StatefulWidget {
  const UnsyncedSalesScreen({super.key, required this.sales, this.api});

  final SaleRepository sales;

  /// قابل للحقن في الاختبارات؛ في التطبيق بيتبني من إعدادات الجهاز.
  final ApiClient? api;

  @override
  State<UnsyncedSalesScreen> createState() => _UnsyncedSalesScreenState();
}

class _UnsyncedSalesScreenState extends State<UnsyncedSalesScreen> {
  List<Map<String, Object?>> _rows = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final rows = await widget.sales.unsyncedSales();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  /// سبب الفشل بلغة مفهومة، مش نص خام من الطابور.
  String _reason(Map<String, Object?> row) {
    if ((row['status'] ?? '').toString() == 'cancelled') {
      return tr('اتلغت قبل المزامنة — مش هتترفع للسيرفر');
    }
    final error = (row['last_error'] ?? '').toString().trim();
    final status = (row['outbox_status'] ?? '').toString();
    final attempts = (row['attempts'] as num?)?.toInt() ?? 0;
    if (error.isNotEmpty) return error;
    if (status == 'failed') return tr('السيرفر رفض الفاتورة — راجع الأصناف والأسعار');
    if (status == 'conflict') return tr('تعارض مع السيرفر — راجع الفاتورة قبل إعادة المحاولة');
    if (status == 'pending' && attempts > 0) return tr('محاولة فاشلة — هيتعاد تلقائي');
    return tr('مستنية المزامنة');
  }

  Future<void> _retry(int saleId) async {
    setState(() => _busy = true);
    await widget.sales.retrySync(saleId);
    try {
      await SyncEngine(api: widget.api ?? await ApiClient.fromSettings()).push();
    } catch (_) {
      // السيرفر مش متاح — السطر فضل في الطابور وهيتعاد لوحده.
    }
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  Future<void> _retryAll() async {
    setState(() => _busy = true);
    for (final row in _rows) {
      await widget.sales.retrySync((row['id'] as num).toInt());
    }
    try {
      await SyncEngine(api: widget.api ?? await ApiClient.fromSettings()).push();
    } catch (_) {}
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('الفواتير اللي ما اتزامنتش')),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: tr('تحديث'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_done_outlined,
                            size: 56, color: PharmColors.primaryOf(context)),
                        const SizedBox(height: 12),
                        Text(tr('كل الفواتير متزامنة — مفيش حاجة معلّقة'),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              trf('{n} فاتورة لسه ما وصلتش السيرفر', {'n': '${_rows.length}'}),
                              style: TextStyle(
                                  fontSize: 13, color: PharmColors.mutedOf(context)),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _busy ? null : _retryAll,
                            icon: const Icon(Icons.sync, size: 18),
                            label: Text(tr('حاول الكل تاني')),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: _rows.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final row = _rows[i];
                          final id = (row['id'] as num).toInt();
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: PharmColors.lineOf(context)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${row['invoice_no'] ?? ''}',
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      trf('{amount} ج.م', {
                                        'amount': (row['total'] as num?)?.toStringAsFixed(2) ?? '0.00'
                                      }),
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${row['created_at'] ?? ''}',
                                  style: TextStyle(
                                      fontSize: 11.5, color: PharmColors.mutedOf(context)),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _reason(row),
                                  style: TextStyle(
                                      fontSize: 12.5, color: PharmColors.dangerOf(context)),
                                ),
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: TextButton(
                                    onPressed: _busy ? null : () => _retry(id),
                                    child: Text(tr('حاول تاني')),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}
