import 'package:flutter/material.dart';
import '../../app/qty_format.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/stocktake_repository.dart';
import '../../data/settings_repository.dart';
import '../../widgets/common.dart';

/// الجرد: بدء جلسة، عدّ البنود (بيتحفظ محليًا)، اعتماد وتسوية المخزون.
class StocktakeView extends StatefulWidget {
  const StocktakeView({super.key, required this.repository, this.role = ''});

  final StocktakeRepository repository;

  /// دور المستخدم — اعتماد الجرد للمالك والمدير بس.
  final String role;

  @override
  State<StocktakeView> createState() => _StocktakeViewState();
}

class _StocktakeViewState extends State<StocktakeView> {
  int? _sessionId;
  List<StocktakeLine> _lines = const [];
  final Map<int, TextEditingController> _controllers = {};
  bool _busy = false;
  // اعتماد الجرد على السيرفر بطيء (لحد ٣ دقايق) — بنوضّح للمستخدم إنه شغال.
  bool _applying = false;
  String? _error;
  String? _notice;
  int _savedDrafts = 0;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final id = await widget.repository.start();
      final lines = await widget.repository.items(id);
      if (!mounted) return;
      for (final c in _controllers.values) {
        c.dispose();
      }
      _controllers.clear();
      for (final line in lines) {
        _controllers[line.id] = TextEditingController(text: _fmt(line.counted));
      }
      setState(() {
        _sessionId = id;
        _lines = lines;
        _savedDrafts = lines.where((l) => l.countedQty != null).length;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _short(e);
      });
    }
  }

  Future<void> _loadItems() async {
    final id = _sessionId;
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lines = await widget.repository.items(id);
      if (!mounted) return;
      for (final c in _controllers.values) {
        c.dispose();
      }
      _controllers.clear();
      for (final line in lines) {
        _controllers[line.id] = TextEditingController(text: _fmt(line.counted));
      }
      setState(() {
        _lines = lines;
        _savedDrafts = lines.where((l) => l.countedQty != null).length;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _short(e);
      });
    }
  }

  List<StocktakeLine> _collect() {
    return _lines.map((line) {
      final text = _controllers[line.id]?.text.trim() ?? '';
      final parsed = double.tryParse(text.replaceAll(',', '.'));
      return line.withCount(parsed ?? line.systemQty);
    }).toList();
  }

  Future<void> _saveDraft() async {
    final id = _sessionId;
    if (id == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final lines = _collect();
      await widget.repository.saveCounts(id, lines);
      final count = await widget.repository.draftCount(id);
      if (!mounted) return;
      setState(() {
        _lines = lines;
        _savedDrafts = count;
        _busy = false;
        _notice = trf('اتحفظ العد محليًا ({count} بند). تقدر تكمّل بعدين.', {'count': count});
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _short(e);
      });
    }
  }

  Future<void> _apply() async {
    final id = _sessionId;
    if (id == null) return;
    final lines = _collect();
    final changed = lines.where((l) => l.changed).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('اعتماد الجرد')),
        content: Text(changed == 0
            ? tr('مفيش فروق في العد. اعتماد الجرد هيسجّل الجلسة من غير تغيير مخزون.')
            : trf('فيه {count} بند بفرق. الاعتماد هيسوّي المخزون على العد الفعلي.',
                {'count': changed})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('اعتمد'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      _busy = true;
      _applying = true;
      _error = null;
      _notice = null;
    });
    try {
      await widget.repository.apply(id, lines);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _applying = false;
        _lines = lines;
        _savedDrafts = 0;
        _notice =
            trf('تم اعتماد الجرد وتسوية المخزون ({count} بند بفرق).', {'count': changed});
      });
    } catch (e) {
      if (!mounted) return;
      final text = _short(e);
      final maybeApplied = text.contains(tr('تعذر الاتصال')) || text.contains('Timeout') || text.contains('timeout');
      setState(() {
        _busy = false;
        _applying = false;
        _error = maybeApplied
            ? tr('الاعتماد خد وقت أطول من المتوقع. السيرفر ممكن يكون سجّل الجرد فعلًا. اضغط «تحديث البنود» واتأكد قبل ما تعيد الاعتماد.')
            : trf('مش قادر أعتمد الجرد ({error}). العد لسه موجود، جرّب تاني أو احفظه محليًا.',
                {'error': text});
      });
    }
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        PharmCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('جرد المخزون'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 6),
              Text(
                tr('ابدأ جرد جديد، عدّ كل تشغيلة، احفظ العد محليًا لو حبيت، وبعدين اعتمد الجرد عشان المخزون يتسوّى.'),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context), height: 1.6),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _start,
                    icon: const Icon(Icons.playlist_add_check, size: 18),
                    label: Text(_sessionId == null
                        ? tr('بدء جرد جديد')
                        : trf('بدء جرد جديد (جلسة {id})', {'id': _sessionId!})),
                  ),
                  if (_sessionId != null) ...[
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _loadItems,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text(tr('تحديث البنود')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _saveDraft,
                      icon: const Icon(Icons.save_outlined, size: 18),
                      label: Text(trf('حفظ العد ({count})', {'count': _savedDrafts})),
                    ),
                    if (roleAtLeast(widget.role, 'manager'))
                      FilledButton.icon(
                        onPressed: _busy ? null : _apply,
                        icon: const Icon(Icons.done_all, size: 18),
                        label: Text(tr('اعتماد الجرد')),
                      ),
                  ],
                ],
              ),
              if (_busy) Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LinearProgressIndicator(minHeight: 3),
                    if (_applying)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(tr('جاري الاعتماد… السيرفر بيسوّي المخزون بند بند، ممكن ياخد لحد ٣ دقايق. سيب الشاشة مفتوحة.'),
                            style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          ErrorBanner(_error!),
        ],
        if (_notice != null) ...[
          const SizedBox(height: 10),
          PharmCard(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline, color: PharmColors.primaryOf(context), size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(_notice!, style: const TextStyle(fontSize: 12))),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_lines.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Center(
              child: Text(tr('مفيش بنود جرد لسه — اضغط «بدء جرد جديد».'),
                  style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 13)),
            ),
          )
        else
          PharmCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                for (final line in _lines) _lineRow(line),
              ],
            ),
          ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _lineRow(StocktakeLine line) {
    final diff = line.difference;
    final hasDiff = line.changed;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.productName, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13)),
                Text(
                    trf('تشغيلة {batch} · صلاحية {expiry}', {
                      'batch': line.batchNo.isEmpty ? '—' : line.batchNo,
                      'expiry': line.expiryDate,
                    }),
                    style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                if (hasDiff)
                  Text('${tr('فرق')} ${diff > 0 ? "+" : ""}'
                      '${formatPacks(diff.abs(), stripsPerBox: line.stripsPerBox, unitsPerStrip: line.unitsPerStrip)}',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: diff > 0 ? PharmColors.primaryOf(context) : PharmColors.dangerOf(context))),
              ],
            ),
          ),
          Text('${tr('النظام')} ${formatPacks(line.systemQty, stripsPerBox: line.stripsPerBox, unitsPerStrip: line.unitsPerStrip)}',
              style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context))),
          const SizedBox(width: 10),
          SizedBox(
            width: 78,
            child: TextField(
              controller: _controllers[line.id],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                isDense: true,
                labelText: tr('الفعلي'),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) {
                final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
                setState(() {
                  final index = _lines.indexWhere((l) => l.id == line.id);
                  if (index >= 0) {
                    _lines[index] = _lines[index].withCount(parsed ?? _lines[index].systemQty);
                  }
                });
              },
            ),
          ),
        ],
      ),
    );
  }
}
