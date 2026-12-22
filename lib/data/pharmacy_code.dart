import 'package:sqflite/sqflite.dart';

import 'local_db.dart';

/// كود الصيدلية القصير (مثال: `TEST`) — أرقام الفواتير والباركود بيبدأوا بيه.
///
/// الكود بييجي من السيرفر مع حالة الترخيص وبيتخزن محليًا، والعدّاد بتاع
/// الفواتير والباركود محلي لكل صيدلية عشان التوليد يشتغل أوفلاين.
class PharmacyCode {
  PharmacyCode._();

  static const _metaKey = 'pharmacy_code';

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
  static Future<void> save(String? raw) async {
    final code = normalize(raw);
    if (code.isEmpty) return;
    _cached = code;
    await LocalDb.set(_metaKey, code);
  }

  /// للاختبارات: تفريغ الكاش بين قاعدة وقاعدة.
  static void resetForTests() => _cached = null;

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

  /// باركود صنف جديد بنفس البادئة.
  static Future<String> nextBarcode(DatabaseExecutor txn, {String? code}) =>
      _next(txn, code: code, kind: 'barcode');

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

  static Future<String> _next(
    DatabaseExecutor txn, {
    String? code,
    required String kind,
  }) async {
    final prefix = await _prefixOf(txn, code);
    final seqKey = '${kind}_seq_$prefix';
    final rows = await txn.query('app_meta',
        columns: ['value'], where: 'key = ?', whereArgs: [seqKey], limit: 1);
    var seq = rows.isEmpty ? 0 : int.tryParse((rows.first['value'] ?? '').toString()) ?? 0;

    for (var attempt = 0; attempt < 200; attempt++) {
      seq++;
      final candidate = '$prefix-${seq.toString().padLeft(6, '0')}';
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
