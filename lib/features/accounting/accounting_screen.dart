import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../widgets/common.dart';
import 'accounting_reports_view.dart';

/// الحسابات العامة (للمالك/المدير): دليل الحسابات، ميزان المراجعة، دفتر اليومية.
/// قراءة فقط من التطبيق — القيود اليدوية بتتعمل من السيرفر.
class AccountingScreen extends StatefulWidget {
  const AccountingScreen({super.key, this.api, this.role = 'owner'});

  final ApiClient? api;
  final String role;

  @override
  State<AccountingScreen> createState() => _AccountingScreenState();
}

class _AccountingScreenState extends State<AccountingScreen> {
  ApiClient? _api;
  List<Map<String, dynamic>> _accounts = const [];
  List<Map<String, dynamic>> _trial = const [];
  List<Map<String, dynamic>> _entries = const [];
  bool _loading = true;
  String? _error;

  bool get _allowed => const {'owner', 'manager'}.contains(widget.role);

  @override
  void initState() {
    super.initState();
    if (_allowed) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = _api ??= widget.api ?? await ApiClient.fromSettings();
      final res = await api.raw('GET', '/api/accounting');
      if (!mounted) return;
      setState(() {
        _accounts = ((res['accounts'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _trial = ((res['trial'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        _entries = ((res['entries'] as List?) ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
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

  double _n(Object? v) {
    if (v == null || v == '') return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar: AppBar(title: Text(tr('الحسابات العامة'))),
          body: Center(child: Text(tr('الحسابات للمالك والمدير فقط.'))),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('الحسابات العامة')),
            actions: [
              IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded), tooltip: tr('تحديث')),
            ],
            bottom: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [
              Tab(text: tr('ميزان المراجعة')),
              Tab(text: tr('دليل الحسابات')),
              Tab(text: tr('دفتر اليومية')),
              Tab(text: tr('التقارير')),
            ]),
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Padding(padding: const EdgeInsets.all(16), child: ErrorBanner(_error!))
                  : TabBarView(children: [
                      _trialTab(),
                      _accountsTab(),
                      _entriesTab(),
                      _reportsTab(),
                    ]),
        ),
      ),
    );
  }

  Widget _reportsTab() {
    final api = _api;
    if (api == null) return Center(child: Text(tr('محتاج اتصال بالسيرفر')));
    return AccountingReportsView(api: api);
  }

  Widget _trialTab() {
    if (_trial.isEmpty) return Center(child: Text(tr('مفيش بيانات')));
    final totalDebit = _trial.fold<double>(0, (s, r) => s + _n(r['debit']));
    final totalCredit = _trial.fold<double>(0, (s, r) => s + _n(r['credit']));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final row in _trial)
          if (_n(row['debit']) != 0 || _n(row['credit']) != 0)
            PharmCard(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${row['code']} · ${row['name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        Text(_typeLabel('${row['type']}'), style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${tr('مدين')} ${_n(row['debit']).toStringAsFixed(2)}', style: const TextStyle(fontSize: 11.5)),
                      Text('${tr('دائن')} ${_n(row['credit']).toStringAsFixed(2)}',
                          style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                      Text(_n(row['balance']).toStringAsFixed(2),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ],
              ),
            ),
        const SizedBox(height: 12),
        PharmCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Text(tr('الإجمالي'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('${tr('مدين')} ${totalDebit.toStringAsFixed(2)} · ${tr('دائن')} ${totalCredit.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  String _typeLabel(String type) => switch (type) {
        'asset' => tr('أصول'),
        'liability' => tr('خصوم'),
        'equity' => tr('حقوق ملكية'),
        'revenue' => tr('إيرادات'),
        'expense' => tr('مصروفات'),
        _ => type,
      };

  Widget _accountsTab() => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final acc in _accounts)
            ListTile(
              dense: true,
              title: Text('${acc['code']} · ${acc['name']}', style: const TextStyle(fontSize: 13)),
              subtitle: Text(_typeLabel('${acc['type']}'), style: const TextStyle(fontSize: 11)),
            ),
        ],
      );

  Widget _entriesTab() => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_entries.isEmpty) Center(child: Text(tr('مفيش قيود'))),
          for (final e in _entries)
            PharmCard(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('${e['code']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                      Text('${e['entry_date']}', style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                    ],
                  ),
                  SizedBox(height: 2),
                  Text('${e['description']}', style: const TextStyle(fontSize: 11.5)),
                  if ('${e['ref'] ?? ''}'.isNotEmpty)
                    Text('${tr('مرجع')}: ${e['ref']}', style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
                ],
              ),
            ),
          const SizedBox(height: 20),
        ],
      );
}
