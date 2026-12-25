import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/shift_repository.dart';
import '../../widgets/common.dart';

/// سطر الوردية تحت كارت الحضور في الرئيسية: بيعرض الوردية المفتوحة
/// (اسم المستخدم، وقت الفتح، العهدة) أو زرار فتح وردية من نفس المكان.
class ShiftLine extends StatefulWidget {
  const ShiftLine({super.key, this.repository, this.userName = '', this.branchId});

  final ShiftRepository? repository;
  final String userName;
  final int? branchId;

  @override
  State<ShiftLine> createState() => _ShiftLineState();
}

class _ShiftLineState extends State<ShiftLine> {
  late final ShiftRepository _repo = widget.repository ?? ShiftRepository();
  Shift? _shift;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final shift = await _repo.currentShift();
      if (!mounted) return;
      setState(() {
        _shift = shift;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  String _timeLabel(String iso) {
    final at = DateTime.tryParse(iso);
    if (at == null) return '';
    final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
    final m = at.minute.toString().padLeft(2, '0');
    return '$h:$m ${at.hour < 12 ? 'ص' : 'م'}';
  }

  Future<void> _open() async {
    final controller = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('فتح وردية')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('العهدة الافتتاحية')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('فتح'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _repo.openShift(
        openingCash: double.tryParse(controller.text.trim()) ?? 0,
        branchId: widget.branchId,
        userName: widget.userName,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final shift = _shift;
    if (shift == null) return;
    final controller = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('إغلاق الوردية')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr('النقدية المعدودة')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إغلاق'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await _repo.closeShift(
        countedCash: double.tryParse(controller.text.trim()) ?? 0,
        userName: widget.userName,
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final shift = _shift;
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(shift == null ? Icons.schedule_outlined : Icons.point_of_sale_outlined,
              size: 20, color: shift == null ? PharmColors.mutedOf(context) : PharmColors.primaryOf(context)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shift == null
                      ? tr('مفيش وردية مفتوحة')
                      : '${tr('وردية مفتوحة')}: ${shift.userName.isEmpty ? widget.userName : shift.userName}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                if (shift != null)
                  Text(
                    '${tr('من')} ${_timeLabel(shift.openedAt)} · ${tr('عهدة')} ${shift.openingCash.toStringAsFixed(2)} ${tr('ج.م')}',
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                  ),
              ],
            ),
          ),
          if (_busy)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            TextButton(
              onPressed: shift == null ? _open : _close,
              child: Text(shift == null ? tr('فتح وردية') : tr('إغلاق الوردية'),
                  style: const TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
