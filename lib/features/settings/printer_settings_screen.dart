import '../../app/i18n.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../data/windows_print.dart';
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
  List<String> _winPrinters = const [];
  late String _printerName = widget.settings.printerName;
  late bool _raster = widget.settings.printerRaster;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _address = widget.settings.printerAddress;
    _usbId = widget.settings.printerUsbId;
    // تعرّف تلقائي على الطابعات المتاحة أول ما الشاشة تفتح.
    WidgetsBinding.instance.addPostFrameCallback((_) => _detectAll(autoPick: true));
  }

  /// أنواع الطابعات المتاحة على الجهاز: بلوتوث مقترن، USB، وطابعات ويندوز.
  /// لو مفيش طابعة متظبطة، بختار أول واحدة متاحة تلقائيًا.
  Future<void> _detectAll({bool autoPick = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bt = Platform.isAndroid || Platform.isIOS ? await _bridge.bluetoothDevices() : const <Map<String, String>>[];
      final usb = Platform.isAndroid ? await _bridge.usbDevices() : const <Map<String, String>>[];
      final win = Platform.isWindows ? await WindowsPrinter.listPrinters() : const <String>[];
      if (!mounted) return;
      setState(() {
        _bluetooth = bt;
        _usb = usb;
        _winPrinters = win;
        final unset = _kind.trim().isEmpty || (_kind == 'system' && autoPick);
        if (unset) {
          if (bt.isNotEmpty) {
            _kind = 'bluetooth';
            _address = bt.first['address'] ?? '';
          } else if (usb.isNotEmpty) {
            _kind = 'usb';
            _usbId = int.tryParse(usb.first['deviceId'] ?? '') ?? 0;
          } else if (win.isNotEmpty) {
            _kind = 'windows';
            _printerName = win.first;
          }
        }
      });
      if (autoPick && _kind != 'system') await _save();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// قايمة الطابعات المكتشفة — ضغطة واحدة بتختارها وتحفظ.
  Widget _detectedList() {
    final tiles = <Widget>[
      for (final d in _bluetooth)
        _deviceTile(
          icon: Icons.bluetooth_rounded,
          title: d['name'] ?? '',
          subtitle: d['address'] ?? '',
          selected: _kind == 'bluetooth' && _address == (d['address'] ?? ''),
          onTap: () => setState(() {
            _kind = 'bluetooth';
            _address = d['address'] ?? '';
          }),
        ),
      for (final d in _usb)
        _deviceTile(
          icon: Icons.usb_rounded,
          title: d['name'] ?? '',
          subtitle: 'USB · ${d['deviceId'] ?? ''}',
          selected: _kind == 'usb' && _usbId == (int.tryParse(d['deviceId'] ?? '') ?? 0),
          onTap: () => setState(() {
            _kind = 'usb';
            _usbId = int.tryParse(d['deviceId'] ?? '') ?? 0;
          }),
        ),
      for (final name in _winPrinters)
        _deviceTile(
          icon: Icons.print_rounded,
          title: name,
          subtitle: tr('طابعة ويندوز مثبتة'),
          selected: _kind == 'windows' && _printerName == name,
          onTap: () => setState(() {
            _kind = 'windows';
            _printerName = name;
          }),
        ),
    ];
    if (tiles.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          tr('مفيش طابعة متصلة — شغّل الطابعة واقترن بيها، أو استخدم «طباعة من النظام».'),
          style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context)),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: tiles);
  }

  Widget _deviceTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? PharmColors.primaryOf(context).withValues(alpha: 0.08) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? PharmColors.primaryOf(context) : PharmColors.lineOf(context)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: selected ? PharmColors.primaryOf(context) : PharmColors.mutedOf(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title.isEmpty ? tr('طابعة') : title,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    if (subtitle.isNotEmpty)
                      Text(subtitle, style: TextStyle(fontSize: 11, color: PharmColors.mutedOf(context))),
                  ],
                ),
              ),
              if (selected) Icon(Icons.check_circle_rounded, size: 18, color: PharmColors.primaryOf(context)),
            ],
          ),
        ),
      );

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
      } else if (kind == 'windows') {
        final list = await WindowsPrinter.listPrinters();
        if (mounted) {
          setState(() {
            _winPrinters = list;
            if (_printerName.isEmpty && list.isNotEmpty) _printerName = list.first;
          });
        }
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
      name: _printerName,
      raster: _raster,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('اتحفظت إعدادات الطباعة'))));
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(trf('اتبعثت للطباعة — {printer}', {'printer': service.label}))));
      }
    } catch (e) {
      if (mounted) setState(() => _error = trf('تعذرت الطباعة: {error}', {'error': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('إعدادات الطباعة'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(tr('الطابعات المتاحة'),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : () => _detectAll(),
                      icon: _busy
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(tr('اكتشاف تلقائي'), style: const TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                _detectedList(),
                const SizedBox(height: 14),
                Text(tr('نوع الطباعة'), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 10),
                for (final option in [
                  ('system', tr('طباعة عادية (PDF/نظام)'), Icons.print_outlined),
                  ('network', tr('طابعة حرارية على الشبكة'), Icons.router_outlined),
                  ('bluetooth', tr('طابعة حرارية بلوتوث'), Icons.bluetooth),
                  ('usb', tr('طابعة حرارية USB'), Icons.usb),
                  if (Platform.isWindows)
                    ('windows', tr('طابعة ويندوز مثبتة (خام ESC/POS)'), Icons.desktop_windows_outlined),
                ])
                  RadioListTile<String>(
                    value: option.$1,
                    groupValue: _kind,
                    onChanged: (v) {
                      setState(() => _kind = v ?? 'system');
                      if (v == 'bluetooth' || v == 'usb' || v == 'windows') _loadDevices(v!);
                    },
                    title: Row(
                      children: [
                        Icon(option.$3, size: 18, color: PharmColors.primaryOf(context)),
                        const SizedBox(width: 8),
                        // Expanded: أسماء أنواع الطباعة أطول من شاشة 360px
                        // وكانت بتعمل overflow جوه RadioListTile.
                        Expanded(
                          child: Text(option.$2,
                              style: const TextStyle(fontSize: 13.5),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                        ),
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
                  FieldLabel(tr('عنوان الطابعة (IP)')),
                  TextField(
                    controller: _host,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(hintText: '192.168.1.50'),
                  ),
                  const SizedBox(height: 10),
                  FieldLabel(tr('البورت')),
                  TextField(
                    controller: _port,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(hintText: '9100'),
                  ),
                ],
              ),
            ),
          if (_kind == 'windows')
            PharmCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(tr('طابعة ويندوز'), style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton(onPressed: () => _loadDevices('windows'), child: Text(tr('تحديث القائمة'))),
                    ],
                  ),
                  if (_winPrinters.isEmpty)
                    Text(tr('مفيش طابعات. ثبّت الطابعة من إعدادات ويندوز الأول.'),
                        style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5))
                  else
                    DropdownButtonFormField<String>(
                      initialValue: _winPrinters.contains(_printerName) ? _printerName : _winPrinters.first,
                      decoration: InputDecoration(labelText: tr('اسم الطابعة'), isDense: true),
                      items: [
                        for (final name in _winPrinters)
                          DropdownMenuItem(value: name, child: Text(name, style: const TextStyle(fontSize: 13))),
                      ],
                      onChanged: (v) => setState(() => _printerName = v ?? ''),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    tr('الطباعة بتتبعت خام (RAW) للطابعة، زي برامج الكاشير على ويندوز. مناسبة للطابعات الحرارية الموصولة USB أو المشتركة على الجهاز.'),
                    style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5, height: 1.5),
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
                      Text(tr('الأجهزة المقترنة'), style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton(onPressed: () => _loadDevices('bluetooth'), child: Text(tr('تحديث'))),
                    ],
                  ),
                  if (_bluetooth.isEmpty)
                    Text(tr('مفيش أجهزة. اقترن بالطابعة من إعدادات البلوتوث الأول.'),
                        style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
                  for (final d in _bluetooth)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.bluetooth, color: PharmColors.primaryOf(context), size: 18),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontSize: 13)),
                      subtitle: Text(d['address'] ?? '', style: const TextStyle(fontSize: 11)),
                      trailing: _address == d['address']
                          ? Icon(Icons.check_circle, color: PharmColors.primaryOf(context))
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
                      Text(tr('أجهزة USB'), style: TextStyle(fontWeight: FontWeight.w700)),
                      const Spacer(),
                      TextButton(onPressed: () => _loadDevices('usb'), child: Text(tr('تحديث'))),
                    ],
                  ),
                  if (_usb.isEmpty)
                    Text(tr('مفيش أجهزة USB موصولة.'),
                        style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 12.5)),
                  for (final d in _usb)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.usb, color: PharmColors.primaryOf(context), size: 18),
                      title: Text(d['name'] ?? '', style: const TextStyle(fontSize: 13)),
                      trailing: _usbId.toString() == d['deviceId']
                          ? Icon(Icons.check_circle, color: PharmColors.primaryOf(context))
                          : null,
                      onTap: () => setState(() => _usbId = int.tryParse(d['deviceId'] ?? '') ?? 0),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          PharmCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _raster,
                  onChanged: (v) => setState(() => _raster = v),
                  title: Text(tr('طباعة الإيصال كصورة'), style: TextStyle(fontSize: 13.5)),
                  subtitle: Text(
                    tr('فعّلها لو الحروف العربية طلعت رموز على الطابعة الحرارية. الإيصال بيتطبع كصورة، أبطأ شوية بس مضمون.'),
                    style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context), height: 1.5),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ErrorBanner(_error!),
          const SizedBox(height: 14),
          PrimaryButton(
              label: tr('حفظ الإعدادات'), icon: Icons.save_outlined, busy: _busy, onPressed: _save),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : _test,
            icon: const Icon(Icons.print_rounded),
            label: Text(tr('تجربة طباعة')),
          ),
          const SizedBox(height: 12),
          Text(
            tr('الأذونات (بلوتوث/USB) بتتطلب وقت أول طباعة بس، ومش إلزامية لو مش بتطبع.'),
            style: TextStyle(color: PharmColors.mutedOf(context), fontSize: 11.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
