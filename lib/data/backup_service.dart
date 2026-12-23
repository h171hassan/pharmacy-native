import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show OpenDatabaseOptions;

import '../app/i18n.dart';
import 'local_db.dart';

/// نسخ احتياطي محلي لقاعدة البيانات: تصدير، استعادة، احتفاظ بآخر نسخ،
/// ومعلومات آخر نسخة (وقت + حجم).
class BackupInfo {
  const BackupInfo({required this.path, required this.createdAt, required this.bytes});

  final String path;
  final DateTime createdAt;
  final int bytes;

  String get fileName => p.basename(path);

  String get sizeLabel {
    if (bytes >= 1024 * 1024) {
      return trf('{size} م.ب', {'size': (bytes / (1024 * 1024)).toStringAsFixed(1)});
    }
    if (bytes >= 1024) {
      return trf('{size} ك.ب', {'size': (bytes / 1024).toStringAsFixed(0)});
    }
    return trf('{size} بايت', {'size': bytes});
  }
}

/// نسخة لقاها البحث في مكان على الجهاز (مش مجلد النسخ الداخلي بالضرورة).
///
/// كل صف بيعرض اسم الصيدلية اللي جوه الملف نفسه (مش تخمين من اسم الملف)،
/// ووقت النسخة وحجمها ومكانها.
class FoundBackup {
  const FoundBackup({
    required this.info,
    required this.pharmacyName,
    required this.tenantSlug,
    required this.location,
  });

  final BackupInfo info;

  /// اسم الصيدلية اللي متسجل جوه النسخة (فاضي لو الملف مش نسخة نظام صيدلية).
  final String pharmacyName;
  final String tenantSlug;

  /// المكان اللي الملف اتلاقى فيه (مجلد، أو «ملف مختار»).
  final String location;

  String get path => info.path;
  String get fileName => info.fileName;
  DateTime get createdAt => info.createdAt;
  String get sizeLabel => info.sizeLabel;

  String get pharmacyLabel => pharmacyName.trim().isEmpty ? tr('صيدلية بدون اسم') : pharmacyName.trim();
}

class BackupService {
  BackupService({required this.databasePath, required this.backupDir, this.keep = 7});

  /// مسار ملف قاعدة البيانات الحالي.
  final String databasePath;

  /// مجلد النسخ (بيتعمل لو مش موجود).
  final String backupDir;

  /// عدد النسخ اللي بنحتفظ بيها.
  final int keep;

  static const String prefix = 'pharmacy_backup_';

  /// بيتنادى قبل نسخ الملف: بيفرّغ الـWAL في الملف الأساسي، وإلا النسخة
  /// تطلع من غير آخر العمليات.
  static Future<void> Function()? checkpoint;

  String get _stamp {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = now.millisecond.toString().padLeft(3, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}${two(now.second)}_$ms';
  }

  /// بيقرا وقت النسخة من اسم الملف: pharmacy_backup_20261222_143005_123.db
  static DateTime? _parseStamp(String path) {
    final name = p.basenameWithoutExtension(path);
    final raw = name.replaceFirst(prefix, '');
    final parts = raw.split('_');
    if (parts.length < 2) return null;
    final date = parts[0];
    final time = parts[1];
    final ms = parts.length > 2 ? parts[2] : '0';
    if (date.length != 8 || time.length != 6) return null;
    try {
      return DateTime(
        int.parse(date.substring(0, 4)),
        int.parse(date.substring(4, 6)),
        int.parse(date.substring(6, 8)),
        int.parse(time.substring(0, 2)),
        int.parse(time.substring(2, 4)),
        int.parse(time.substring(4, 6)),
        int.parse(ms),
      );
    } catch (_) {
      return null;
    }
  }

  Directory _ensureDir() {
    final dir = Directory(backupDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// بيعمل نسخة جديدة ويرجّع معلوماتها.
  Future<BackupInfo> create() async {
    final source = File(databasePath);
    if (!source.existsSync()) throw StateError(tr('ملف قاعدة البيانات مش موجود'));
    // آخر العمليات بتتكتب في -wal — لازم تتفّرغ قبل النسخ.
    try {
      await checkpoint?.call();
    } catch (_) {
      // لو مفيش اتصال مفتوح، الملف غالبًا متفرّغ أصلًا.
    }
    final dir = _ensureDir();
    // لو اتنين نسخ اتعملوا في نفس المللي ثانية، بنزود رقم عشان مايتكتبوش فوق بعض.
    var target = File(p.join(dir.path, '$prefix$_stamp.db'));
    var n = 2;
    while (target.existsSync()) {
      target = File(p.join(dir.path, '$prefix$_stamp-$n.db'));
      n++;
    }
    await source.copy(target.path);
    final stat = await target.stat();
    await _prune();
    return BackupInfo(path: target.path, createdAt: stat.modified, bytes: stat.size);
  }

  /// كل النسخ من الأحدث للأقدم.
  List<BackupInfo> list() {
    final dir = Directory(backupDir);
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith(prefix) && f.path.endsWith('.db'))
        .toList();
    final infos = files.map((f) {
      final stat = f.statSync();
      return BackupInfo(path: f.path, createdAt: _parseStamp(f.path) ?? stat.modified, bytes: stat.size);
    }).toList()
      // الترتيب بالاسم (الاسم فيه التاريخ والمللي) أدق من وقت تعديل الملف.
      ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    return infos;
  }

  BackupInfo? get latest => list().isEmpty ? null : list().first;

  /// بيحتفظ بآخر [keep] نسخ ويمسح الباقي.
  Future<int> _prune() async {
    final all = list();
    var removed = 0;
    for (final info in all.skip(keep)) {
      try {
        File(info.path).deleteSync();
        removed++;
      } catch (_) {}
    }
    return removed;
  }

  /// الأماكن اللي بيتدوّر فيها على نسخ محفوظة.
  ///
  /// مجلد النسخ الداخلي دايمًا موجود، وبعده الأماكن المشتركة اللي الملف بيفضل
  /// فيها بعد حذف التطبيق (Download/Documents على أندرويد، ومجلدات المستخدم
  /// على ويندوز). أي مجلد مش موجود أو مش مقروء بيتخطى بهدوء.
  Future<List<String>> searchRoots() async {
    final roots = <String>[backupDir];
    void add(String? path) {
      if (path == null || path.trim().isEmpty) return;
      if (!roots.contains(path)) roots.add(path);
    }

    if (Platform.isAndroid) {
      add('/storage/emulated/0/Download');
      add('/storage/emulated/0/Documents');
      try {
        add((await getExternalStorageDirectory())?.path);
      } catch (_) {
        // مفيش تخزين خارجي.
      }
    } else {
      final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        add(p.join(home, 'Downloads'));
        add(p.join(home, 'Documents'));
        add(p.join(home, 'Desktop'));
        add(p.join(home, 'OneDrive'));
      }
      try {
        add((await getDownloadsDirectory())?.path);
      } catch (_) {
        // مفيش مجلد تنزيلات معروف.
      }
    }
    return roots;
  }

  /// بيتأكد إن الملف قاعدة بيانات نظام صيدلية فعلًا (مش أي SQLite).
  static bool _looksLikeSqlite(File file) {
    try {
      final raf = file.openSync();
      final header = raf.readSync(16);
      raf.closeSync();
      return header.length == 16 && String.fromCharCodes(header) == 'SQLite format 3\u0000';
    } catch (_) {
      return false;
    }
  }

  /// اسم الصيدلية والـslug من جوه ملف النسخة.
  ///
  /// بيرجّع null لو الملف مش قاعدة نظام صيدلية (مفيش جداول النظام).
  static Future<FoundBackup?> describe(String path, {String location = ''}) async {
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() < 4096) return null;
    if (!_looksLikeSqlite(file)) return null;
    var pharmacyName = '';
    var tenant = '';
    var isOurs = false;
    try {
      final db = await LocalDb.databaseFactoryForPlatform().openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      try {
        final tables = await db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('app_meta','license_state','sales')");
        final names = tables.map((r) => (r['name'] ?? '').toString()).toSet();
        isOurs = names.contains('app_meta') || names.contains('license_state');
        if (names.contains('license_state')) {
          final lic = await db.query('license_state',
              columns: ['client_name', 'tenant_slug'], orderBy: 'id DESC', limit: 1);
          if (lic.isNotEmpty) {
            pharmacyName = (lic.first['client_name'] ?? '').toString().trim();
            tenant = (lic.first['tenant_slug'] ?? '').toString().trim();
          }
        }
        if (names.contains('app_meta')) {
          final cached = await db.query('app_meta',
              columns: ['value'], where: 'key = ?', whereArgs: ['settings_cache'], limit: 1);
          if (cached.isNotEmpty) {
            try {
              final payload = jsonDecode((cached.first['value'] ?? '').toString());
              if (payload is Map) {
                final name = (payload['settings'] is Map)
                    ? (payload['settings']['pharmacy_name'] ?? '')
                    : (payload['pharmacy_name'] ?? '');
                if (pharmacyName.isEmpty) pharmacyName = name.toString().trim();
              }
            } catch (_) {
              // الكاش مش JSON سليم — بنكمل بالاسم اللي من الترخيص.
            }
          }
        }
      } finally {
        await db.close();
      }
    } catch (_) {
      return null;
    }
    if (!isOurs) return null;
    final stat = file.statSync();
    final info = BackupInfo(
      path: file.path,
      createdAt: _parseStamp(file.path) ?? stat.modified,
      bytes: stat.size,
    );
    return FoundBackup(
      info: info,
      pharmacyName: pharmacyName,
      tenantSlug: tenant,
      location: location.isEmpty ? p.dirname(file.path) : location,
    );
  }

  /// بحث في كل الأماكن المعروفة عن نسخ صالحة، الأحدث الأول.
  ///
  /// [extraDirs] مجلدات إضافية (مثلًا مجلد اختاره المستخدم).
  Future<List<FoundBackup>> search({List<String> extraDirs = const [], int maxDepth = 3}) async {
    final roots = await searchRoots();
    for (final dir in extraDirs) {
      if (dir.trim().isNotEmpty && !roots.contains(dir)) roots.add(dir);
    }
    final seen = <String>{};
    final found = <FoundBackup>[];
    for (final root in roots) {
      final dir = Directory(root);
      if (!dir.existsSync()) continue;
      var examined = 0;
      try {
        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final path = entity.path;
          if (p.split(path).length - p.split(root).length > maxDepth) continue;
          final ext = p.extension(path).toLowerCase();
          if (ext != '.db' && ext != '.sqlite' && ext != '.backup' && ext != '.bak') continue;
          if (++examined > 500) break;
          if (!seen.add(path)) continue;
          if (entity.lengthSync() < 4096) continue;
          final described = await describe(path);
          if (described != null) found.add(described);
        }
      } catch (_) {
        // المجلد مش مقروء (صلاحيات) — بنكمل على اللي بعده.
      }
    }
    found.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return found;
  }

  /// استعادة: بياخد نسخة أمان من الحالة الحالية الأول، بعدين بيستبدل الملف.
  Future<BackupInfo> restore(String backupPath) async {
    final source = File(backupPath);
    if (!source.existsSync()) throw StateError(tr('ملف النسخة مش موجود'));
    final safety = await create();
    final target = File(databasePath);
    // بنقفل أي اتصال مفتوح على القاعدة الأول، وبعدين بنستبدل الملف
    // (مع ملفات -wal/-shm لو موجودة) عشان الاستعادة تبان فورًا.
    await closeDatabase();
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final file = File('$databasePath$suffix');
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
    }
    await source.copy(target.path);
    return safety;
  }

  /// بيقفل القاعدة المفتوحة في التطبيق (لو فيه) قبل الاستعادة.
  static Future<void> Function()? closeOpenDatabase;

  Future<void> closeDatabase() async {
    final close = closeOpenDatabase;
    if (close != null) await close();
  }

  /// هل النهارده فيه نسخة تلقائية اتعملت؟
  bool get hasBackupToday {
    final now = DateTime.now();
    for (final info in list()) {
      if (info.createdAt.year == now.year &&
          info.createdAt.month == now.month &&
          info.createdAt.day == now.day) {
        return true;
      }
    }
    return false;
  }

  /// نسخة تلقائية يومية — بتعمل نسخة بس لو مفيش نسخة النهارده.
  Future<BackupInfo?> autoDailyIfNeeded() async {
    if (hasBackupToday) return null;
    return create();
  }
}
