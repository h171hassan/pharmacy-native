import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../data/opening_repository.dart';
import '../../widgets/common.dart';

/// الأرصدة الافتتاحية: خانتين بس — النقدية والبنك — والسيرفر بيحسب الباقي
/// (مخزون، عملاء، موردين، والفرق على 3010) وبيبعته في `proposed` + `detail`.
///
/// التطبيق مش بيحسب أي حاجة محليًا، و`POST` بيبعت `cash` و`bank` بس.
class OpeningBalancesScreen extends StatefulWidget {
  const OpeningBalancesScreen({super.key, this.repository, this.initialDate});

  final OpeningRepository? repository;

  /// تاريخ البداية (للعرض والاختبارات) — الافتراضي النهاردة.
  final DateTime? initialDate;

  @override
  State<OpeningBalancesScreen> createState() => _OpeningBalancesScreenState();
}

class _OpeningBalancesScreenState extends State<OpeningBalancesScreen> {
  late final OpeningRepository _repo = widget.repository ?? OpeningRepository();
  late DateTime _asOf = widget.initialDate ?? DateTime.now();

  OpeningBalances? _data;
  final _cashCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cashCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  String get _date => _asOf.toIso8601String().substring(0, 10);

  double? _parse(TextEditingController c) {
    final text = c.text.trim();
    if (text.isEmpty) return null;
    return double.tryParse(text.replaceAll(',', ''));
  }

  /// بيرجع يسأل السيرفر بالمعدود الحالي (لو الخانتين مليانين) عشان المقترح
  /// يتحدّث بالفرق الحقيقي.
  Future<void> _load({bool keepInputs = true}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final cash = keepInputs ? _parse(_cashCtrl) : null;
      final bank = keepInputs ? _parse(_bankCtrl) : null;
      final data = await _repo.fetch(asOf: _date, cash: cash, bank: bank);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : '$e';
      });
    }
  }

  Future<void> _post({bool replace = false}) async {
    final cash = _parse(_cashCtrl);
    final bank = _parse(_bankCtrl);
    if (cash == null && bank == null) {
      setState(() => _error = tr('أدخل النقدية أو رصيد البنك الأول'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final result = await _repo.post(
      asOf: _date,
      cash: cash ?? 0,
      bank: bank ?? 0,
      replace: replace,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.ok) {
      setState(() => _notice = trf('اترحّل قيد الافتتاح {code}',
          {'code': result.entryCode.isEmpty ? '' : '· ${result.entryCode}'}));
      await _load();
      return;
    }
    if (result.forbidden) {
      setState(() => _error = '${result.message}\n${tr('محتاج دور مدير أو أعلى عشان ترحّل الأرصدة الافتتاحية.')}');
      return;
    }
    if (result.exists) {
      // رفض واضح + استبدال بعد تأكيد صريح (السيرفر بيحسب من غير القيد القديم).
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('فيه قيد افتتاحي بالفعل')),
          content: Text(
            '${result.message}\n'
            '${trf('قيد الافتتاح الموجود: {code}', {'code': result.entryCode.isEmpty ? '—' : result.entryCode})}\n'
            '${tr('لو استبدلته، القيد القديم بيتشال ويتكتب الجديد — الإجراء ده مش بيترجع.')}',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('رجوع'))),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('استبدل قيد الافتتاح')),
            ),
          ],
        ),
      );
      if (confirm == true) await _post(replace: true);
      return;
    }
    setState(() => _error = result.message);
  }

  String _detailLabel(String key) => switch (key) {
        'inventory' => tr('المخزون'),
        'receivables' => tr('العملاء (مدينون)'),
        'payables' => tr('الموردون (دائنون)'),
        'cash' => tr('النقدية'),
        'bank' => tr('البنك'),
        _ => key,
      };

  String _money(double? v) => v == null ? '—' : v.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('الأرصدة الافتتاحية')),
          actions: [
            IconButton(
                onPressed: _loading ? null : () => _load(),
                icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        body: _loading && data == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  // Wrap مش Row: زرار التاريخ + شارة القيد الموجود أوسع من
                  // شاشة 412px وبتعمل overflow أفقي.
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _asOf,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2100),
                          );
                          if (picked != null) {
                            setState(() => _asOf = picked);
                            await _load();
                          }
                        },
                        icon: const Icon(Icons.event_rounded, size: 18),
                        label: Text('${tr('تاريخ الافتتاح')} $_date'),
                      ),
                      if (data?.hasPosted == true)
                        InfoPill(
                          text: trf('قيد افتتاحي موجود: {code}', {
                            'code': (data?.posted?.code ?? '').isEmpty ? '—' : data!.posted!.code,
                          }),
                          color: PharmColors.warnOf(context),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _inputsCard(),
                  if (_error != null) ErrorBanner(_error!),
                  if (_notice != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(_notice!,
                          style: TextStyle(color: PharmColors.primaryOf(context), fontSize: 12)),
                    ),
                  if (data != null) ...[
                    const SizedBox(height: 4),
                    _proposedCard(data),
                    if (data.details.isNotEmpty) _detailCard(data),
                    if (data.noCostItems.isNotEmpty) _noCostCard(data),
                  ],
                  const SizedBox(height: 12),
                  PrimaryButton(
                    label: tr('ترحيل قيد الافتتاح'),
                    icon: Icons.post_add_rounded,
                    onPressed: _busy ? null : () => _post(),
                  ),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(minHeight: 3),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    tr('إنت بتدخل النقدية والبنك بس. المخزون والعملاء والموردين والفرق على 3010 السيرفر بيحسبهم من الدفاتر.'),
                    style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context), height: 1.6),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _inputsCard() {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cashCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: InputDecoration(labelText: tr('النقدية في الدرج'), isDense: true),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _bankCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: InputDecoration(labelText: tr('رصيد البنك والمحافظ'), isDense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _loading ? null : () => _load(),
              icon: const Icon(Icons.calculate_outlined, size: 18),
              label: Text(tr('احسب المقترح بالأرقام دي')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _proposedCard(OpeningBalances data) {
    return PharmCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('القيد المقترح'),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
              ),
              if (data.equity != null)
                InfoPill(text: trf('رأس المال {amount}', {'amount': _money(data.equity)}),
                    color: PharmColors.primaryOf(context)),
            ],
          ),
          const SizedBox(height: 8),
          if (data.proposed.isEmpty)
            Text(tr('مفيش فروق تتقيد — الأرصدة مطابقة للدفاتر.'),
                style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context)))
          else ...[
            _row(tr('الحساب'), tr('مدين'), tr('دائن'), header: true),
            for (final line in data.proposed)
              _row('${line.code} · ${line.name}', _money(line.debit), _money(line.credit)),
            const Divider(height: 18),
            _row(tr('الإجمالي'), _money(data.totalDebit), _money(data.totalCredit), bold: true),
          ],
        ],
      ),
    );
  }

  Widget _row(String a, String b, String c, {bool header = false, bool bold = false}) {
    final style = TextStyle(
      fontSize: header ? 11 : 12.5,
      fontWeight: header || bold ? FontWeight.w800 : FontWeight.w600,
      color: header ? PharmColors.mutedOf(context) : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text(a, style: style)),
          Expanded(
            child: Text(b, textAlign: TextAlign.end, style: style, textDirection: TextDirection.ltr),
          ),
          Expanded(
            child: Text(c, textAlign: TextAlign.end, style: style, textDirection: TextDirection.ltr),
          ),
        ],
      ),
    );
  }

  Widget _detailCard(OpeningBalances data) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('التفاصيل من السيرفر'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            _row(tr('البند'), tr('المعدود'), tr('الدفاتر'), header: true),
            for (final d in data.details)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                        flex: 4,
                        child: Text(_detailLabel(d.key),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
                    Expanded(
                        child: Text(_money(d.counted),
                            textAlign: TextAlign.end,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 12))),
                    Expanded(
                        child: Text(_money(d.ledger),
                            textAlign: TextAlign.end,
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 12))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _noCostCard(OpeningBalances data) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 18, color: PharmColors.warnOf(context)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    trf('{n} صنف بلا تكلفة — قيمة المخزون بتاعتهم محسوبة صفر', {'n': '${data.noCostItems.length}'}),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final item in data.noCostItems.take(20))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                        child: Text(item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12))),
                    Text(item.qty.toStringAsFixed(2),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                  ],
                ),
              ),
            if (data.noCostItems.length > 20)
              Text(tr('وفيه أصناف تانية…'),
                  style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
          ],
        ),
      ),
    );
  }
}