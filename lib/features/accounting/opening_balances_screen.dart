import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/opening_repository.dart';
import '../../widgets/common.dart';

/// الأرصدة الافتتاحية: بتعرض لكل بند (مخزون، عملاء، موردين، خزينة، بنك)
/// القيمة الفعلية ورصيد الدفاتر والفرق اللي هيتقيد، مع سطر موازنة 3010.
///
/// مفيش أي حساب محلي: الأرقام كلها من السيرفر، والتعديل بيتحول له في طلب
/// واحد — ولو فيه قيد افتتاحي موجود السيرفر بيرفض وبنعرض رفضه بالحرف.
class OpeningBalancesScreen extends StatefulWidget {
  const OpeningBalancesScreen({super.key, this.repository});

  final OpeningRepository? repository;

  @override
  State<OpeningBalancesScreen> createState() => _OpeningBalancesScreenState();
}

class _OpeningBalancesScreenState extends State<OpeningBalancesScreen> {
  late final OpeningRepository _repo = widget.repository ?? OpeningRepository();
  late DateTime _asOf = DateTime.now();

  OpeningBalances? _data;
  final Map<String, TextEditingController> _opening = {};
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
    for (final c in _opening.values) {
      c.dispose();
    }
    _cashCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  String get _date => _asOf.toIso8601String().substring(0, 10);

  Future<void> _load({double? cash, double? bank}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repo.fetch(asOf: _date, cash: cash, bank: bank);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        for (final line in data.allLines) {
          _opening.putIfAbsent(
              line.code, () => TextEditingController(text: (line.opening ?? 0).toStringAsFixed(2)));
          _opening[line.code]!.text = (line.opening ?? 0).toStringAsFixed(2);
        }
        if (data.cash != null) _cashCtrl.text = data.cash!.toStringAsFixed(2);
        if (data.bank != null) _bankCtrl.text = data.bank!.toStringAsFixed(2);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  double? _parse(TextEditingController c) {
    final text = c.text.trim();
    if (text.isEmpty) return null;
    return double.tryParse(text.replaceAll(',', ''));
  }

  /// السطور اللي هتتبعت: كل بند برصيد افتتاحي معدّل + سطر الموازنة من السيرفر.
  List<OpeningLine> _linesToPost() {
    final data = _data;
    if (data == null) return const [];
    final lines = <OpeningLine>[];
    for (final line in data.allLines) {
      final edited = _parse(_opening[line.code] ?? TextEditingController());
      lines.add(OpeningLine(
        code: line.code,
        name: line.name,
        kind: line.kind,
        physical: line.physical,
        ledger: line.ledger,
        opening: edited ?? line.opening,
        note: line.note,
      ));
    }
    return lines;
  }

  Future<void> _post({bool replace = false}) async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    final result = await _repo.post(asOf: _date, lines: _linesToPost(), replace: replace);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.ok) {
      setState(() => _notice = trf('اترحّل قيد الافتتاح {code}',
          {'code': result.entryCode.isEmpty ? '' : '· ${result.entryCode}'}));
      await _load();
      return;
    }
    if (result.exists) {
      // رفض واضح + إمكانية الاستبدال بعد تأكيد صريح.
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

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('الأرصدة الافتتاحية')),
          actions: [
            IconButton(onPressed: _loading ? null : () => _load(), icon: const Icon(Icons.refresh_rounded)),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null && data == null
                ? Padding(padding: const EdgeInsets.all(16), child: ErrorBanner(_error!))
                : ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      Row(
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
                          const Spacer(),
                          if (data?.exists == true)
                            InfoPill(text: trf('قيد افتتاحي موجود: {code}', {
                              'code': (data?.entryCode ?? '').isEmpty ? '—' : data!.entryCode,
                            }), color: PharmColors.warn),
                        ],
                      ),
                      Text(
                        tr('كل سطر: القيمة الفعلية (المعدودة) ورصيد الدفاتر والفرق اللي هيتقيد — كلها من السيرفر.'),
                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
                      ),
                      const SizedBox(height: 8),
                      if (_error != null) ErrorBanner(_error!),
                      if (_notice != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(_notice!, style: const TextStyle(color: PharmColors.primary, fontSize: 12)),
                        ),
                      for (final line in data?.allLines ?? const <OpeningLine>[])
                        _lineCard(line),
                      const SizedBox(height: 12),
                      PrimaryButton(
                        label: tr('ترحيل قيد الافتتاح'),
                        icon: Icons.post_add_rounded,
                        onPressed: _busy ? null : () => _post(),
                      ),
                      if (_busy) const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: LinearProgressIndicator(minHeight: 3),
                      ),
                    ],
                  ),
      ),
    );
  }

  Widget _lineCard(OpeningLine line) {
    final isMoney = line.isCashOrBank;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PharmCard(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${line.code} · ${line.name}',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
                if (line.isEquity) InfoPill(text: tr('سطر الموازنة'), color: PharmColors.primary),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _cell(tr('الفعلية'), line.physical),
                _cell(tr('الدفاتر'), line.ledger),
                _cell(tr('الافتتاحي'), line.opening, bold: true),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _opening[line.code],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))],
                    decoration: InputDecoration(
                      labelText: tr('الرصيد الافتتاحي (مدين موجب / دائن سالب)'),
                      isDense: true,
                    ),
                  ),
                ),
                if (isMoney) ...[
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: line.kind == 'cash' ? _cashCtrl : _bankCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                      decoration: InputDecoration(labelText: tr('المعدود'), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: tr('احسب بالمعَدود'),
                    onPressed: () => _load(
                      cash: line.kind == 'cash' ? _parse(_cashCtrl) : null,
                      bank: line.kind == 'bank' ? _parse(_bankCtrl) : null,
                    ),
                    icon: const Icon(Icons.calculate_outlined, size: 20),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cell(String label, double? value, {bool bold = false}) => Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
            Text(value == null ? '—' : value.toStringAsFixed(2),
                style: TextStyle(fontSize: 12.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
          ],
        ),
      );
}
