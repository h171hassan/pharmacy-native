import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/product_repository.dart';
import '../../data/receipt.dart';
import '../../data/storage.dart';
import '../../data/windows_print.dart';
import '../../widgets/common.dart';

/// إعدادات قارئ الباركود: نوع التوصيل، تعريف القارئ، واختبار قراءة حقيقي.
///
/// القارئ اللي بيشتغل زي الكيبورد (USB/بلوتوث HID) مفيش له تعريف في النظام —
/// بيكتب في خانة البحث على طول. اللي على الشبكة بيتقرا على host:port.
class BarcodeSettingsScreen extends StatefulWidget {
  const BarcodeSettingsScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<BarcodeSettingsScreen> createState() => _BarcodeSettingsScreenState();
}

class _BarcodeSettingsScreenState extends State<BarcodeSettingsScreen> {
  static const _bridge = PrinterPlatformBridge();

  late String _kind = widget.settings.barcodeKind;
  late final _host = TextEditingController(text: widget.settings.barcodeHost);
  late final _port = TextEditingController(text: '${widget.settings.barcodePort}');
  late final _name = TextEditingController(text: widget.settings.barcodeName);
  late bool _enter = widget.settings.barcodeEnter;

  final _test = TextEditingController();
  final _testFocus = FocusNode();

  List<Map<String, String>> _devices = const [];
  bool _busy = false;
  String? _error;

  /// نتيجة آخر اختبار قراءة — بتظهر في الشاشة (مفيش سكوت).
  String? _testResult;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _detect());
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _name.dispose();
    _test.dispose();
    _testFocus.dispose();
    super.dispose();
  }

  /// الأجهزة المتصلة اللي ممكن تكون القارئ (بلوتوث مقترن / USB / ويندوز).
  Future<void> _detect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final devices = <Map<String, String>>[];
      if (Platform.isAndroid || Platform.isIOS) {
        devices.addAll(await _bridge.bluetoothDevices());
        if (Platform.isAndroid) devices.addAll(await _bridge.usbDevices());
      }
      if (Platform.isWindows) {
        final names = await WindowsPrinter.listPrinters();
        devices.addAll([
          for (final n in names) {'name': n, 'address': ''}
        ]);
      }
      if (!mounted) return;
      setState(() => _devices = devices);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    await widget.settings.saveBarcode(
      kind: _kind,
      host: _host.text,
      port: int.tryParse(_port.text.trim()) ?? 9101,
      name: _name.text,
      enter: _enter,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('اتحفظت إعدادات القارئ'))));
  }

  /// اختبار القراءة: الكود بيتقرا فعلًا في النظام وبيتدور عليه في الأصناف.
  Future<void> _runTest() async {
    final code = _test.text.trim();
    if (code.isEmpty) {
      setState(() {
        _testOk = false;
        _testResult = tr('امسح باركود في الخانة الأول');
      });
      return;
    }
    setState(() => _busy = true);
    try {
      final repo = ProductRepository();
      final product = await repo.byBarcode(code);
      if (!mounted) return;
      setState(() {
        _testOk = product != null;
        _testResult = product == null
            ? trf('الكود اتقرا ({code}) — مفيش صنف بالباركود ده', {'code': code})
            : trf('الكود اتقرا ({code}) — {name} · متاح {qty}',
                {'code': code, 'name': product.name, 'qty': product.stockStrips.toStringAsFixed(0)});
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _testOk = false;
          _testResult = trf('الاختبار فشل: {error}', {'error': '$e'});
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      _testFocus.requestFocus();
      _test.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('ضبط قارئ الباركود'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('نوع توصيل القارئ'),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final option in [
                      ('keyboard', tr('USB / بلوتوث (كيبورد)')),
                      ('network', tr('شبكة (IP)')),
                      ('manual', tr('إدخال يدوي')),
                    ])
                      ChoiceChip(
                        label: Text(option.$2, style: const TextStyle(fontSize: 12)),
                        selected: _kind == option.$1,
                        onSelected: (_) => setState(() => _kind = option.$1),
                      ),
                  ],
                ),
                if (_kind == 'network') ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _host,
                          textDirection: TextDirection.ltr,
                          decoration: InputDecoration(labelText: tr('عنوان القارئ (IP)')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 90,
                        child: TextField(
                          controller: _port,
                          textDirection: TextDirection.ltr,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: tr('البورت')),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('القارئ بيبعت Enter بعد الكود'), style: const TextStyle(fontSize: 13)),
                  subtitle: Text(tr('لو مفعّل، القراءة بتتسجل على طول من غير ما تدوس إدخال.'),
                      style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                  value: _enter,
                  onChanged: (v) => setState(() => _enter = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(tr('تعريف القارئ'),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _detect,
                      icon: _busy
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(tr('اكتشاف تلقائي'), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('اسم أو موديل القارئ')),
                ),
                if (_devices.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final d in _devices.take(6))
                    InkWell(
                      onTap: () => setState(() => _name.text = d['name'] ?? ''),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Icon(Icons.qr_code_scanner_rounded, size: 16, color: PharmColors.primaryOf(context)),
                            const SizedBox(width: 8),
                            Expanded(child: Text(d['name'] ?? '', style: const TextStyle(fontSize: 12.5))),
                            if ((d['address'] ?? '').isNotEmpty)
                              Text(d['address']!, style: TextStyle(fontSize: 10.5, color: PharmColors.mutedOf(context))),
                          ],
                        ),
                      ),
                    ),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(tr('مفيش أجهزة ظاهرة — اقترن بالقارئ أو اكتب موديله.'),
                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_error!, style: TextStyle(fontSize: 11.5, color: PharmColors.dangerOf(context))),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('اختبار القارئ'),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 4),
                Text(tr('امسح أي باركود هنا — لازم الكود يظهر ويتدور عليه في الأصناف.'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                const SizedBox(height: 8),
                TextField(
                  controller: _test,
                  focusNode: _testFocus,
                  autofocus: true,
                  textDirection: TextDirection.ltr,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _runTest(),
                  decoration: InputDecoration(
                    hintText: tr('امسح الباركود هنا'),
                    suffixIcon: IconButton(
                      tooltip: tr('اختبار'),
                      icon: const Icon(Icons.play_arrow_rounded),
                      onPressed: _runTest,
                    ),
                  ),
                ),
                if (_testResult != null)
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: (_testOk ? PharmColors.primaryOf(context) : PharmColors.warnOf(context)).withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: (_testOk ? PharmColors.primaryOf(context) : PharmColors.warnOf(context)).withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      children: [
                        Icon(_testOk ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                            size: 16, color: _testOk ? PharmColors.primaryOf(context) : PharmColors.warnOf(context)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(_testResult!,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: _testOk ? PharmColors.primaryOf(context) : PharmColors.warnOf(context),
                                  fontWeight: FontWeight.w600)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(label: tr('حفظ الإعدادات'), icon: Icons.save_outlined, onPressed: _save),
        ],
      ),
    );
  }
}
