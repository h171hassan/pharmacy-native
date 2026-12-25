import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../app/i18n.dart';
import '../../app/theme.dart';
import '../../data/api_client.dart';
import '../../data/import_service.dart';
import '../../widgets/common.dart';

/// استيراد أصناف من ملف إكسل/CSV: اختيار الملف → معاينة → رفع بدفعات → تقرير.
class ImportProductsScreen extends StatefulWidget {
  const ImportProductsScreen({super.key, this.api, this.service, this.picker, this.autoPick = false});

  final ApiClient? api;
  final ImportService? service;

  /// للاختبارات: بديل عن file_picker (بيرجّع اسم الملف وبايتاته).
  final Future<({String name, Uint8List bytes})?> Function()? picker;

  /// يفتح مستعرض الملفات أول ما الشاشة تفتح.
  final bool autoPick;

  @override
  State<ImportProductsScreen> createState() => _ImportProductsScreenState();
}

class _ImportProductsScreenState extends State<ImportProductsScreen> {
  late final ImportService _service = widget.service ?? ImportService(api: widget.api);
  List<ImportRow> _rows = const [];
  String _fileName = '';
  bool _busy = false;
  int _done = 0;
  int _total = 0;
  ImportResult? _result;
  String? _error;

  int get _valid => _rows.where((r) => r.valid).length;
  int get _invalid => _rows.length - _valid;

  @override
  void initState() {
    super.initState();
    if (widget.autoPick) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pick());
    }
  }

  /// اختيار الملف: file_picker على الجهاز، أو البديل المحقون في الاختبارات.
  Future<({String name, Uint8List bytes})?> _chooseFile() async {
    if (widget.picker != null) return widget.picker!();
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'xls', 'csv'],
    );
    if (picked.isEmpty) return null;
    final file = picked.first;
    return (name: file.name, bytes: await file.xFile.readAsBytes());
  }

  Future<void> _pick() async {
    setState(() {
      _error = null;
      _result = null;
    });
    try {
      final chosen = await _chooseFile();
      if (chosen == null) return;
      final bytes = chosen.bytes;
      final name = chosen.name;
      final rows = await _service.parse(bytes, name);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _fileName = name;
        _error = null;
      });
    } on ImportException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '${tr('مش قادر أقرا الملف')}: $e');
    }
  }

  Future<void> _upload() async {
    setState(() {
      _busy = true;
      _error = null;
      _done = 0;
      _total = _valid;
    });
    try {
      final result = await _service.upload(_rows, onProgress: (done, total) {
        if (mounted) setState(() => _done = done);
      });
      if (!mounted) return;
      setState(() {
        _busy = false;
        _result = result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _downloadTemplate() async {
    final text = ImportService.template();
    final dir = Directory.systemTemp;
    final file = File(p.join(dir.path, tr('قالب_استيراد_الأصناف.csv')));
    await file.writeAsString(text);
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: tr('قالب استيراد الأصناف')));
  }

  Future<void> _shareErrors() async {
    final result = _result;
    if (result == null) return;
    final b = StringBuffer('${tr('تقرير استيراد الأصناف')}\n')
      ..writeln('${tr('نجح')}: ${result.created + result.updated} · ${tr('فشل')}: ${result.failed}\n');
    for (final row in _rows.where((r) => !r.valid)) {
      b.writeln('${tr('سطر')} ${row.line}: ${row.name.isEmpty ? '—' : row.name} — ${row.error}');
    }
    for (final e in result.errors) {
      b.writeln(e);
    }
    final file = File(p.join(Directory.systemTemp.path, tr('تقرير_أخطاء_الاستيراد.txt')));
    await file.writeAsString(b.toString());
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], text: tr('تقرير أخطاء الاستيراد')));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('استيراد أصناف من إكسل')),
          actions: [
            IconButton(
              tooltip: tr('تنزيل القالب'),
              onPressed: _downloadTemplate,
              icon: const Icon(Icons.download_rounded),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            PharmCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('الملف يقبل xlsx أو csv — أول سطر عناوين بنفس الأعمدة: '
                        'name, barcode, active_ingredient, category, form, manufacturer, '
                        'price_box, price_strip, strips_per_box, min_stock, requires_rx, controlled'),
                    style: TextStyle(fontSize: 12, color: PharmColors.mutedOf(context), height: 1.6),
                  ),
                  const SizedBox(height: 10),
                  // على العروض الضيقة الأزرار بتنزل سطر تحت بعضها بدل ما تتراكب.
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : _pick,
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: Text(tr('اختيار ملف')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _downloadTemplate,
                        icon: const Icon(Icons.description_outlined, size: 18),
                        label: Text(tr('تنزيل قالب')),
                      ),
                    ],
                  ),
                  if (_fileName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('$_fileName · ${_rows.length} ${tr('صف')}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorBanner(_error!),
            ],
            if (_rows.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Text('${tr('صالح')}: $_valid', style: TextStyle(color: PharmColors.primaryOf(context), fontWeight: FontWeight.w700)),
                  const SizedBox(width: 12),
                  Text('${tr('مرفوض')}: $_invalid', style: TextStyle(color: PharmColors.dangerOf(context), fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 8),
              for (final row in _rows.take(50)) _rowTile(row),
              if (_rows.length > 50)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${tr('وباقي')} ${_rows.length - 50} ${tr('صف')}…',
                      style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                ),
              const SizedBox(height: 12),
              if (_busy)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(value: _total == 0 ? null : _done / _total),
                    SizedBox(height: 6),
                    Text('${tr('بيترفع')} $_done / $_total',
                        style: TextStyle(fontSize: 11.5, color: PharmColors.mutedOf(context))),
                  ],
                )
              else
                FilledButton.icon(
                  onPressed: _valid == 0 ? null : _upload,
                  icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                  label: Text('${tr('إضافة')} $_valid ${tr('صنف')}'),
                ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 16),
              PharmCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('نتيجة الاستيراد'), style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text('${tr('جديد')}: ${_result!.created} · ${tr('محدّث')}: ${_result!.updated} · '
                        '${tr('فشل')}: ${_result!.failed}',
                        style: const TextStyle(fontSize: 12.5)),
                    if (_result!.errors.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      for (final e in _result!.errors.take(10))
                        Text('• $e', style: TextStyle(fontSize: 11.5, color: PharmColors.dangerOf(context))),
                    ],
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _shareErrors,
                      icon: const Icon(Icons.share_outlined, size: 18),
                      label: Text(tr('مشاركة تقرير الأخطاء')),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _rowTile(ImportRow row) {
    final ok = row.valid;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: ok ? PharmColors.primaryOf(context).withValues(alpha: 0.05) : PharmColors.dangerOf(context).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ok ? PharmColors.lineOf(context) : PharmColors.dangerOf(context).withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.name.isEmpty ? tr('(بدون اسم)') : row.name,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text(
                  '${tr('سطر')} ${row.line}'
                  '${row.barcode.isEmpty ? '' : ' · ${row.barcode}'}'
                  '${ok ? '' : ' · ${row.error}'}',
                  style: TextStyle(fontSize: 11, color: ok ? PharmColors.mutedOf(context) : PharmColors.dangerOf(context)),
                ),
              ],
            ),
          ),
          Icon(ok ? Icons.check_circle_outline : Icons.error_outline,
              size: 18, color: ok ? PharmColors.primaryOf(context) : PharmColors.dangerOf(context)),
        ],
      ),
    );
  }
}
