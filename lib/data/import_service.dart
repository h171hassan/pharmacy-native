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

/// خطأ في الملف نفسه (نوع غير مدعوم/عمود ناقص) — بيظهر للمستخدم بنصه.
class ImportException implements Exception {
  ImportException(this.message);
  final String message;
  @override
  String toString() => message;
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
  ///
  /// النوع بيتحدد من محتوى الملف مش من امتداده: xlsx = ZIP (PK)، وxls القديم
  /// = OLE (D0 CF 11 E0) ومش مدعوم — برسالة واضحة بدل استثناء غامض.
  Future<List<ImportRow>> parse(Uint8List bytes, String fileName) async {
    if (bytes.isEmpty) throw ImportException(tr('الملف فاضي'));
    final lower = fileName.toLowerCase();
    final rows = <ImportRow>[];

    final isZip = bytes.length > 3 && bytes[0] == 0x50 && bytes[1] == 0x4B;
    final isOle = bytes.length > 7 &&
        bytes[0] == 0xD0 && bytes[1] == 0xCF && bytes[2] == 0x11 && bytes[3] == 0xE0;

    if (isOle || (lower.endsWith('.xls') && !isZip)) {
      throw ImportException(tr('صيغة xls القديمة مش مدعومة — افتح الملف في إكسل واحفظه xlsx أو csv'));
    }

    if (isZip || lower.endsWith('.xlsx')) {
      final rows0 = _parseXlsx(bytes);
      rows.addAll(rows0);
    } else if (lower.endsWith('.csv') ||
        lower.endsWith('.txt') ||
        (_looksLikeText(bytes) && _firstLineHasDelimiter(bytes))) {
      rows.addAll(_parseCsv(bytes));
    } else {
      throw ImportException(tr('نوع الملف مش مدعوم — المسموح xlsx أو csv'));
    }

    if (rows.isEmpty) {
      throw ImportException(tr('الملف مفيهوش صفوف بيانات — لازم أول سطر يكون أسماء الأعمدة'));
    }
    _validate(rows);
    return rows;
  }

  /// أول سطر فيه فاصل أعمدة؟ (بيميز CSV بامتداد غلط عن ملف مش مدعوم)
  static bool _firstLineHasDelimiter(Uint8List bytes) {
    final head = utf8.decode(
        bytes.length > 300 ? bytes.sublist(0, 300) : bytes,
        allowMalformed: true);
    final firstLine = head.split('\n').first;
    if (firstLine.startsWith('%PDF')) return false;
    return firstLine.contains(',') || firstLine.contains(';') || firstLine.contains('\t');
  }

  /// هل البايتات نص (CSV) مش ملف ثنائي؟
  static bool _looksLikeText(Uint8List bytes) {
    final sample = bytes.length > 512 ? bytes.sublist(0, 512) : bytes;
    for (final b in sample) {
      if (b == 0) return false;
    }
    return true;
  }

  List<ImportRow> _parseXlsx(Uint8List bytes) {
    final Excel excel;
    try {
      excel = Excel.decodeBytes(bytes);
    } catch (e) {
      throw ImportException(trf('مش قادر أفتح ملف الإكسل ({error})', {'error': '$e'}));
    }
    for (final table in excel.tables.keys) {
      final sheet = excel.tables[table];
      if (sheet == null || sheet.rows.isEmpty) continue;
      final header = _headerOf(sheet.rows.first.map((c) => (c?.value?.toString() ?? '')));
      final rows = <ImportRow>[];
      for (var i = 1; i < sheet.rows.length; i++) {
        final cells = sheet.rows[i];
        final values = <String, String>{};
        for (var c = 0; c < header.length && c < cells.length; c++) {
          final key = header[c];
          if (key.isEmpty) continue;
          values[key] = (cells[c]?.value?.toString() ?? '').trim();
        }
        if (values.values.every((v) => v.isEmpty)) continue; // سطر فاضي
        rows.add(ImportRow(line: i + 1, values: values));
      }
      _requireColumns(header);
      return rows;
    }
    throw ImportException(tr('الملف مفيهوش شيت فيه بيانات'));
  }

  List<ImportRow> _parseCsv(Uint8List bytes) {
    final text = _decodeText(bytes);
    final lines = const LineSplitter().convert(text).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return const [];
    final delimiter = _sniffDelimiter(lines.first);
    final header = _headerOf(_splitCsvLine(lines.first, delimiter));
    _requireColumns(header);
    final rows = <ImportRow>[];
    for (var i = 1; i < lines.length; i++) {
      final cells = _splitCsvLine(lines[i], delimiter);
      final values = <String, String>{};
      for (var c = 0; c < header.length && c < cells.length; c++) {
        if (header[c].isEmpty) continue;
        values[header[c]] = cells[c].trim();
      }
      if (values.values.every((v) => v.isEmpty)) continue;
      rows.add(ImportRow(line: i + 1, values: values));
    }
    return rows;
  }

  /// UTF-8 الأول؛ لو فيه بدائل (نص عربي متكوّد غلط) بنجرّب Latin-1.
  static String _decodeText(Uint8List bytes) {
    final utf8Text = utf8.decode(bytes, allowMalformed: true);
    if (!utf8Text.contains('\uFFFD')) return utf8Text.replaceFirst('\uFEFF', '');
    return latin1.decode(bytes, allowInvalid: true).replaceFirst('\uFEFF', '');
  }

  static String _sniffDelimiter(String headerLine) {
    if (headerLine.contains(';')) return ';';
    if (headerLine.contains('\t')) return '\t';
    return ',';
  }

  /// فاصل CSV مع دعم العلامات المزدوجة.
  static List<String> _splitCsvLine(String line, String delimiter) {
    final out = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
        continue;
      }
      if (!inQuotes && ch == delimiter) {
        out.add(buffer.toString());
        buffer.clear();
        continue;
      }
      buffer.write(ch);
    }
    out.add(buffer.toString());
    return out;
  }

  /// أسماء الأعمدة: بيقبل الإنجليزي والإنجليزي بأحرف كبيرة والمسافات، والعربي كمان.
  List<String> _headerOf(Iterable<String> raw) {
    final labels = columnLabels;
    final arabicToKey = {for (final e in labels.entries) e.value.trim().toLowerCase(): e.key};
    return [
      for (final cell in raw)
        () {
          final clean = cell.replaceFirst('\uFEFF', '').trim().toLowerCase();
          if (clean.isEmpty) return '';
          final normalized = clean.replaceAll(' ', '_');
          if (columns.contains(normalized)) return normalized;
          if (arabicToKey.containsKey(clean)) return arabicToKey[clean]!;
          return normalized;
        }(),
    ];
  }

  /// الأعمدة المطلوبة: الاسم + سعر (علبة أو شريط).
  void _requireColumns(List<String> header) {
    if (!header.contains('name')) {
      throw ImportException(tr('عمود الاسم (name) مش موجود في أول سطر — نزّل القالب واملا الأعمدة زي ما هي'));
    }
    if (!header.contains('price_box') && !header.contains('price_strip')) {
      throw ImportException(tr('لازم عمود سعر (price_box أو price_strip) في أول سطر'));
    }
  }

  /// التحقق: الاسم مطلوب، السعر لازم يكون أكبر من صفر، والباركود ما يتكررش.
  void _validate(List<ImportRow> rows) {
    final seenBarcodes = <String, int>{};
    for (final row in rows) {
      final problems = <String>[];
      if (row.name.isEmpty) problems.add(tr('الاسم فاضي'));
      final box = _parseNum(row.values['price_box']);
      final strip = _parseNum(row.values['price_strip']);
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

  /// رقم من نص ممكن يكون فيه فواصل أو مسافات أو «ج.م».
  static double? _parseNum(String? raw) {
    if (raw == null) return null;
    final clean = raw.replaceAll(RegExp(r'[^0-9.\-]'), '').trim();
    if (clean.isEmpty) return null;
    return double.tryParse(clean);
  }

  /// بيرفع الصفوف الصالحة بدفعات ١٠٠ صف على `/api/import/products`.
  ///
  /// العقد: `{"products":[{"name","barcode","category","form","manufacturer",
  /// "active_ingredient","price_box","price_strip","strips_per_box","min_stock",
  /// "requires_rx","controlled","active"}]}` — أقصى ١٠٠ صنف في الطلب.
  /// الرد: `{ok, mode, received, created, updated, errors:[{index,name,barcode,error}], ok_count}`.
  /// لو المسار مش موجود (404) بنرجع لإنشاء صنف صنف على `POST /api/products`.
  Future<ImportResult> upload(List<ImportRow> rows, {void Function(int done, int total)? onProgress}) async {
    final valid = rows.where((r) => r.valid).toList();
    if (valid.isEmpty) {
      return ImportResult(failed: rows.length, errors: [tr('مفيش صفوف صالحة')]);
    }
    final client = api ?? await ApiClient.fromSettings();
    var created = 0;
    var updated = 0;
    final errors = <String>[];
    var bulkMissing = false;
    const batchSize = 100;
    for (var start = 0; start < valid.length; start += batchSize) {
      final batch = valid.skip(start).take(batchSize).toList();
      if (bulkMissing) {
        await _uploadRowByRow(client, batch, onProgress, start, valid.length,
            onCreated: () => created++, onUpdated: () => updated++, errors: errors);
        continue;
      }
      try {
        final res = await client.raw('POST', '/api/import/products', body: {
          'products': [for (final row in batch) _productBody(row)],
        });
        created += (res['created'] as num?)?.toInt() ?? 0;
        updated += (res['updated'] as num?)?.toInt() ?? 0;
        final batchErrors = (res['errors'] as List?) ?? const [];
        for (final raw in batchErrors) {
          if (raw is Map) {
            // index من السيرفر = ترتيب الصف داخل الطلب (يبدأ من ٠).
            final index = (raw['index'] as num?)?.toInt() ?? -1;
            final line = (index >= 0 && index < batch.length) ? batch[index].line : null;
            final reason = '${raw['error'] ?? ''}'.trim();
            final name = '${raw['name'] ?? ''}'.trim();
            errors.add(line == null
                ? (name.isEmpty ? reason : '$name: $reason')
                : trf('سطر {line}: {error}', {'line': '$line', 'error': name.isEmpty ? reason : '$name — $reason'}));
          } else {
            errors.add('$raw');
          }
        }
      } on ApiException catch (e) {
        if (e.status == 404) {
          bulkMissing = true;
          await _uploadRowByRow(client, batch, onProgress, start, valid.length,
              onCreated: () => created++, onUpdated: () => updated++, errors: errors);
          continue;
        }
        errors.add(trf('الدفعة من السطر {line}: {error}', {'line': batch.first.line, 'error': e.message}));
      } catch (e) {
        errors.add(trf('الدفعة من السطر {line}: {error}', {'line': batch.first.line, 'error': '$e'}));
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

  /// إنشاء صنف صنف على `POST /api/products` (خطة بديلة).
  Future<void> _uploadRowByRow(
    ApiClient client,
    List<ImportRow> batch,
    void Function(int done, int total)? onProgress,
    int start,
    int total, {
    required void Function() onCreated,
    required void Function() onUpdated,
    required List<String> errors,
  }) async {
    for (var i = 0; i < batch.length; i++) {
      final row = batch[i];
      try {
        final res = await client.raw('POST', '/api/products', body: _productBody(row));
        if (res['updated'] == true) {
          onUpdated();
        } else {
          onCreated();
        }
      } catch (e) {
        errors.add(trf('سطر {line}: {error}', {'line': row.line, 'error': '$e'}));
      }
      onProgress?.call(start + i + 1, total);
    }
  }

  /// جسم `POST /api/products` من صف الملف.
  static Map<String, dynamic> _productBody(ImportRow row) {
    final v = row.values;
    double num_(String key) => _parseNum(v[key]) ?? 0;
    int int_(String key) => _parseNum(v[key])?.round() ?? 0;
    return {
      'name': row.name,
      'barcode': row.barcode,
      'category': v['category'] ?? '',
      'form': v['form'] ?? '',
      'manufacturer': v['manufacturer'] ?? '',
      'active_ingredient': v['active_ingredient'] ?? '',
      'price_box': num_('price_box'),
      'price_strip': num_('price_strip'),
      'strips_per_box': int_('strips_per_box') > 0 ? int_('strips_per_box') : 1,
      'min_stock': int_('min_stock'),
      'requires_rx': int_('requires_rx') > 0 ? 1 : 0,
      'controlled': int_('controlled') > 0 ? 1 : 0,
      'active': 1,
    };
  }

}
