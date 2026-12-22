import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'api_client.dart';
import '../app/i18n.dart';

/// صف من ملف الاستيراد بعد التحقق.
class ImportRow {
  ImportRow({required this.line, required this.values, this.error = ''});

  /// رقم السطر في الملف (للتقرير).
  final int line;
  final Map<String, String> values;

  /// سبب الرفض (فاضي = صالح).
  String error;

  bool get valid => error.isEmpty;
  String get name => values['name'] ?? '';
  String get barcode => values['barcode'] ?? '';
}

/// نتيجة استيراد الأصناف.
class ImportResult {
  const ImportResult({this.created = 0, this.updated = 0, this.failed = 0, this.errors = const [], this.error = ''});

  final int created;
  final int updated;
  final int failed;
  final List<String> errors;
  final String error;
}

/// استيراد أصناف من ملف إكسل/CSV.
///
/// بيقرا الملف، بيتحقق من كل صف، بيعرض معاينة، وبعد الموافقة بيبعت السطور
/// الصالحة للسيرفر على `/api/import/products` بدفعات ١٠٠ صف.
class ImportService {
  ImportService({this.api});

  ApiClient? api;

  /// أعمدة الملف المتوقعة (نفس أسماء السيرفر).
  static const columns = [
    'name',
    'barcode',
    'active_ingredient',
    'category',
    'form',
    'manufacturer',
    'price_box',
    'price_strip',
    'strips_per_box',
    'min_stock',
    'requires_rx',
    'controlled',
  ];

  static Map<String, String> get columnLabels => {
    'name': tr('الاسم'),
    'barcode': tr('الباركود'),
    'active_ingredient': tr('المادة الفعالة'),
    'category': tr('الفئة'),
    'form': tr('الشكل'),
    'manufacturer': tr('الشركة'),
    'price_box': tr('سعر العلبة'),
    'price_strip': tr('سعر الشريط'),
    'strips_per_box': tr('شرائط في العلبة'),
    'min_stock': tr('حد الطلب'),
    'requires_rx': tr('يحتاج روشتة'),
    'controlled': tr('مراقب'),
  };

  /// قالب CSV جاهز بنفس أسماء الأعمدة.
  static String template() {
    final b = StringBuffer()..writeln(columns.join(','));
    // i18n-ignore: بيانات نموذجية في قالب CSV — بتفضل عربي زي ما هي.
    b.writeln('أوجمنتين 1جم 14 قرص,,أموكسيسيلين,مضاد حيوي,أقراص,,210.00,15.00,14,10,0,0'); // i18n-ignore
    b.writeln('بانادول 24 قرص,,باراسيتامول,مسكن,أقراص,,60.00,5.00,12,6,0,0'); // i18n-ignore
    return b.toString();
  }

  /// بيقرا الملف (xlsx أو csv) ويرجّع الصفوف مع التحقق.
  Future<List<ImportRow>> parse(Uint8List bytes, String fileName) async {
    final lower = fileName.toLowerCase();
    final rows = <ImportRow>[];
    if (lower.endsWith('.xlsx') || lower.endsWith('.xls')) {
      final excel = Excel.decodeBytes(bytes);
      for (final table in excel.tables.keys) {
        final sheet = excel.tables[table];
        if (sheet == null || sheet.rows.isEmpty) continue;
        final header = sheet.rows.first
            .map((c) => (c?.value?.toString() ?? '').trim().toLowerCase())
            .toList();
        for (var i = 1; i < sheet.rows.length; i++) {
          final cells = sheet.rows[i];
          final values = <String, String>{};
          for (var c = 0; c < header.length && c < cells.length; c++) {
            final key = header[c];
            if (key.isEmpty) continue;
            values[key] = (cells[c]?.value?.toString() ?? '').trim();
          }
          rows.add(ImportRow(line: i + 1, values: values));
        }
        break;
      }
    } else {
      final text = utf8.decode(bytes, allowMalformed: true);
      final lines = const LineSplitter().convert(text).where((l) => l.trim().isNotEmpty).toList();
      if (lines.isEmpty) return rows;
      final header = lines.first.split(',').map((h) => h.trim().toLowerCase()).toList();
      for (var i = 1; i < lines.length; i++) {
        final cells = lines[i].split(',');
        final values = <String, String>{};
        for (var c = 0; c < header.length && c < cells.length; c++) {
          values[header[c]] = cells[c].trim();
        }
        rows.add(ImportRow(line: i + 1, values: values));
      }
    }
    _validate(rows);
    return rows;
  }

  /// التحقق: الاسم مطلوب، السعر لازم يكون أكبر من صفر، والباركود ما يتكررش.
  void _validate(List<ImportRow> rows) {
    final seenBarcodes = <String, int>{};
    for (final row in rows) {
      final problems = <String>[];
      if (row.name.isEmpty) problems.add(tr('الاسم فاضي'));
      final box = double.tryParse(row.values['price_box'] ?? '');
      final strip = double.tryParse(row.values['price_strip'] ?? '');
      if ((box == null || box <= 0) && (strip == null || strip <= 0)) {
        problems.add(tr('السعر صفر أو مش رقم'));
      }
      final barcode = row.barcode;
      if (barcode.isNotEmpty) {
        if (seenBarcodes.containsKey(barcode)) {
          problems.add(
              trf('باركود مكرر في الملف (سطر {line})', {'line': seenBarcodes[barcode]}));
        } else {
          seenBarcodes[barcode] = row.line;
        }
      }
      row.error = problems.join(' · ');
    }
  }

  /// بيرفع الصفوف الصالحة بدفعات ١٠٠ صف.
  Future<ImportResult> upload(List<ImportRow> rows, {void Function(int done, int total)? onProgress}) async {
    final valid = rows.where((r) => r.valid).toList();
    if (valid.isEmpty) {
      return ImportResult(failed: rows.length, errors: [tr('مفيش صفوف صالحة')]);
    }
    final client = api ?? await ApiClient.fromSettings();
    var created = 0;
    var updated = 0;
    final errors = <String>[];
    const batchSize = 100;
    for (var start = 0; start < valid.length; start += batchSize) {
      final batch = valid.skip(start).take(batchSize).toList();
      final csv = StringBuffer()..writeln(columns.join(','));
      for (final row in batch) {
        csv.writeln(columns.map((c) => _escape(row.values[c] ?? '')).join(','));
      }
      try {
        final res = await client.raw('POST', '/api/import/products', body: {'csv': csv.toString()});
        created += (res['created'] as num?)?.toInt() ?? 0;
        updated += (res['updated'] as num?)?.toInt() ?? 0;
        final batchErrors = (res['errors'] as List?) ?? const [];
        for (final e in batchErrors) {
          errors.add('$e');
        }
      } catch (e) {
        errors.add(trf('الدفعة من السطر {line}: {error}',
            {'line': batch.first.line, 'error': e}));
      }
      onProgress?.call(start + batch.length, valid.length);
    }
    return ImportResult(
      created: created,
      updated: updated,
      failed: rows.length - valid.length + errors.length,
      errors: errors,
    );
  }

  static String _escape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
