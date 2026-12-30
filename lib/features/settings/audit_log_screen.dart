import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/permissions.dart';
import '../../data/api_client.dart';
import '../../widgets/common.dart';

/// سجل التدقيق: مين عمل إيه وامتى وعلى أي فرع — بحث وفلترة بالتاريخ والنوع.
class AuditLogScreen extends StatefulWidget {
  const AuditLogScreen({super.key, this.api, this.role = 'owner'});

  final ApiClient? api;
  final String role;

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  ApiClient? _api;
  final _search = TextEditingController();
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = true;
  String? _error;
  String _action = '';
  String _userId = '';
  String _branchId = '';
  String _q = '';
  int _offset = 0;
  int _total = 0;
  static const _pageSize = 50;
  List<Map<String, dynamic>> _users = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<String> _actions = const [];
  DateTime? _from;
  DateTime? _to;

  bool get _allowed => Permissions.seesAuditLog(widget.role);

  @override
  void initState() {
    super.initState();
    if (_allowed) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _date(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = _api ??= widget.api ?? await ApiClient.fromSettings();
      final query = <String>[
        if (_action.isNotEmpty) 'action=$_action',
        if (_userId.isNotEmpty) 'user_id=$_userId',
        if (_branchId.isNotEmpty) 'branch_id=$_branchId',
        if (_q.isNotEmpty) 'q=${Uri.encodeQueryComponent(_q)}',
        if (_from != null) 'from=${_date(_from!)}',
        if (_to != null) 'to=${_date(_to!)}',
        'limit=$_pageSize',
        'offset=$_offset',
      ].join('&');
      final res = await api.raw('GET', '/api/audit?$query');
      final rows = ((res['rows'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _total = (res['total'] as num?)?.toInt() ?? rows.length;
        _users = ((res['users'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _branches = ((res['branches'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _actions = ((res['actions'] as List?) ?? const []).map((e) => '$e').toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  List<Map<String, dynamic>> get _filtered {
    final q = _search.text.trim();
    if (q.isEmpty) return _rows;
    return _rows.where((r) {
      final hay = '${r['user_name']} ${r['action']} ${r['entity']} ${r['details']}'.toLowerCase();
      return hay.contains(q.toLowerCase());
    }).toList();
  }

  /// «2026-12-22 15:18:37» → «2026-12-22 · 15:18».
  String _stamp(String raw) {
    final parts = raw.split(' ');
    if (parts.length < 2) return raw;
    final time = parts[1].split(':');
    return '${parts[0]} · ${time.take(2).join(':')}';
  }

  String _entityLabel(String entity) => switch (entity) {
        'transfers' => tr('تحويلات'),
        'sales' => tr('مبيعات'),
        'users' => tr('مستخدمون'),
        'products' => tr('أصناف'),
        'returns' => tr('مرتجعات'),
        'expenses' => tr('مصروفات'),
        'stocktake' => tr('جرد'),
        'settings' => tr('إعدادات'),
        _ => entity,
      };

  String _actionLabel(String action) => switch (action) {
        'login' => tr('دخول'),
        'logout' => tr('خروج'),
        'import_products' => tr('استيراد أصناف'),
        'sale' => tr('فاتورة بيع'),
        'return' => tr('مرتجع'),
        'expense' => tr('مصروف'),
        'transfer_create' => tr('تحويل جديد'),
        'transfer_approve' => tr('موافقة تحويل'),
        'transfer_reject' => tr('رفض تحويل'),
        'stocktake_apply' => tr('اعتماد جرد'),
        _ => action,
      };

  @override
  Widget build(BuildContext context) {
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('سجل التدقيق'))),
          body: Center(child: Text(tr('سجل التدقيق للمالك والمدير فقط.'))),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('سجل التدقيق')),
          actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: TextField(
                controller: _search,
                decoration: InputDecoration(
                  labelText: tr('بحث بالمستخدم أو الحركة أو التفاصيل'),
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                ),
                onChanged: (v) {
                  setState(() => _q = v.trim());
                },
                onSubmitted: (_) {
                  _offset = 0;
                  _load();
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                children: [
                  TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _from ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setState(() => _from = picked);
                        _load();
                      }
                    },
                    child: Text(_from == null ? tr('من تاريخ') : _date(_from!), style: const TextStyle(fontSize: 11.5)),
                  ),
                  TextButton(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _to ?? DateTime.now(),
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setState(() => _to = picked);
                        _load();
                      }
                    },
                    child: Text(_to == null ? tr('إلى تاريخ') : _date(_to!), style: const TextStyle(fontSize: 11.5)),
                  ),
                  const SizedBox(width: 12),
                  DropdownButton<String>(
                    value: _action.isEmpty ? '' : _action,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.inkOf(context), fontFamily: kFontFamily),
                    items: [
                      DropdownMenuItem(value: '', child: Text(tr('كل الأنواع'))),
                      for (final a in _actions) DropdownMenuItem(value: a, child: Text(_actionLabel(a))),
                    ],
                    onChanged: (v) {
                      setState(() => _action = v ?? '');
                      _offset = 0;
                      _load();
                    },
                  ),
                ],
              ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                children: [
                  DropdownButton<String>(
                    value: _userId.isEmpty ? '' : _userId,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.inkOf(context), fontFamily: kFontFamily),
                    items: [
                      DropdownMenuItem(value: '', child: Text(tr('كل المستخدمين'))),
                      for (final u in _users)
                        DropdownMenuItem(value: '${u['id']}', child: Text('${u['name']}')),
                    ],
                    onChanged: (v) {
                      setState(() => _userId = v ?? '');
                      _offset = 0;
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _branchId.isEmpty ? '' : _branchId,
                    underline: const SizedBox.shrink(),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.inkOf(context), fontFamily: kFontFamily),
                    items: [
                      DropdownMenuItem(value: '', child: Text(tr('كل الفروع'))),
                      for (final b in _branches)
                        DropdownMenuItem(value: '${b['id']}', child: Text('${b['name']}')),
                    ],
                    onChanged: (v) {
                      setState(() => _branchId = v ?? '');
                      _offset = 0;
                      _load();
                    },
                  ),
                  SizedBox(width: 12),
                  Text('$_total ${tr('حركة')}', style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                ],
              ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ErrorBanner(_error!),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: Text(tr('حاول تاني')),
                              ),
                            ],
                          ),
                        )
                      : _filtered.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.inbox_outlined, size: 34, color: PharmColors.mutedOf(context)),
                                  const SizedBox(height: 8),
                                  Text(tr('مفيش حركات في الفترة دي'),
                                      style: TextStyle(color: PharmColors.mutedOf(context))),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: _load,
                                    icon: const Icon(Icons.refresh_rounded, size: 18),
                                    label: Text(tr('تحديث')),
                                  ),
                                ],
                              ),
                            )
                          : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                          itemCount: _filtered.length,
                          itemBuilder: (context, i) {
                            final row = _filtered[i];
                            return PharmCard(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${_actionLabel('${row['action']}')} · ${_entityLabel('${row['entity'] ?? ''}')}',
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      Text(_stamp('${row['created_at'] ?? ''}'),
                                          style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${row['user_name'] ?? ''}'
                                    '${'${row['role'] ?? ''}'.isEmpty ? '' : ' · ${row['role']}'}'
                                    '${'${row['branch_name'] ?? ''}'.isEmpty ? '' : ' · ${row['branch_name']}'}',
                                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                                  ),
                                  if ('${row['details'] ?? ''}'.isNotEmpty)
                                    Text('${row['details']}',
                                        style: const TextStyle(fontSize: 11.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            );
                          },
                        ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TextButton(
                  onPressed: _offset == 0 || _loading
                      ? null
                      : () {
                          setState(() => _offset = (_offset - _pageSize).clamp(0, 1 << 30));
                          _load();
                        },
                  child: Text(tr('السابق')),
                ),
                Text('$_total / ${_offset + _rows.length}–${_offset + 1}',
                    style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                TextButton(
                  onPressed: _loading || _offset + _rows.length >= _total
                      ? null
                      : () {
                          setState(() => _offset = _offset + _pageSize);
                          _load();
                        },
                  child: Text(tr('التالي')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
