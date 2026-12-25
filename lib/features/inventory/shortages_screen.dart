import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/shortages_repository.dart';
import '../../widgets/common.dart';

/// النواقص — نفس أرقام `/api/shortages` اللي الموقع بيعرضها، بتصميم التطبيق.
class ShortagesScreen extends StatefulWidget {
  const ShortagesScreen({super.key, this.repository});

  final ShortagesRepository? repository;

  @override
  State<ShortagesScreen> createState() => _ShortagesScreenState();
}

class _ShortagesScreenState extends State<ShortagesScreen> {
  late final ShortagesRepository _repo = widget.repository ?? ShortagesRepository();
  List<ShortageRow>? _rows;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _repo.fetch();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _qty(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('النواقص')),
        actions: [
          IconButton(
            tooltip: tr('تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Builder(
          builder: (context) {
            if (_loading && _rows == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_error != null && _rows == null) {
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  ErrorBanner(_error!),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(tr('إعادة المحاولة'))),
                ],
              );
            }
            final rows = _rows ?? const <ShortageRow>[];
            if (rows.isEmpty) {
              return ListView(
                children: [
                  const SizedBox(height: 60),
                  EmptyState(tr('مفيش نواقص دلوقتي'), icon: Icons.inventory_2_outlined, onRefresh: _load),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 10)],
                Text(trf('{count} صنف عند حد الطلب', {'count': rows.length}),
                    style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
                const SizedBox(height: 8),
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PharmCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(row.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            children: [
                              _chip(tr('المخزون'), _qty(row.stock)),
                              _chip(tr('حد الطلب'), _qty(row.minStock)),
                              _chip(tr('مبيعات ٣٠ يوم'), _qty(row.sold30)),
                              _chip(tr('مقترح شراء (علبة)'), '${row.suggestedBoxes}', accent: true),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _chip(String label, String value, {bool accent = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: accent ? PharmColors.mintSoftOf(context) : PharmColors.surfaceOf(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: PharmColors.lineOf(context)),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: accent ? FontWeight.w700 : FontWeight.w500,
          color: accent ? PharmColors.primaryOf(context) : PharmColors.inkOf(context),
        ),
      ),
    );
  }
}
