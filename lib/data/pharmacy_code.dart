import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'local_db.dart';

/// كود الصيدلية القصير (مثال: `TEST`) — أرقام الفواتير والباركود بيبدأوا بيه.
///
/// الكود بييجي من السيرفر مع حالة الترخيص وبيتخزن محليًا، والعدّاد بتاع
/// الفواتير والباركود محلي لكل صيدلية عشان التوليد يشتغل أوفلاين.
class PharmacyCode {
  PharmacyCode._();

  static const _metaKey = 'pharmacy_code';
  static const _prefixKey = 'barcode_prefix';

  /// الكود الاحتياطي لو السيرفر مش راجع كود (نسخة قديمة/سيرفر قديم).
  static const fallback = 'PH';

  static String? _cached;

  /// الكود الحالي من غير انتظار (لو لسه محمّلش بيرجع الاحتياطي).
  static String get currentSync =>
      (_cached != null && _cached!.isNotEmpty) ? _cached! : fallback;

  /// الكود الحالي — من الذاكرة أو من التخزين المحلي.
  static Future<String> current() async {
    if (_cached != null && _cached!.isNotEmpty) return _cached!;
    final stored = await LocalDb.get(_metaKey);
    final code = normalize(stored);
    if (code.isNotEmpty) {
      _cached = code;
      return code;
    }
    return fallback;
  }

  /// حفظ الكود اللي رجع من السيرفر.
  ///
  /// بيتخزن كمان مربوط بالصيدلية (`pharmacy_code@slug`) عشان كود صيدلية قديمة
  /// ما يفضلش يطلع في فواتير صيدلية تانية بعد تبديل الصيدلية (كان بيطلع MN01
  /// لصيدلية DR: Eman).
  static Future<void> save(String? raw, {String? tenant}) async {
    final code = normalize(raw);
    if (code.isEmpty) return;
    _cached = code;
    try {
      await LocalDb.set(_metaKey, code);
      final slug = (tenant ?? '').trim();
      if (slug.isNotEmpty) await LocalDb.set('$_metaKey@$slug', code);
    } catch (_) {
      // التخزين مش متاح (اختبارات) — الكاش كفاية.
    }
  }

  /// كود مخزون لصيدلية معيّنة (أو null).
  static Future<String?> storedFor(String? tenant) async {
    final slug = (tenant ?? '').trim();
    if (slug.isEmpty) return null;
    final code = normalize(await LocalDb.get('$_metaKey@$slug'));
    return code.isEmpty ? null : code;
  }

  /// للاختبارات: تفريغ الكاش بين قاعدة وقاعدة.
  static void resetForTests() {
    _cached = null;
    _prefixCached = null;
  }

  /// تنضيف الكود: حروف وأرقام إنجليزي كبير، بحد أقصى ١٢ حرف.
  static String normalize(String? raw) {
    if (raw == null) return '';
    final cleaned = raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]+'), '-');
    final trimmed = cleaned.replaceAll(RegExp(r'^-+|-+$'), '');
    return trimmed.length > 12 ? trimmed.substring(0, 12) : trimmed;
  }

  /// رقم فاتورة جديد: `<CODE>-<تسلسل ٦ أرقام>`.
  static Future<String> nextInvoiceNo(DatabaseExecutor txn, {String? code}) =>
      _next(txn, code: code, kind: 'invoice');

  /// بادئة الباركود من السيرفر (أول ٤ أرقام) — بنستخدمها زي ما هي.
  static Future<String> barcodePrefix(DatabaseExecutor txn) async {
    if (_prefixCached != null && _prefixCached!.isNotEmpty) return _prefixCached!;
    try {
      final rows = await txn.query('app_meta',
          columns: ['value'], where: 'key = ?', whereArgs: [_prefixKey], limit: 1);
      final stored = rows.isEmpty ? '' : (rows.first['value'] ?? '').toString().trim();
      if (stored.isNotEmpty) {
        _prefixCached = stored;
        return stored;
      }
    } catch (_) {
      // بنكمل.
    }
    return '';
  }

  static String? _prefixCached;

  /// باركود صنف جديد: بادئة السيرفر + ٦ أرقام محلية، أو `<CODE>-000123` لو
  /// السيرفر مش راجع بادئة.
  static Future<String> nextBarcode(DatabaseExecutor txn, {String? code}) async {
    final prefix = await barcodePrefix(txn);
    if (prefix.isEmpty) return _next(txn, code: code, kind: 'barcode');
    final seqKey = 'barcode_seq_$prefix';
    var seq = int.tryParse(await _metaValue(txn, seqKey) ?? '') ?? 0;
    for (var attempt = 0; attempt < 200; attempt++) {
      seq++;
      final candidate = '$prefix${seq.toString().padLeft(6, '0')}';
      final used = (await txn.query('products',
              columns: ['id'], where: 'barcode = ?', whereArgs: [candidate], limit: 1))
          .isNotEmpty;
      if (used) continue;
      await _metaWrite(txn, seqKey, seq.toString());
      return candidate;
    }
    return '$prefix${DateTime.now().microsecondsSinceEpoch.toString().substring(7)}';
  }

  /// حفظ كود الصيدلية وبادئة الباركود من `/api/context` أو حالة الترخيص.
  static Future<void> saveContext(Map<String, dynamic> json) async {
    final tenant = (json['tenant'] as Map?)?.cast<String, dynamic>() ??
        (json['license'] as Map?)?.cast<String, dynamic>() ??
        json;
    final rawCode = (tenant['code'] ?? tenant['pharmacy_code'] ?? '').toString();
    final prefix = (tenant['barcode_prefix'] ?? tenant['barcodePrefix'] ?? '').toString().trim();
    final slug = (tenant['slug'] ?? tenant['tenant_slug'] ?? '').toString().trim();
    if (rawCode.trim().isNotEmpty) await save(rawCode, tenant: slug);
    if (prefix.isNotEmpty) {
      _prefixCached = prefix;
      try {
        await LocalDb.set(_prefixKey, prefix);
      } catch (_) {
        // التخزين مش متاح (اختبارات).
      }
    }
  }

  static Future<String?> _metaValue(DatabaseExecutor txn, String key) async {
    final rows = await txn.query('app_meta',
        columns: ['value'], where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : (rows.first['value'] ?? '').toString();
  }

  static Future<void> _metaWrite(DatabaseExecutor txn, String key, String value) =>
      txn.insert(
        'app_meta',
        {'key': key, 'value': value, 'updated_at': DateTime.now().toIso8601String()},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// الكود الفعّال: الذاكرة، ثم اللي متخزن في نفس القاعدة، ثم الاحتياطي.
  static Future<String> _prefixOf(DatabaseExecutor txn, String? code) async {
    final given = normalize(code);
    if (given.isNotEmpty) return given;
    if (_cached != null && _cached!.isNotEmpty) return _cached!;
    try {
      final rows = await txn.query('app_meta',
          columns: ['value'], where: 'key = ?', whereArgs: [_metaKey], limit: 1);
      final stored = rows.isEmpty ? '' : normalize((rows.first['value'] ?? '').toString());
      if (stored.isNotEmpty) {
        _cached = stored;
        return stored;
      }
    } catch (_) {
      // مفيش جدول/صف — بنكمل بالاحتياطي.
    }
    return fallback;
  }

  /// إعدادات ترقيم الفواتير من التطبيق: البادئة، عدد الخانات، وأول رقم.
  ///
  /// `invoice_prefix`/`invoice_number_padding`/`next_invoice_number` هي نفسها
  /// اللي في شاشة الإعدادات، والكود المحلي بيحترمها بدل ما يفرض `CODE-000001`.
  static Future<({String prefix, int padding, int start})> _invoiceFormat(
      DatabaseExecutor txn) async {
    var prefix = '';
    var padding = 6;
    var start = 0;
    Map<String, dynamic> s = const {};
    for (final key in ['invoice_settings', 'settings_cache']) {
      try {
        final raw = await _metaValue(txn, key);
        if (raw == null || raw.isEmpty) continue;
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        final inner = decoded['settings'];
        s = (inner is Map ? inner : decoded).cast<String, dynamic>();
        if (s.isNotEmpty) break;
      } catch (_) {
        // إعدادات مش متاحة — بنكمل بالاحتياطي.
      }
    }
    if (s.isNotEmpty) {
      prefix = normalize((s['invoice_prefix'] ?? '').toString());
      final pad = int.tryParse((s['invoice_number_padding'] ?? '').toString()) ?? 0;
      if (pad > 0 && pad <= 10) padding = pad;
      final next = int.tryParse((s['next_invoice_number'] ?? '').toString()) ?? 0;
      if (next > 0) start = next;
    }
    return (prefix: prefix, padding: padding, start: start);
  }

  static Future<String> _next(
    DatabaseExecutor txn, {
    String? code,
    required String kind,
  }) async {
    var padding = 6;
    var start = 0;
    var prefix = '';
    if (kind == 'invoice') {
      final format = await _invoiceFormat(txn);
      padding = format.padding;
      start = format.start;
      prefix = format.prefix.isNotEmpty ? format.prefix : await _prefixOf(txn, code);
    } else {
      prefix = await _prefixOf(txn, code);
    }
    final seqKey = '${kind}_seq_$prefix';
    final rows = await txn.query('app_meta',
        columns: ['value'], where: 'key = ?', whereArgs: [seqKey], limit: 1);
    var seq = rows.isEmpty ? 0 : int.tryParse((rows.first['value'] ?? '').toString()) ?? 0;
    // أول رقم من الإعدادات: العدّاد بيبدأ قبله بواحد، وأي عدّاد محلي موجود
    // بيكمّل من عنده عشان الأرقام ما تتكررش.
    if (seq <= 0 && start > 1) seq = start - 1;

    for (var attempt = 0; attempt < 200; attempt++) {
      seq++;
      final candidate = '$prefix-${seq.toString().padLeft(padding, '0')}';
      final used = kind == 'invoice'
          ? (await txn.query('sales',
                  columns: ['id'], where: 'invoice_no = ?', whereArgs: [candidate], limit: 1))
              .isNotEmpty
          : (await txn.query('products',
                  columns: ['id'], where: 'barcode = ?', whereArgs: [candidate], limit: 1))
              .isNotEmpty;
      if (used) continue;
      await txn.insert(
        'app_meta',
        {
          'key': seqKey,
          'value': seq.toString(),
          'updated_at': DateTime.now().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return candidate;
    }
    // مفيش أرقام فاضية في المدى ده — نرجع بالطابع الزمني عشان مايتكررش.
    final now = DateTime.now();
    return '$prefix-${now.microsecondsSinceEpoch.toString().substring(7)}';
  }
}
