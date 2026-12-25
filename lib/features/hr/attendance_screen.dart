import 'package:flutter/material.dart';
import '../../app/i18n.dart';

import '../../app/theme.dart';
import '../../data/absence_repository.dart';
import '../../data/attendance_repository.dart';
import '../../widgets/common.dart';

/// الحضور والانصراف.
///
/// الموظف بيسجل ببياناته هو (بريد + PIN أو كلمة مرور) والتحقق على السيرفر،
/// والمالك/المدير بيشوف حضور اليوم. تبويب الغياب والإجازات جاهز للمكان
/// لحد ما endpoints الغياب توصل من السيرفر.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    super.key,
    required this.role,
    this.userId,
    this.branchId,
    this.repository,
  });

  final String role;
  final int? userId;
  final int? branchId;
  final AttendanceRepository? repository;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> with SingleTickerProviderStateMixin {
  late final AttendanceRepository _repo = widget.repository ?? AttendanceRepository();
  late final AbsenceRepository _absences = AbsenceRepository(api: _repo.api);
  List<AbsenceRow> _absenceRows = const [];
  List<({int id, String name})> _employees = const [];
  bool _absenceBusy = false;
  String? _absenceError;
  late final TabController _tabs = TabController(length: 3, vsync: this);

  final _email = TextEditingController();
  final _secret = TextEditingController();
  bool _usePin = true;
  bool _busy = false;
  String? _error;
  String? _notice;
  List<AttendanceRow> _rows = const [];
  bool _loading = true;

  bool get _canSeeAll => const {'owner', 'manager', 'pharmacist'}.contains(widget.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _email.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _loadAbsences() async {
    try {
      final now = DateTime.now();
      final from = '${now.year}-${now.month.toString().padLeft(2, '0')}-01';
      final rows = await _absences.list(from: from);
      final users = _canSeeAll ? await _absences.users() : const <({int id, String name})>[];
      if (!mounted) return;
      setState(() {
        _absenceRows = rows;
        _employees = users;
        _absenceError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _absenceError = _short(e));
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await _repo.attendance();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _short(e);
      });
    }
  }

  String _short(Object e) {
    final text = e.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  Future<void> _clock() async {
    if (_email.text.trim().isEmpty || _secret.text.trim().isEmpty) {
      setState(() => _error = tr('اكتب البريد والـPIN أو كلمة المرور.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final result = await _repo.clock(
        email: _email.text.trim(),
        secret: _secret.text.trim(),
        usePin: _usePin,
        branchId: widget.branchId,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        final what = result.isIn ? tr('الحضور') : tr('الانصراف');
        final at = result.time.isEmpty ? '' : trf(' الساعة {time}', {'time': result.time});
        _notice = result.offline
            ? trf('اتسجل {what}{at} محليًا. هيتزامن مع السيرفر أول ما النت يرجع',
                {'what': what, 'at': at})
            : trf('تم تسجيل {what}{at}', {'what': what, 'at': at});
        _secret.clear();
      });
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = trf('مش قادر أسجل الحضور ({error}). اتأكد من البريد والـPIN.',
            {'error': _short(e)});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('الحضور والانصراف')),
          bottom: TabBar(controller: _tabs, tabs: [
            Tab(text: tr('تسجيل الحضور')),
            Tab(text: tr('حضور اليوم')),
            Tab(text: tr('غياب وإجازات')),
          ]),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [_clockTab(), _todayTab(), _leaveTab()],
        ),
      ),
    );
  }

  Widget _clockTab() {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
        if (_notice != null) ...[
          PharmCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(Icons.check_circle_outline, color: PharmColors.primaryOf(context), size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(_notice!, style: const TextStyle(fontSize: 12.5))),
            ]),
          ),
          const SizedBox(height: 8),
        ],
        PharmCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('سجّل حضورك أو انصرافك'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 4),
              Text(tr('ببياناتك إنت — التحقق من السيرفر، مش من الجهاز.'),
                  style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
              const SizedBox(height: 12),
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: tr('البريد أو اسم المستخدم'), border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _secret,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: _usePin ? tr('PIN السريع') : tr('كلمة المرور'),
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Checkbox(value: _usePin, onChanged: (v) => setState(() => _usePin = v ?? true)),
                  Text(tr('دخول بـPIN'), style: TextStyle(fontSize: 12.5)),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _clock,
                  icon: _busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.access_time, size: 18),
                  label: Text(tr('تسجيل حضور / انصراف')),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _todayTab() {
    if (!_canSeeAll) {
      return Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(tr('قايمة الحضور للمالك والمدير والصيدلي فقط.'), textAlign: TextAlign.center),
        ),
      );
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final rows = _rows.where((r) => r.workDate.startsWith(today)).toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 8)],
        Row(
          children: [
            Expanded(
                child: Text(trf('حضور اليوم ({date})', {'date': today}),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
        const SizedBox(height: 6),
        if (rows.isEmpty)
          Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: Text(tr('مفيش حضور مسجل النهاردة'))),
          ),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PharmCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.userName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        if (r.branchName.isNotEmpty)
                          Text(r.branchName, style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                      ],
                    ),
                  ),
                  Text(trf('حضور {time}', {'time': r.clockIn.isEmpty ? '—' : r.clockInTime}),
                      style: const TextStyle(fontSize: 12)),
                  const SizedBox(width: 10),
                  Text(trf('انصراف {time}', {'time': r.clockOut.isEmpty ? '—' : r.clockOutTime}),
                      style: TextStyle(fontSize: 12, color: r.open ? PharmColors.primaryOf(context) : null)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _addAbsence() async {
    if (_employees.isEmpty) {
      setState(() => _absenceError = tr('مفيش موظفين متاحين.'));
      return;
    }
    int userId = _employees.first.id;
    var from = DateTime.now();
    var to = DateTime.now();
    var kind = AbsenceKind.absent;
    var paid = false;
    final note = TextEditingController();

    String fmt(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(tr('تسجيل غياب أو إجازة')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: userId,
                  decoration: InputDecoration(labelText: tr('الموظف')),
                  items: [
                    for (final u in _employees) DropdownMenuItem(value: u.id, child: Text(u.name)),
                  ],
                  onChanged: (v) => setLocal(() => userId = v ?? userId),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: from,
                            firstDate: DateTime(DateTime.now().year - 1),
                            lastDate: DateTime(DateTime.now().year + 1),
                          );
                          if (picked != null) {
                            setLocal(() {
                              from = picked;
                              if (to.isBefore(from)) to = from;
                            });
                          }
                        },
                        child: Text(trf('من: {date}', {'date': fmt(from)})),
                      ),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: to,
                            firstDate: from,
                            lastDate: DateTime(DateTime.now().year + 1),
                          );
                          if (picked != null) setLocal(() => to = picked);
                        },
                        child: Text(trf('إلى: {date}', {'date': fmt(to)})),
                      ),
                    ),
                  ],
                ),
                DropdownButtonFormField<AbsenceKind>(
                  initialValue: kind,
                  decoration: InputDecoration(labelText: tr('النوع')),
                  items: [
                    for (final k in AbsenceKind.values)
                      DropdownMenuItem(value: k, child: Text(absenceKindLabel(k))),
                  ],
                  onChanged: (v) => setLocal(() => kind = v ?? kind),
                ),
                SwitchListTile(
                  value: paid,
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('مدفوع'), style: TextStyle(fontSize: 13)),
                  subtitle: Text(tr('غير المدفوع بيتخصم من مرتب الشهر'), style: TextStyle(fontSize: 11)),
                  onChanged: (v) => setLocal(() => paid = v),
                ),
                TextField(
                  controller: note,
                  decoration: InputDecoration(labelText: tr('ملاحظة')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('حفظ'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() {
      _absenceBusy = true;
      _absenceError = null;
    });
    try {
      await _absences.create(
        userId: userId,
        fromDate: fmt(from),
        toDate: fmt(to),
        kind: kind,
        paid: paid,
        note: note.text.trim(),
        userName: _userNameOf(userId),
      );
      if (!mounted) return;
      setState(() => _absenceBusy = false);
      await _loadAbsences();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _absenceBusy = false;
        _absenceError = trf('مش قادر أسجل الغياب ({error}).', {'error': _short(e)});
      });
    }
  }

  String _userNameOf(int id) {
    for (final u in _employees) {
      if (u.id == id) return u.name;
    }
    return '';
  }

  Future<void> _removeAbsence(AbsenceRow row) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('إلغاء الغياب؟')),
        content: Text(trf('{name} — {kind} {range}\nالخصم هيتشال من المرتب.', {'name': row.userName, 'kind': row.kindLabel, 'range': row.rangeLabel})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('إلغاء الغياب'))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _absenceBusy = true);
    try {
      await _absences.remove(row.id, localId: row.localId);
      if (!mounted) return;
      setState(() => _absenceBusy = false);
      await _loadAbsences();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _absenceBusy = false;
        _absenceError = trf('مش قادر ألغي الغياب ({error}).', {'error': _short(e)});
      });
    }
  }

  Widget _leaveTab() {
    if (!_canSeeAll) {
      return Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: Text(tr('الغياب والإجازات للمالك والمدير فقط.'), textAlign: TextAlign.center)),
      );
    }
    final month = DateTime.now();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_absenceError != null) ...[ErrorBanner(_absenceError!), const SizedBox(height: 8)],
        Row(
          children: [
            Expanded(
              child: Text(
                  trf('غياب وإجازات {month}', {
                    'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
                  }),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            ),
            IconButton(onPressed: _absenceBusy ? null : _loadAbsences, icon: const Icon(Icons.refresh)),
          ],
        ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: _absenceBusy ? null : _addAbsence,
          icon: const Icon(Icons.event_busy_outlined, size: 18),
          label: Text(tr('تسجيل غياب أو إجازة')),
        ),
        const SizedBox(height: 12),
        if (_absenceRows.isEmpty)
          Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: Text(tr('مفيش غياب أو إجازات الشهر ده'))),
          ),
        for (final row in _absenceRows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: PharmCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.userName, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                        Text('${row.kindLabel} · ${row.rangeLabel}${row.paid ? ' · مدفوع' : ' · غير مدفوع'}',
                            style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                        if (row.note.isNotEmpty)
                          Text(row.note, style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _absenceBusy ? null : () => _removeAbsence(row),
                    icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                    tooltip: tr('إلغاء'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
