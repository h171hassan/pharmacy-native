import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/attendance_repository.dart';
import 'attendance_screen.dart';

/// كارت الحضور في أعلى الرئيسية: حالة اليوم + زرار تسجيل حضور/انصراف.
class AttendanceCard extends StatefulWidget {
  const AttendanceCard({
    super.key,
    required this.role,
    required this.userId,
    required this.userName,
    this.branchId,
    this.repository,
  });

  final String role;
  final int userId;
  final String userName;
  final int? branchId;
  final AttendanceRepository? repository;

  @override
  State<AttendanceCard> createState() => _AttendanceCardState();
}

class _AttendanceCardState extends State<AttendanceCard> {
  late final AttendanceRepository _repo = widget.repository ?? AttendanceRepository();
  AttendanceRow? _row;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final row = await _repo.todayFor(widget.userId);
      if (!mounted) return;
      setState(() {
        _row = row;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr('مش قادر أجيب حالة الحضور');
      });
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AttendanceScreen(
        role: widget.role,
        userId: widget.userId,
        branchId: widget.branchId,
        repository: _repo,
      ),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final row = _row;
    final clockedIn = row != null && row.clockIn.isNotEmpty;
    final clockedOut = row != null && row.clockOut.isNotEmpty;
    final status = _loading
        ? tr('بجيب حالة اليوم…')
        : _error != null
            ? _error!
            : clockedOut
                ? trf('سجلت انصراف الساعة {time}', {'time': row.clockOutTime})
                : clockedIn
                    ? trf('مسجل حضور الساعة {time}', {'time': row.clockInTime})
                    : tr('لسه مسجلتش حضور النهاردة');

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: PharmColors.mintSoftOf(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PharmColors.lineOf(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(color: PharmColors.primaryOf(context), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.access_time_filled, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('الحضور والانصراف'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    SizedBox(height: 2),
                    Text(status, style: TextStyle(fontSize: 12.5, color: PharmColors.mutedOf(context))),
                  ],
                ),
              ),
              if (_loading)
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _open,
              icon: const Icon(Icons.touch_app_outlined, size: 18),
              label: Text(clockedIn && !clockedOut ? tr('تسجيل انصراف') : tr('تسجيل حضور')),
            ),
          ),
        ],
      ),
    );
  }
}
