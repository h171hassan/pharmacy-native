import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app/i18n.dart';
import 'api_client.dart';

/// تصدير ملفات من السيرفر — نفس مسارات الموقع:
/// `/api/export/products.csv` (كل المستخدمين) و`/api/export/backup.json` (مالك).
///
/// التنزيل بيتم **جوه التطبيق** بنفس جلسة التطبيق (كوكي `pharm_session`)،
/// لأن رابط المتصفح مش معاه الجلسة وهيرجع 401. بعد الحفظ بنعرض المسار
/// وزرار مشاركة/فتح.
class ExportService {
  ExportService({this.api, this.directory});

  ApiClient? api;

  /// مكان الحفظ — قابل للحقن في الاختبارات (path_provider مالوش قناة في
  /// بيئة الاختبار).
  final Future<Directory> Function()? directory;

  Future<ApiClient> _client() async {
    final existing = api ?? await ApiClient.fromSettings();
    api = existing;
    return existing;
  }

  /// بينزّل الملف ويحفظه في مجلد التنزيلات على الجهاز (أو مجلد التطبيق لو
  /// النظام ماعندهوش مجلد تنزيلات متاح للتطبيق).
  Future<({String path, String name, int bytes})> download(String endpoint) async {
    final client = await _client();
    final file = await client.getFile(endpoint);
    final dir = await _targetDirectory();
    final name = _safeName(file.filename);
    final path = p.join(dir.path, name);
    final saved = File(path);
    await saved.writeAsBytes(file.bytes, flush: true);
    return (path: saved.path, name: name, bytes: file.bytes.length);
  }

  Future<Directory> _targetDirectory() async {
    if (directory != null) {
      final custom = await directory!();
      if (!custom.existsSync()) await custom.create(recursive: true);
      return custom;
    }
    try {
      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        if (!downloads.existsSync()) await downloads.create(recursive: true);
        return downloads;
      }
    } catch (_) {
      // أندرويد ماعندهوش getDownloadsDirectory — بنكمل للتطبيق.
    }
    final docs = await getApplicationDocumentsDirectory();
    if (!docs.existsSync()) await docs.create(recursive: true);
    return docs;
  }

  /// اسم ملف آمن (مفيش مسارات ولا حروف غريبة).
  String _safeName(String raw) {
    final base = raw.split('/').last.split('\\').last.trim();
    final cleaned = base.replaceAll(RegExp(r'[^A-Za-z0-9._\-]'), '_');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'export.dat';
    return cleaned;
  }

  static String describe(String path) => trf('اتحفظ في: {path}', {'path': path});
}
