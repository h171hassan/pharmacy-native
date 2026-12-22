import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/print_service.dart';
import '../../data/receipt.dart';
import '../../data/storage.dart';
import '../../widgets/common.dart';

/// إعدادات الطباعة: اختيار النوع والجهاز + تجربة طباعة.
class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key, required this.settings, this.onSystemText});

  final AppSettings settings;
  final Future<void> Function(String text)? onSystemText;

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> {
  static const _bridge = PrinterPlatformBridge();

  late String _kind = widget.settings.printerKind;
  late final _host = TextEditingController(text: widget.settings.printerHost);
  late final _port = TextEditingController(text: '${widget.settings.printerPort}');
  String _address = '';
  int _usbId = 0;
  List<Map<String, String>> _bluetooth = const [];
  List<Map<String, String>> _usb = const [];
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _address = widget.settings.printerAddress;
    _usbId = widget.settings.printerUsbId;
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _loadDevices(String kind) async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      if (kind == 'bluetooth') {
        final list = await _bridge.bluetoothDevices();
        if (mounted) setState(() => _bluetooth = list);
      } else if (kind == 'usb') {
        final list = await _bridge.usbDevices();
        if (mounted) setState(() => _usb = list);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    await widget.settings.savePrinter(
      kind: _kind,
      host: _host.text,
      port: int.tryParse(_port.text.trim()) ?? 9100,
      address: _address,
      usbId: _usbId,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('اتحفظت إعدادات الطباعة')));
    setState(() {});
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = PrintService(widget.settings, onSystemText: widget.onSystemText);
      await service.print(service.sampleReceipt());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('اتبعثت للطباعة — ${service.label}')));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذرت الطباعة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعدادات الطباعة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('نوع الطباعة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 10),
                for (final option in const [
                  ('system', 'طباعة عادية (PDF/نظام)', Icons.print_outlined),
                  ('network', 'طابعة حرارية على الشبكة', Icons.router_outlined),
                  ('bluetooth', 'طابعة حرارية بلوتوث', Icons.bluetooth),
                  ('usb', 'طابعة حرارية USB', Icons.usb),
                ])
                  RadioListTile<String>(
                    value: option.$1,
                    groupValue: _kind,
                    onChanged: (v) {
                      setState(() => _kind = v ?? 'system');
                      if (v == 'bluetooth' || v == 'usb') _loadDevices(v!);
                    },
                    title: Row(
                      children: [
                        Icon(option.$3, size: 18, color: PharmColors.primary),
                        const SizedBox(width: 8),
                        Text(option.$2, style: const TextStyle(fontSize: 13.5)),
                      ],
                    ),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_kind == 'network')
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const FieldLabel('عنوان الطابعة (IP)'),
                  TextField(
                    controller: _host,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(hintText: '192.168.1.50'),
                  ),
                  const SizedBox(height: 10),
                  const FieldLabel('البورت'),
                  TextField(
                    controller: _port,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(hintText: '9100'),
                  ),
                ],
              ),
            ),
          if (_kind == 'bluetooth')
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Text('الأجهزة المقترنة', style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton(onPressed: () => _loadDevices('bluetooth'), child: const Text('تحديث')),
                    ],
                  ),
                  if (_bluetooth.isEmpty)
                    const Text('مفيش أجهزة — اقترن بالطابعة من إعدادات البلوتوث الأول.',
                        style: TextStyle(color: PharmColors.muted, fontSize: 12.5)),
                  for (final d in _bluetooth)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.bluetooth, color: PharmColors.primary, size: 18),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontSize: 13)),
                      subtitle: Text(d['address'] ?? '', style: const TextStyle(fontSize: 11)),
                      trailing: _address == d['address']
                          ? const Icon(Icons.check_circle, color: PharmColors.primary)
                          : null,
                      onTap: () => setState(() => _address = d['address'] ?? ''),
                    ),
                ],
              ),
            ),
          if (_kind == 'usb')
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Text('أجهزة USB', style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton(onPressed: () => _loadDevices('usb'), child: const Text('تحديث')),
                    ],
                  ),
                  if (_usb.isEmpty)
                    const Text('مفيش أجهزة USB موصولة.', style: TextStyle(color: PharmColors.muted, fontSize: 12.5)),
                  for (final d in _usb)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.usb, color: PharmColors.primary, size: 18),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontSize: 13)),
                      trailing: _usbId.toString() == d['deviceId']
                          ? const Icon(Icons.check_circle, color: PharmColors.primary)
                          : null,
                      onTap: () => setState(() => _usbId = int.tryParse(d['deviceId'] ?? '') ?? 0),
                    ),
                ],
              ),
            ),
          if (_error != null) ErrorBanner(_error!),
          const SizedBox(height: 14),
          PrimaryButton(label: 'حفظ الإعدادات', icon: Icons.save_outlined, busy: _busy, onPressed: _save),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _test,
            icon: const Icon(Icons.print_rounded),
            label: const Text('تجربة طباعة'),
          ),
          const SizedBox(height: 12),
          const Text(
            'الأذونات (بلوتوث/USB) بتتطلب وقت أول طباعة بس، ومش إلزامية لو مش بتطبع.',
            style: TextStyle(color: PharmColors.muted, fontSize: 11.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
